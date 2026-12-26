-- Production lock: keeps the in-game AI from replacing the production queues chosen for a directly controlled player.
--
-- Why. Cities of an AI-controlled player choose their production again when their specialization
-- changes: a war starts or ends, a military strategy switches, a city is founded or captured, and
-- every 35 turns. With a unit, project or process first in the queue, CvCityAI::AI_chooseProduction
-- lets the AI pick again, and CvCityStrategyAI::ChooseProduction pushes its pick with bPop, which
-- clears the whole queue. A building first in the queue is kept, except when the player has just
-- entered a war, lost a city or has cities under siege (CvCitySpecializationAI interrupts buildings).
--
-- When. The strategist works from the end of the player's turn until its next one, and the game holds
-- that next turn until it is done. A turn runs in this order (CvPlayer::doTurn and doTurnPostDiplomacy):
-- economic, military and religion AI (gold and faith purchases), city specializations, talks with human
-- players, city production (where the AI may replace the queue), the PlayerDoTurn hook, the hold, then
-- the AI moves units (emergency purchases happen here). So:
--   * PlayerDoneTurn of the player before (its second argument names the next player): copy each city's
--     queue and switch the lock on.
--   * CityCanTrain, CityCanConstruct, CityCanCreate, CityCanMaintain: while the lock is on, a city may
--     build only the item expected first in its copied queue, as long as that item can still be built
--     there. This applies to a unit, project or process first; to a building first only while the player
--     is at war. When the AI picks again, its only option is the same item, so the production of the turn
--     goes where the strategist wanted it. Items that can only be bought (faith units, faith buildings)
--     are never refused: production cannot choose them anyway.
--   * CityTrained, CityConstructed, CityCreated: the expected item moves on to the next one.
--   * PlayerDoTurn of the player (after production, before the hold): put back the part of the queue the
--     AI cleared, keep a report for the turn brief, and switch the lock off.
--   * A strategist's tool can still run while the lock is on, for example during a talk with a human
--     player. It holds a permit (LuaEvents.VoxDeorumProductionLockPermit), so it sees every option, and
--     the queues it changes are copied again.
-- Side effect: while the lock is on, the AI's own gold and faith purchases in a locked city are
-- limited to the expected item. Emergency purchases come later in the turn, when the lock is off.
--
-- Who. The MCP server renews the lock every turn (VoxDeorumProductionLock). A lock that is not renewed
-- lapses after LEASE_TURNS turns of its player, so a save continued without the strategist plays
-- normally. The locked players are kept in the save. The function is registered on request, because
-- registering it while the context loads would crash the game.

local LOG = "[VoxDeorumProductionLock] "
local SAVE_KEY = "VoxDeorumProductionLockPlayers"
local LEASE_TURNS = 3 -- turns of the player that a lock lasts without a renewal

local ORDER_TRAIN = (OrderTypes and OrderTypes.ORDER_TRAIN) or 0
local ORDER_CONSTRUCT = (OrderTypes and OrderTypes.ORDER_CONSTRUCT) or 1
local ORDER_CREATE = (OrderTypes and OrderTypes.ORDER_CREATE) or 2
local ORDER_MAINTAIN = (OrderTypes and OrderTypes.ORDER_MAINTAIN) or 3
local TABLES = { [ORDER_TRAIN] = "Units", [ORDER_CONSTRUCT] = "Buildings", [ORDER_CREATE] = "Projects", [ORDER_MAINTAIN] = "Processes" }
local CHECK, NOTE = 2, 3 -- alert levels of the turn brief

local m_players = {}     -- [playerID] = turns left for each locked player
local m_active = {}      -- [playerID] = true from just before its turn processing until its production is done
local m_permit = {}      -- [playerID] = the queues at the start of the permit, by city ID, while a strategist's tool runs
local m_plans = {}       -- [playerID] = { atWar = bool, cities = { [cityID] = { items, next, buildable } } }
local m_reports = {}     -- [playerID] = { { Level, Text }, ... } what the lock did before the player's latest turn
local m_producible = {}  -- ["orderType:id"] = false for items production can never choose
local m_checks, m_refused = 0, 0
local m_bypass = false   -- true while this file asks the game itself whether an item can be built
local m_errorShown = false
local updateListening    -- adds or removes the permission listeners; defined with them below

