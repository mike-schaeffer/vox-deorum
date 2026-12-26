-- Diplomacy lock: keeps the in-game AI of a directly controlled player from starting wars, ending friendships and denouncing.
--
-- Why. A seat played by an outside strategist keeps its in-game diplomacy AI. That AI acts at the start
-- of the player's turn, after the strategist's decisions for it: it declares wars, ends Declarations of Friendship and
-- denounces by its own opinion, so it undoes what the strategist agreed with others.
--
-- War. The game asks IsAbleToDeclareWar before every war that is a decision (its own plans, joint wars,
-- paid wars, reactions to insults). The lock answers no for a locked player, except
--   * in the player's own pause, from its PlayerDoTurn to its PlayerDoneTurn;
--   * while a tool that carries out a decision holds a permit: LuaEvents.VoxDeorumDiplomacyLockPermit for
--     a tool that runs in the same script, VoxDeorumDiplomacyLockDealPermit around the check and signing of
--     a deal, which run in another script. The deal permit does not count while the player's own AI
--     diplomacy runs, so the AI cannot use it;
--   * for a joint war that is already agreed. The AI cannot agree to one itself, because the game asks
--     the same question before it accepts;
--   * in the turns of city-states, which cancel their quests for players that cannot go to war, and in
--     the turn of another AI about its own team, which uses the answer to judge how dangerous the player is.
-- A war refused by this check also stops the AI's war and hostile attitudes. Wars that follow from
-- defensive pacts and city-state alliances are game rules and are not asked about.
--
-- Friendships and denouncements. The game has no event for them; the AI decides by its opinion level.
-- It never ends a friendship with a civilization it sees as a friend and never denounces one it sees as
-- favorable (exceptions: a proven traitor, and sanctions proposed between the two). So, only while the
-- AI's diplomacy runs (PlayerDoneTurn of the previous player to PlayerDoTurn of the locked player), the
-- lock adds a value to the opinion through ScenarioModifier3, which nothing else uses. The game shows
-- the resulting level but not the number behind it, so the lock keeps a range in which the number must
-- lie, narrows it each turn, and adds just enough to reach the level it needs. A negative Public value
-- from set-relationship turns the support off toward that civilization, so the strategist can still let
-- its AI end a friendship or denounce.
--
-- Who. The MCP server renews the lock every turn (VoxDeorumDiplomacyLock). A lock that is not renewed
-- lapses after LEASE_TURNS turns of its player, so a save continued without the strategist plays
-- normally. The locked players and the opinion ranges are kept in the save. The function is registered
-- on request, because registering it while the context loads would crash the game.

local LOG = "[VoxDeorumDiplomacyLock] "
local PLAYERS_KEY = "VoxDeorumDiplomacyLockPlayers"
local RANGE_KEY = "VoxDeorumDiplomacyLockRanges"
local LEASE_TURNS = 3 -- turns of the player that a lock lasts without a renewal

-- The opinion weights of each level of CivOpinionTypes, from unforgivable (0) to ally (6); negative is friendly.
local LEVEL_WEIGHTS = { [0] = { 160, 400 }, [1] = { 80, 159 }, [2] = { 30, 79 }, [3] = { -29, 29 }, [4] = { -79, -30 }, [5] = { -159, -80 }, [6] = { -400, -160 } }
local FRIEND_WEIGHT = -110   -- the worst end for a friend: 30 inside the friend level
local CALM_WEIGHT = -40      -- the worst end for another civilization: 10 inside the favorable level
local DISLIKED_WEIGHT = 25   -- from here on a civilization that is not a friend gets support: the competitor level starts at 30
local DRIFT = 5              -- how much an opinion may change in one turn without being noticed

local m_players = {}  -- [playerID] = turns left for each locked player
local m_ranges = {}   -- [playerID] = { [otherID] = { lowest, highest } } the opinion weight without the player's own relationship values and without support
local m_window = {}   -- [playerID] = { [otherID] = { friend, denounced, level, support, own } } while its AI's diplomacy runs
local m_turnOf = nil  -- the player whose turn it is; nil until the first turn change after a load
local m_inPause = {}  -- [playerID] = true in the player's own pause
local m_permit = {}   -- [playerID] = true while a tool carries out a decision
local m_dealPermit = {} -- [playerID] = number of deal checks and signings under way
local m_joint = {}    -- [playerID] = { [teamID] = true } joint wars agreed; built once per turn change
local m_checks, m_refused = 0, {}
local m_errorShown = false

-- ===== Kept in the save =====

-- Return the save data of this game, or nil when it cannot be opened.
local function saveData()
	local ok, data = pcall(Modding.OpenSaveData)
	if ok then return data end
	return nil
end

