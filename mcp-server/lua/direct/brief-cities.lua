-- get-turn-brief, part 4: cities, resources, workers, expansion and purchases.

-- ===== Cities =====
local cityLines, unhappyDetails, buys = {}, {}, {}
local unimprovedWorked, pillaged = 0, 0
for _, city in ipairs(myCities) do
  local name = city:GetName()
  local pop = city:GetPopulation()
  local food = city:FoodDifference()
  local prod = S(function() return city:GetYieldRate(PROD) end) or 0
  local flags = {}
  if city:IsCapital() then table.insert(flags, "capital") end
  if city:IsPuppet() then table.insert(flags, "puppet") end
  if S(function() return city:IsResistance() end) then table.insert(flags, "in resistance") end
  if S(function() return city:IsRazing() end) then table.insert(flags, "being razed") end
  local foodText = (food >= 0 and "+" or "") .. food .. " food"
  if food < 0 then
    foodText = foodText .. " (starving)"
    alert(URGENT, name .. " is starving (" .. food .. " food). Its tiles or specialists must change, or it loses population.")
  elseif food == 0 and not city:IsFoodProduction() and not city:IsPuppet() then
    foodText = foodText .. " (not growing)"
    alert(CHECK, name .. " does not grow (0 food surplus). Consider Growth flavor or a food building.")
  end

  local what = "nothing"
  local key = city:GetProductionNameKey()
  if key and key ~= "" then
    local turnsLeft = city:GetProductionTurnsLeft()
    what = Direct.text(key) .. ", " .. turnsLeft .. " turns"
    local bID, uID = city:GetProductionBuilding(), city:GetProductionUnit()
    local isWonder = false
    if bID and bID >= 0 then
      local row = GameInfo.Buildings[bID]
      local class = row and GameInfo.BuildingClasses[row.BuildingClass]
      isWonder = class and ((class.MaxGlobalInstances or 0) > 0 or (class.MaxPlayerInstances or 0) > 0)
    end
    if not city:IsPuppet() and not city:IsProductionProcess() then
      if (not isWonder and turnsLeft > 15) or (isWonder and turnsLeft > 30) then
        alert(CHECK, string.format("%s needs %d turns for %s. Buy it, switch to something faster, or accept the wait.", name, turnsLeft, Direct.text(key)))
      end
      local cost, can = nil, false
      if uID and uID >= 0 then
        cost = S(function() return city:GetUnitPurchaseCost(uID) end)
        can = S(function() return city:IsCanPurchase(true, true, uID, -1, -1, GOLD) end)
      elseif bID and bID >= 0 then
        cost = S(function() return city:GetBuildingPurchaseCost(bID) end)
        can = S(function() return city:IsCanPurchase(true, true, -1, bID, -1, GOLD) end)
      end
      if can and cost and cost > 0 and turnsLeft > 2 then
        table.insert(buys, { text = string.format("%s in %s for %d gold (saves %d turns)", Direct.text(key), name, cost, turnsLeft), cost = cost })
      end
    end
  elseif not city:IsPuppet() then
    alert(URGENT, name .. " is building nothing. Use set-city-production.")
  end

  local unh = S(function() return city:GetUnhappinessAggregated() end) or 0
  local line = string.format("- %s (%spop %d, %s, %d production): %s.", name,
    #flags > 0 and (table.concat(flags, ", ") .. ", ") or "", pop, foodText, prod, what)
  if unh > 0 then line = line .. " Unhappiness " .. unh .. "." end
  local hp = Direct.cityHealth(city)
  if hp < 100 then line = line .. " Health " .. hp .. "%." end
  table.insert(cityLines, line)
  if unh >= 2 and not city:IsPuppet() then
    local why = Direct.plain(S(function() return city:GetCityUnhappinessBreakdown(true, false) end) or "")
    if why ~= "" then table.insert(unhappyDetails, { unh = unh, text = name .. ": " .. string.sub(why, 1, 420) }) end
  end

  -- Worked tiles without improvement, and pillaged tiles.
  for i = 0, city:GetNumCityPlots() - 1 do
    local plot = city:GetCityIndexPlot(i)
    if plot and plot:GetOwner() == playerID then
      if S(function() return plot:IsImprovementPillaged() end) then pillaged = pillaged + 1 end
      if city:IsWorkingPlot(plot) and not plot:IsCity() and not plot:IsWater() and plot:GetImprovementType() == -1 then
        unimprovedWorked = unimprovedWorked + 1
      end
    end
  end
end

-- ===== Resources =====
local strategic, spareLux, unimprovedRes = {}, {}, {}
for row in GameInfo.Resources() do
  local revealed = not row.TechReveal or Catalog.hasTech(me, row.TechReveal)
  if revealed then
    local total = S(function() return me:GetNumResourceTotal(row.ID, true) end) or 0
    local avail = S(function() return me:GetNumResourceAvailable(row.ID, true) end) or 0
    if row.ResourceUsage == 1 then
      local used = S(function() return me:GetNumResourceUsed(row.ID) end) or 0
      if total > 0 or used > 0 then
        table.insert(strategic, string.format("%s %d free of %d", Catalog.rowName(row), avail, total))
      end
      if avail < 0 then
        alert(URGENT, string.format("%s deficit (%d): units that need it fight at a penalty. Get more or disband some.", Catalog.rowName(row), avail))
      end
    elseif row.ResourceUsage == 2 and avail >= 2 then
      table.insert(spareLux, Catalog.rowName(row) .. " x" .. avail)
    end
  end
end
-- Revealed luxury and strategic resources in your land without an improvement.
-- Neighboring cities share tiles, so each tile is counted once.
local seenResourcePlots = {}
for _, city in ipairs(myCities) do
  for i = 0, city:GetNumCityPlots() - 1 do
    local plot = city:GetCityIndexPlot(i)
    local plotKey = plot and (plot:GetX() .. "," .. plot:GetY())
    if plot and not seenResourcePlots[plotKey] and plot:GetOwner() == playerID and plot:GetImprovementType() == -1 and not plot:IsCity() then
      seenResourcePlots[plotKey] = true
      local r = plot:GetResourceType(me:GetTeam())
      if r and r >= 0 then
        local row = GameInfo.Resources[r]
        if row and row.ResourceUsage and row.ResourceUsage > 0 and #unimprovedRes < 6 then
          table.insert(unimprovedRes, string.format("%s at %d,%d (%s)", Catalog.rowName(row), plot:GetX(), plot:GetY(), Catalog.resourceUse(me, row)))
        end
      end
    end
  end
end

-- ===== Workers =====
local cityCount = #myCities
-- A Worker already in production or queued turns the alert into a reminder with the turns and price.
local function isWorker(unitID)
  local row = unitID and unitID >= 0 and GameInfo.Units[unitID]
  return row and GameInfoTypes[row.Class] == workerClass
end
local workerBuild
for _, city in ipairs(myCities) do
  local uID = city:GetProductionUnit()
  if isWorker(uID) then
    local cost = S(function() return city:GetUnitPurchaseCost(uID) end)
    local can = S(function() return city:IsCanPurchase(true, true, uID, -1, -1, GOLD) end)
    workerBuild = string.format("a Worker is in production in %s, %d turns left%s", city:GetName(),
      city:GetProductionTurnsLeft(), (can and cost) and string.format("; buying it now costs %d gold", cost) or "")
    break
  end
  local queued = S(function() return city:GetOrderQueueLength() end) or 0
  for i = 1, queued - 1 do
    local orderType, data = city:GetOrderFromQueue(i)
    if orderType == OrderTypes.ORDER_TRAIN and isWorker(data) then
      workerBuild = workerBuild or string.format("a Worker is queued in %s after its current build", city:GetName())
    end
  end
end
if cityCount > 0 and workers == 0 and turn > 15 and workerBuild then
  alert(CHECK, "You have no workers yet, so no tiles are improved: " .. workerBuild .. ".")
elseif cityCount > 0 and workers == 0 and turn > 15 then
  alert(URGENT, "You have no workers, so no tiles are improved, and none is in production. Build or buy one, or raise the TileImprovement flavor.")
elseif cityCount > 0 and unimprovedWorked > cityCount * 2 then
  alert(CHECK, string.format("%d worked tiles have no improvement and you have %d workers for %d cities. More workers or the TileImprovement flavor would raise yields.", unimprovedWorked, workers, cityCount))
end
if pillaged > 0 then alert(CHECK, pillaged .. " pillaged tiles in your land. Workers should repair them.") end
if #unimprovedRes > 0 then
  alert(NOTE, "Resources in your land without an improvement: " .. table.concat(unimprovedRes, ", ") .. ".")
end

-- ===== Expansion pace =====
-- Strong players have about 2 cities by turn 30, 3 by 45, 4 by 60 and 5 by 80 on Standard speed.
-- A Settler cannot be bought with gold in Vox Populi: it is built from production and food.
local speedRow = GameInfo.GameSpeeds[Game.GetGameSpeedType()]
local speedPct = ((speedRow and speedRow.GrowthPercent) or 100) / 100
local expected, markTurn = 0, 0
for _, mark in ipairs({ {30, 2}, {45, 3}, {60, 4}, {80, 5} }) do
  local t = math.floor(mark[1] * speedPct)
  if turn >= t then expected, markTurn = mark[2], t end
end
local settlerIDs = {}
for row in GameInfo.Units() do
  if row.Class == "UNITCLASS_SETTLER" then table.insert(settlerIDs, row.ID) end
end
-- Whether a unit type is a Settler.
local function isSettler(unitID)
  local row = unitID and unitID >= 0 and GameInfo.Units[unitID]
  return row and row.Class == "UNITCLASS_SETTLER"
end
local pipeline, candidates = {}, {}
for _, city in ipairs(myCities) do
  local orders = {}
  local firstLeft = nil
  if isSettler(city:GetProductionUnit()) then
    firstLeft = city:GetProductionTurnsLeft()
    table.insert(orders, string.format("one in production, %d turns left", firstLeft))
  end
  local queued = S(function() return city:GetOrderQueueLength() end) or 0
  for i = 1, queued - 1 do
    local orderType, data = city:GetOrderFromQueue(i)
    if orderType == OrderTypes.ORDER_TRAIN and isSettler(data) then
      table.insert(orders, string.format("one queued as item %d", i + 1))
    end
  end
  if #orders > 0 then
    table.insert(pipeline, string.format("%s: %s", city:GetName(), table.concat(orders, ", ")))
    -- Every turn while a Settler is coming: is its escort there?
    local n = #orders + (waitingIn[city:GetID()] or 0)
    local escorts, others, held = guardsNear(city:GetX(), city:GetY(), 3)
    local short = escortShortText(n, escorts, others, held)
    local what = string.format("%d Settler(s) coming in %s (%s)", #orders, city:GetName(), table.concat(orders, ", "))
    if not short then
      alert(NOTE, string.format("%s. Escort ready: %d unit(s) free to escort within 3 tiles for %d Settler(s), and a unit to stay. Keep them near %s until the Settlers leave.",
        what, escorts, n, city:GetName()))
    else
      local near = hostileNear(city:GetX(), city:GetY(), 5)
      alert((firstLeft and firstLeft <= 3) and URGENT or CHECK, string.format("%s. Escort: %s%s. %s The in-game AI keeps a Settler in the city until its escort is there. Train or buy an escort before the Settler%s (set-city-production with Mode first, or buy-in-city). %s",
        what, short, near > 0 and string.format("; %d hostile unit(s) within 5 tiles", near) or "", ESCORT_RULE, fastestGuard(city), ESCORT_TIP))
    end
  else
    for _, sID in ipairs(settlerIDs) do
      if S(function() return city:CanTrain(sID) end) then
        local t = S(function() return city:GetUnitProductionTurnsLeft(sID, 0) end)
        table.insert(candidates, string.format("%s (size %d, about %s turns)", city:GetName(), city:GetPopulation(), t and tostring(t) or "?"))
        break
      end
    end
  end
end
local coming = cityCount + settlers
if cityCount > 0 and cityCount < 8 and expected > 0 and coming < expected then
  local parts = { string.format("Expansion is behind: %d %s and %d Settler(s) at turn %d; strong players have %d cities by turn %d.",
    cityCount, cityCount == 1 and "city" or "cities", settlers, turn, expected, markTurn) }
  if #pipeline > 0 then table.insert(parts, "Coming: " .. table.concat(pipeline, "; ") .. ".") end
  if #candidates > 0 then
    table.insert(parts, "Can train a Settler now and is not: " .. table.concat(candidates, ", ") .. ".")
  elseif #pipeline == 0 then
    table.insert(parts, "No city can train a Settler yet: it needs Pottery and 4 citizens, so grow a city to 4.")
  end
  table.insert(parts, "A Settler cannot be bought with gold; improved food and production tiles build it faster. Put Settlers ahead of everything but needed defence.")
  -- Urgent only when it is two cities behind and a city could start a Settler now.
  alert((expected - coming >= 2 and #candidates > 0) and URGENT or CHECK, table.concat(parts, " "))
end
-- ===== Gold to spend =====
table.sort(buys, function(a, b) return a.cost < b.cost end)
if #buys > 0 then
  local list = {}
  for i = 1, math.min(3, #buys) do table.insert(list, buys[i].text) end
  alert(NOTE, "Gold " .. gold .. " can buy now: " .. table.concat(list, "; ") .. ".")
elseif gold >= 400 and gpt >= 0 then
  alert(NOTE, "You hold " .. gold .. " gold. Unspent gold does nothing: buy what speeds your plan (get-build-options shows prices), unless you are saving for a target.")
end
if #spareLux > 0 then alert(NOTE, "Spare luxuries you could trade: " .. table.concat(spareLux, ", ") .. ".") end