-- Return whether two queue items are the same order. An item is { orderType, data1, data2, save }.
local function sameItem(a, b)
	return a ~= nil and b ~= nil and a[1] == b[1] and a[2] == b[2]
end

-- Return the player-facing name of a queue item.
local function itemName(item)
	local tableName = TABLES[item[1]]
	local row = tableName and GameInfo[tableName][item[2]]
	if row then return Locale.ConvertTextKey(row.Description) end
	return "item " .. tostring(item[2])
end

-- Return the city's production queue as a list of items.
local function readQueue(city)
	local items = {}
	for i = 0, city:GetOrderQueueLength() - 1 do
		local orderType, data1, data2, save = city:GetOrderFromQueue(i)
		table.insert(items, { orderType, data1, data2, save })
	end
	return items
end

-- Return whether the city can keep building the item now, without this file's own veto.
-- The game's Lua bindings read these flags as numbers: pass 1, never true.
local function canBuild(city, item)
	m_bypass = true
	local ok, result = pcall(function()
		if item[1] == ORDER_TRAIN then return city:CanTrain(item[2], 1) end
		if item[1] == ORDER_CONSTRUCT then return city:CanConstruct(item[2], 1) end
		if item[1] == ORDER_CREATE then return city:CanCreate(item[2], 1) end
		if item[1] == ORDER_MAINTAIN then return city:CanMaintain(item[2], 1) end
		return false
	end)
	m_bypass = false
	return ok and result == true
end

-- Return whether city production could ever choose the item: units, buildings and projects
-- without a production cost, and purchase-only units, are bought and never produced.
local function isProducible(orderType, data)
	if orderType == ORDER_MAINTAIN then return true end
	local key = orderType .. ":" .. tostring(data)
	local known = m_producible[key]
	if known ~= nil then return known end
	local row = TABLES[orderType] and GameInfo[TABLES[orderType]][data]
	local producible = true
	if row ~= nil then
		local cost = tonumber(row.Cost) or 0
		local purchaseOnly = row.PurchaseOnly == true or row.PurchaseOnly == 1
		producible = cost > 0 and not purchaseOnly
	end
	m_producible[key] = producible
	return producible
end

-- Return whether the player's team is at war with any other civilization or city-state.
local function isAtWar(player)
	local team = Teams[player:GetTeam()]
	for otherID = 0, GameDefines.MAX_CIV_PLAYERS - 1 do
		local other = Players[otherID]
		if other ~= nil and other:IsAlive() and other:GetTeam() ~= player:GetTeam() and team:IsAtWar(other:GetTeam()) then
			return true
		end
	end
	return false
end

-- ===== Players, kept in the save =====

-- Return the save data of this game, or nil when it cannot be opened.
local function saveData()
	local ok, data = pcall(Modding.OpenSaveData)
	if ok then return data end
	return nil
end

-- Read the locked players from the save.
local function loadPlayers()
	local data = saveData()
	local text = data and data.GetValue(SAVE_KEY)
	if type(text) == "string" then
		for id in string.gmatch(text, "%d+") do m_players[tonumber(id)] = LEASE_TURNS end
	end
end

-- Write the locked players to the save.
local function storePlayers()
	local ids = {}
	for id in pairs(m_players) do table.insert(ids, tostring(id)) end
	local data = saveData()
	if data then data.SetValue(SAVE_KEY, table.concat(ids, ",")) end
end

-- ===== Lock on: copy the queues =====

-- Return the item the city should be building now, or nil when no veto is needed.
local function expectedItem(plan, atWar)
	local item = plan.items[plan.next]
	if item == nil then return nil end
	if item[1] == ORDER_CONSTRUCT and not atWar then return nil end
	return item
end