-- Read the locked players and the opinion ranges from the save.
local function load()
	local data = saveData()
	if data == nil then return end
	for id in string.gmatch(tostring(data.GetValue(PLAYERS_KEY) or ""), "%d+") do m_players[tonumber(id)] = LEASE_TURNS end
	for id, other, low, high in string.gmatch(tostring(data.GetValue(RANGE_KEY) or ""), "(%d+):(%d+):(%-?%d+):(%-?%d+)") do
		id = tonumber(id)
		m_ranges[id] = m_ranges[id] or {}
		m_ranges[id][tonumber(other)] = { tonumber(low), tonumber(high) }
	end
end

-- Write the locked players to the save.
local function storePlayers()
	local ids = {}
	for id in pairs(m_players) do table.insert(ids, tostring(id)) end
	local data = saveData()
	if data then data.SetValue(PLAYERS_KEY, table.concat(ids, ",")) end
end

-- Write the opinion ranges to the save.
local function storeRanges()
	local parts = {}
	for id, others in pairs(m_ranges) do
		for other, range in pairs(others) do table.insert(parts, string.format("%d:%d:%d:%d", id, other, range[1], range[2])) end
	end
	local data = saveData()
	if data then data.SetValue(RANGE_KEY, table.concat(parts, ",")) end
end

-- ===== War =====

-- Return the teams the player agreed to attack together with another civilization.
local function jointWarTeams(playerID)
	local teams = {}
	local preparing = CoopWarStates.COOP_WAR_STATE_PREPARING
	local player = Players[playerID]
	for allyID = 0, GameDefines.MAX_MAJOR_CIVS - 1 do
		local ally = Players[allyID]
		if allyID ~= playerID and ally ~= nil and ally:IsAlive() then
			for targetID = 0, GameDefines.MAX_MAJOR_CIVS - 1 do
				local target = Players[targetID]
				if targetID ~= playerID and targetID ~= allyID and target ~= nil and target:IsAlive()
					and player:GetCoopWarAcceptedState(allyID, targetID) == preparing then
					teams[target:GetTeam()] = true
				end
			end
		end
	end
	return teams
end

-- Return whether the locked player may start a war with the team now.
local function mayDeclareWar(playerID, teamID)
	if m_inPause[playerID] or m_permit[playerID] then return true end
	if m_turnOf ~= playerID and (m_dealPermit[playerID] or 0) > 0 then return true end
	local current = m_turnOf ~= nil and Players[m_turnOf] or nil
	if current ~= nil and m_turnOf ~= playerID then
		if current:IsMinorCiv() or current:IsBarbarian() then return true end
		if not current:IsHuman() and current:GetTeam() == teamID then return true end
	end
	if m_joint[playerID] == nil then m_joint[playerID] = jointWarTeams(playerID) end
	return m_joint[playerID][teamID] == true
end

-- The game asks this very often: every other player is answered first and at once.
GameEvents.IsAbleToDeclareWar.Add(function(playerID, teamID)
	if not m_players[playerID] then return true end
	m_checks = m_checks + 1
	local ok, allowed = pcall(mayDeclareWar, playerID, teamID)
	if not ok then
		if not m_errorShown then print(LOG .. "war check failed, war allowed: " .. tostring(allowed)); m_errorShown = true end
		return true
	end
	if not allowed then m_refused[playerID] = (m_refused[playerID] or 0) + 1 end
	return allowed
end)

-- Give or take the permit for a war the strategist decided. Turn changes take it back as well.
LuaEvents.VoxDeorumDiplomacyLockPermit.Add(function(playerID, on)
	m_permit[playerID] = on and true or nil
end)

-- ===== Friendships and denouncements =====

-- Return the range of the weight that the level shows, narrowed by what was known before.
local function observe(level, added, known)
	local weights = LEVEL_WEIGHTS[level] or LEVEL_WEIGHTS[3]
	local low, high = weights[1] - added, weights[2] - added
	if known ~= nil then
		local lowBoth, highBoth = math.max(low, known[1]), math.min(high, known[2])
		if lowBoth <= highBoth then return { lowBoth, highBoth } end -- else the opinion jumped: only the level counts
	end
	return { low, high }
end

-- Return the weight to add to the opinion of the player's AI about the other one; 0 leaves it alone.
local function supportFor(player, otherID, range, own)
	if player:GetScenarioModifier1(otherID) > 0 then return 0 end -- the Public value is negative (stored reversed)
	if Teams[player:GetTeam()]:IsAtWar(Players[otherID]:GetTeam()) then return 0 end
	if player:IsDoF(otherID) then return math.min(0, FRIEND_WEIGHT - range[2] - own) end
	if player:IsDenouncedPlayer(otherID) or (range[1] + range[2]) / 2 + own < DISLIKED_WEIGHT then return 0 end
	return math.min(0, CALM_WEIGHT - range[2] - own)
end