-- Copy every city's queue and switch the lock on for the player.
local function lockOn(playerID)
	local player = Players[playerID]
	if player == nil or not player:IsAlive() then return end
	local atWar = isAtWar(player)
	local cityPlans, cities, locked = {}, 0, 0
	for city in player:Cities() do
		local plan = { items = readQueue(city), next = 1 }
		cityPlans[city:GetID()] = plan
		cities = cities + 1
		if expectedItem(plan, atWar) ~= nil then locked = locked + 1 end
	end
	m_plans[playerID] = { atWar = atWar, cities = cityPlans }
	m_active[playerID] = true
	m_checks, m_refused = 0, 0
	updateListening()
	print(LOG .. string.format("player %d, turn %d: on%s; %d of %d cities locked", playerID, Game.GetGameTurn(), atWar and " (at war: buildings too)" or "", locked, cities))
end

-- ===== While on: veto other items =====

-- Return whether the city may build the item while the lock is on.
local function decide(playerID, cityID, orderType, data)
	local playerPlan = m_plans[playerID]
	local plan = playerPlan and playerPlan.cities[cityID]
	if plan == nil then return true end
	local want = expectedItem(plan, playerPlan.atWar)
	if want == nil then return true end
	if want[1] == orderType and want[2] == data then return true end
	if not isProducible(orderType, data) then return true end
	m_checks = m_checks + 1
	if plan.buildable == nil then
		local city = Players[playerID]:GetCityByID(cityID)
		plan.buildable = city ~= nil and canBuild(city, want)
	end
	if plan.buildable then
		m_refused = m_refused + 1
		return false
	end
	return true
end

-- Answer a permission event; on any error the item is allowed, so a failure never blocks a city.
local function permit(playerID, cityID, orderType, data)
	if m_bypass or m_permit[playerID] or not m_active[playerID] then return true end
	local ok, allowed = pcall(decide, playerID, cityID, orderType, data)
	if ok then return allowed ~= false end
	if not m_errorShown then print(LOG .. "check failed, item allowed: " .. tostring(allowed)); m_errorShown = true end
	return true
end

-- The permission listeners. The game calls them for every item of every city of every player, so
-- they are added only while a lock is on, if the game can remove them again; else they stay added.
local PERMISSIONS = {
	{ GameEvents.CityCanTrain, function(playerID, cityID, unitType) return permit(playerID, cityID, ORDER_TRAIN, unitType) end },
	{ GameEvents.CityCanConstruct, function(playerID, cityID, buildingType) return permit(playerID, cityID, ORDER_CONSTRUCT, buildingType) end },
	{ GameEvents.CityCanCreate, function(playerID, cityID, projectType) return permit(playerID, cityID, ORDER_CREATE, projectType) end },
	{ GameEvents.CityCanMaintain, function(playerID, cityID, processType) return permit(playerID, cityID, ORDER_MAINTAIN, processType) end },
}
local m_listening = false
local m_canRemove = select(2, pcall(function() return GameEvents.CityCanTrain.Remove ~= nil end)) == true

-- Return the number of listeners of an event, or nil when the game does not tell.
local function listenerCount(event)
	local ok, count = pcall(event.Count)
	if ok and type(count) == "number" then return count end
	return nil
end

-- Remove one listener; return false when the game refused or the listener is still there.
local function removeListener(event, fn)
	local before = listenerCount(event)
	if not pcall(event.Remove, fn) then return false end
	local after = listenerCount(event)
	return before == nil or after == nil or after < before
end

-- Add the permission listeners while any lock is on and remove them when none is.
function updateListening()
	local wanted = false
	for _, on in pairs(m_active) do if on then wanted = true end end
	if wanted == m_listening or not m_canRemove then return end
	if wanted then
		for _, pair in ipairs(PERMISSIONS) do pair[1].Add(pair[2]) end
		m_listening = true
		return
	end
	for i, pair in ipairs(PERMISSIONS) do
		if not removeListener(pair[1], pair[2]) then
			-- Put back the listeners already removed and keep all of them for the rest of the session.
			for k = 1, i - 1 do PERMISSIONS[k][1].Add(PERMISSIONS[k][2]) end
			m_canRemove = false
			print(LOG .. "the game cannot remove event listeners; they stay for this session")
			return
		end
	end
	m_listening = false
end

if not m_canRemove then
	for _, pair in ipairs(PERMISSIONS) do pair[1].Add(pair[2]) end
	m_listening = true
end

-- Move the city's expected item on when the item was finished with production (not bought).
local function finished(playerID, cityID, item, bGold, bFaith)
	if bGold or bFaith then return end
	local plan = m_plans[playerID] and m_plans[playerID].cities[cityID]
	if plan ~= nil and sameItem(plan.items[plan.next], item) then
		plan.next = plan.next + 1
		plan.buildable = nil
	end
end

GameEvents.CityTrained.Add(function(playerID, cityID, unitID, bGold, bFaith)
	if not m_active[playerID] then return end
	pcall(function()
		local unit = Players[playerID]:GetUnitByID(unitID)
		if unit ~= nil then finished(playerID, cityID, { ORDER_TRAIN, unit:GetUnitType() }, bGold, bFaith) end
	end)
end)
GameEvents.CityConstructed.Add(function(playerID, cityID, buildingType, bGold, bFaith)
	if m_active[playerID] then pcall(finished, playerID, cityID, { ORDER_CONSTRUCT, buildingType }, bGold, bFaith) end
end)
GameEvents.CityCreated.Add(function(playerID, cityID, projectType, bGold, bFaith)
	if m_active[playerID] then pcall(finished, playerID, cityID, { ORDER_CREATE, projectType }, bGold, bFaith) end
end)

-- ===== Lock off: put the queue back and report =====