-- Support the opinions just before the player's AI runs its diplomacy.
local function supportOn(playerID)
	local player = Players[playerID]
	if player == nil or not player:IsAlive() then return end
	local known, window = m_ranges[playerID] or {}, {}
	for otherID = 0, GameDefines.MAX_MAJOR_CIVS - 1 do
		local other = Players[otherID]
		if otherID ~= playerID and other ~= nil and other:IsAlive() and Teams[player:GetTeam()]:IsHasMet(other:GetTeam()) then
			local level = player:GetCivOpinion(otherID)
			local own = player:GetScenarioModifier1(otherID) + player:GetScenarioModifier2(otherID)
			local range = known[otherID] or observe(level, own, nil)
			range = { range[1] - DRIFT, range[2] + DRIFT }
			known[otherID] = range
			local support = supportFor(player, otherID, range, own)
			player:SetScenarioModifier3(otherID, support)
			window[otherID] = { friend = player:IsDoF(otherID), denounced = player:IsDenouncedPlayer(otherID), level = level, support = support, own = own }
		end
	end
	m_ranges[playerID] = known
	m_window[playerID] = window
end

-- Take the support away after the AI's diplomacy, learn from the levels it produced and log what happened.
local function supportOff(playerID)
	local player = Players[playerID]
	local window = m_window[playerID] or {}
	m_window[playerID] = nil
	for otherID = 0, GameDefines.MAX_MAJOR_CIVS - 1 do
		if otherID ~= playerID and Players[otherID] ~= nil then player:SetScenarioModifier3(otherID, 0) end
	end
	print(LOG .. string.format("player %d, turn %d: %d war checks, %d refused", playerID, Game.GetGameTurn(), m_checks, m_refused[playerID] or 0))
	m_checks, m_refused[playerID] = 0, nil
	for otherID, was in pairs(window) do
		local level = player:GetCivOpinion(otherID)
		local range = observe(level, was.own + was.support, m_ranges[playerID][otherID])
		m_ranges[playerID][otherID] = range
		if was.support ~= 0 then
			print(LOG .. string.format("player %d: opinion level %d -> %d with support %d (without it the weight is %d to %d)", otherID, was.level, level, was.support, range[1] + was.own, range[2] + was.own))
		end
		if was.friend and not player:IsDoF(otherID) then print(LOG .. "friendship with player " .. otherID .. " ended") end
		if not was.denounced and player:IsDenouncedPlayer(otherID) then print(LOG .. "player " .. otherID .. " was denounced") end
	end
	storeRanges()
end

-- ===== Who is locked =====

-- Lock the player for the next LEASE_TURNS turns, or release it.
local function setLocked(playerID, locked)
	local was = m_players[playerID] ~= nil
	m_players[playerID] = locked and LEASE_TURNS or nil
	if was == locked then return end
	if not locked then m_ranges[playerID] = nil; storeRanges() end
	storePlayers()
	print(LOG .. "player " .. playerID .. (locked and " is locked" or " is released"))
end

-- Renew the lock with active = true, release it with false, or only read it with nil.
-- Return whether it is on.
local function diplomacyLock(playerID, active)
	playerID = tonumber(playerID)
	if playerID == nil or Players[playerID] == nil or Players[playerID]:IsHuman() then return { Active = false } end
	if active ~= nil then setLocked(playerID, active) end
	return { Active = m_players[playerID] ~= nil }
end

-- Open (on = true) or close the deal permit of these players. Permits left open end at the next turn change.
local function dealPermit(playerIDs, on)
	for _, playerID in ipairs(playerIDs) do
		m_dealPermit[playerID] = math.max(0, (m_dealPermit[playerID] or 0) + (on and 1 or -1))
	end
	return true
end

-- Register the functions with the bridge.
LuaEvents.VoxDeorumDiplomacyLockRegister.Add(function()
	if Game == nil or type(Game.RegisterFunction) ~= "function" then
		print(LOG .. "Game.RegisterFunction is unavailable")
		return
	end
	for name, handler in pairs({ VoxDeorumDiplomacyLock = diplomacyLock, VoxDeorumDiplomacyLockDealPermit = dealPermit }) do
		local ok, err = pcall(Game.RegisterFunction, name, handler)
		if not ok then print(LOG .. name .. " registration failed: " .. tostring(err)) end
	end
end)

-- ===== Turn changes =====

-- Run a step and only log its error, so a failure never stops the game's turn.
local function safely(name, step, ...)
	local ok, err = pcall(step, ...)
	if not ok then print(LOG .. name .. " failed: " .. tostring(err)) end
end

GameEvents.PlayerDoneTurn.Add(function(playerID, nextPlayerID)
	m_turnOf = nextPlayerID
	m_inPause, m_permit, m_dealPermit, m_joint = {}, {}, {}, {}
	if nextPlayerID ~= nil and m_players[nextPlayerID] then safely("support on", supportOn, nextPlayerID) end
end)
GameEvents.PlayerDoTurn.Add(function(playerID)
	m_turnOf = playerID
	m_permit, m_dealPermit, m_joint = {}, {}, {}
	m_inPause[playerID] = true
	if not m_players[playerID] then return end
	safely("support off", supportOff, playerID)
	m_players[playerID] = m_players[playerID] - 1
	if m_players[playerID] <= 0 then safely("release", setLocked, playerID, false) end
end)

-- ===== Load =====

load()
print(LOG .. "loaded")