-- Put back the cut tail of one city's queue and add what happened to the report.
local function restoreCity(city, plan, report)
	local remaining = {}
	for i = plan.next, #plan.items do table.insert(remaining, plan.items[i]) end
	local queue = readQueue(city)
	if #remaining == 0 or #queue == 0 then return end
	-- Where the city is now in the copied queue; earlier items were finished or dropped by the game.
	local start = nil
	for k = 1, #remaining do
		if sameItem(remaining[k], queue[1]) then start = k; break end
	end
	-- Put back the items after the city's current first item, in the copied order.
	local function putBack(items, first)
		local back, dropped = {}, {}
		for j = first, #items do
			local item = items[j]
			if canBuild(city, item) then
				city:PushOrder(item[1], item[2], item[3] or -1, item[4] and 1 or 0, false, true)
				table.insert(back, itemName(item))
			else
				table.insert(dropped, itemName(item))
			end
		end
		local text = ""
		if #back > 0 then text = text .. ", and the rest of your queue was put back: " .. table.concat(back, ", ") end
		if #dropped > 0 then text = text .. ". Dropped, as they can no longer be built there: " .. table.concat(dropped, ", ") end
		return text .. "."
	end
	if start == nil then
		-- The AI replaced the queue with one item of its own: the expected item could not be built,
		-- or the check failed. The other chosen items go back behind the AI's item.
		local reason = canBuild(city, remaining[1]) and "" or ", because it can no longer be built there"
		local text = string.format("%s: your %s is no longer in production%s; the game AI chose %s",
			city:GetName(), itemName(remaining[1]), reason, itemName(queue[1]))
		if #queue == 1 and #remaining > 1 then text = text .. putBack(remaining, 2) else text = text .. "." end
		table.insert(report, { Level = CHECK, Text = text .. " Set production again if you want something else." })
		return
	end
	local wanted = {}
	for k = start, #remaining do table.insert(wanted, remaining[k]) end
	if #queue >= #wanted then return end
	for j = 2, #queue do
		if not sameItem(queue[j], wanted[j]) then return end -- not a cut copy of the queue: leave it
	end
	local text = string.format("%s: the game AI tried to change production; %s stays first", city:GetName(), itemName(queue[1]))
	table.insert(report, { Level = NOTE, Text = text .. putBack(wanted, #queue + 1) })
end

-- Switch the lock off, put back the cut queues and keep the report for the next turn brief.
local function lockOff(playerID)
	m_active[playerID] = false
	pcall(updateListening)
	local player = Players[playerID]
	local report = {}
	local playerPlan = m_plans[playerID]
	for cityID, plan in pairs(playerPlan and playerPlan.cities or {}) do
		local city = player:GetCityByID(cityID)
		if city ~= nil then
			local ok, err = pcall(restoreCity, city, plan, report)
			if not ok then print(LOG .. "restore failed in city " .. tostring(cityID) .. ": " .. tostring(err)) end
		end
	end
	m_reports[playerID] = report
	m_plans[playerID] = nil
	print(LOG .. string.format("player %d, turn %d: off after %d checks, %d refused; %d report line(s)", playerID, Game.GetGameTurn(), m_checks, m_refused, #report))
	for _, line in ipairs(report) do print(LOG .. line.Text) end
end

-- Switch the lock on and keep it off after an error, so a failure never blocks a city.
local function safeLockOn(playerID)
	local ok, err = pcall(lockOn, playerID)
	if not ok then
		m_active[playerID] = false
		pcall(updateListening)
		print(LOG .. "lock on failed: " .. tostring(err))
	end
end

-- ===== Permit for the strategist's own tools =====

-- Return whether two queues hold the same orders.
local function sameQueue(a, b)
	if #a ~= #b then return false end
	for i = 1, #a do if not sameItem(a[i], b[i]) then return false end end
	return true
end

-- Start the permit, or end it and copy the queues that changed meanwhile, so the lock keeps the new orders.
local function setPermit(playerID, on)
	local before = m_permit[playerID]
	m_permit[playerID] = nil
	if not m_active[playerID] then return end
	local queues = {}
	for city in Players[playerID]:Cities() do queues[city:GetID()] = readQueue(city) end
	if on then
		m_permit[playerID] = queues
	elseif before ~= nil then
		for cityID, queue in pairs(queues) do
			if before[cityID] == nil or not sameQueue(before[cityID], queue) then
				m_plans[playerID].cities[cityID] = { items = queue, next = 1 }
			end
		end
	end
end

LuaEvents.VoxDeorumProductionLockPermit.Add(function(playerID, on)
	local ok, err = pcall(setPermit, playerID, on)
	if not ok then print(LOG .. "permit failed: " .. tostring(err)) end
end)

-- ===== Who is locked =====

-- Lock the player for the next LEASE_TURNS turns, or release it.
local function setLocked(playerID, locked)
	local was = m_players[playerID] ~= nil
	m_players[playerID] = locked and LEASE_TURNS or nil
	if was == locked then return end
	if not locked then
		m_active[playerID] = false
		m_reports[playerID] = nil
		pcall(updateListening)
	end
	storePlayers()
	print(LOG .. "player " .. playerID .. (locked and " is locked" or " is released"))
end

-- Renew the lock with active = true, release it with false, or only read it with nil.
-- Return whether it is on and what it did before this turn.
local function productionLock(playerID, active)
	playerID = tonumber(playerID)
	if playerID == nil or Players[playerID] == nil or Players[playerID]:IsHuman() then return { Active = false, Lines = {} } end
	if active ~= nil then setLocked(playerID, active) end
	return { Active = m_players[playerID] ~= nil, Lines = m_reports[playerID] or {} }
end

-- Register the function with the bridge.
LuaEvents.VoxDeorumProductionLockRegister.Add(function()
	if Game == nil or type(Game.RegisterFunction) ~= "function" then
		print(LOG .. "Game.RegisterFunction is unavailable")
		return
	end
	local ok, err = pcall(Game.RegisterFunction, "VoxDeorumProductionLock", productionLock)
	if not ok then print(LOG .. "registration failed: " .. tostring(err)) end
end)

-- ===== Turn changes =====

GameEvents.PlayerDoneTurn.Add(function(playerID, nextPlayerID)
	m_permit = {}
	if nextPlayerID ~= nil and m_players[nextPlayerID] then safeLockOn(nextPlayerID) end
end)
GameEvents.PlayerDoTurn.Add(function(playerID)
	if not m_players[playerID] then return end
	m_reports[playerID] = nil
	local ok, err = true, nil
	if m_active[playerID] then ok, err = pcall(lockOff, playerID) end
	if not ok then
		m_active[playerID] = false
		pcall(updateListening)
		print(LOG .. "lock off failed: " .. tostring(err))
	end
	m_players[playerID] = m_players[playerID] - 1
	if m_players[playerID] <= 0 then pcall(setLocked, playerID, false) end
end)

-- ===== Load =====

loadPlayers()
print(LOG .. "loaded")
