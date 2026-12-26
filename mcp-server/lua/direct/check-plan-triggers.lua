-- check-plan-triggers: whether the conditions of the player's planned tasks are met now.
-- Arguments: playerID, triggers: one task per line, fields separated by tabs: id, type, item, count, city.
-- Returns one line per task: id, 1 (met), 0 (not met) or ? (cannot check), and the current status,
-- separated by tabs.
-- Fairness: only the player's own empire and civilizations it has met. A civilization it has not
-- met is reported as "not met yet", whether or not it is in the game.

local me = Players[playerID]
local team = Teams[me:GetTeam()]
local S = Catalog.safe

-- The tab-separated fields of a line.
local function split(line)
  local fields = {}
  for field in string.gmatch(line .. "\t", "([^\t]*)\t") do table.insert(fields, field) end
  return fields
end

-- The ID of a met civilization, or nil.
local function metCiv(spec)
  local pid = Direct.findPlayer(me:GetID(), spec)
  if pid and pid ~= me:GetID() then return pid end
end

-- The player's city of that name, or nil.
local function ownCity(spec)
  local city = Direct.findCity(me:GetID(), spec)
  if city and city:GetOwner() == me:GetID() then return city end
end

-- Own units of a unit class in production, as "City in N turns".
local function unitsInProduction(class)
  local list = {}
  for c in me:Cities() do
    local uID = c:GetProductionUnit()
    local row = uID and uID >= 0 and GameInfo.Units[uID]
    if row and GameInfoTypes[row.Class] == class then
      table.insert(list, string.format("%s in %d turns", c:GetName(), c:GetProductionTurnsLeft()))
    end
  end
  return list
end

local checks = {}

checks.turn = function(item, count)
  local now = Game.GetGameTurn()
  return now >= count, string.format("turn %d of %d", now, count)
end

checks.tech = function(item)
  local kind, row = Catalog.find(item)
  if kind ~= "Technology" then return nil, "no technology named " .. item end
  return team:IsHasTech(row.ID), Catalog.techState(me, row.ID)
end

checks.policy = function(item)
  local kind, row = Catalog.find(item)
  if kind == "Policy" then
    local has = me:HasPolicy(row.ID)
    return has, has and "adopted" or "not adopted"
  end
  if kind == "PolicyBranch" then
    local open = me:IsPolicyBranchUnlocked(row.ID)
    return open, open and "opened" or "not opened"
  end
  return nil, "no policy named " .. item
end

checks.units = function(item, count)
  local kind, row = Catalog.find(item)
  if kind ~= "Unit" then return nil, "no unit named " .. item end
  local class = GameInfoTypes[row.Class]
  local n = 0
  for u in me:Units() do
    if u:GetUnitClassType() == class then n = n + 1 end
  end
  local s = string.format("you have %d of %d", n, count)
  local building = unitsInProduction(class)
  if #building > 0 then s = s .. "; in production: " .. table.concat(building, ", ") end
  return n >= count, s
end

checks.cities = function(item, count)
  local n = me:GetNumCities()
  return n >= count, string.format("you have %d of %d cities", n, count)
end

checks.population = function(item, count, cityName)
  local spec = cityName ~= "" and cityName or item
  local city = ownCity(spec)
  if not city then return nil, "you have no city named " .. spec end
  local pop = city:GetPopulation()
  local s = string.format("%s has population %d of %d", city:GetName(), pop, count)
  if pop < count then
    local grow = S(function() return city:GetFoodTurnsLeft() end)
    local surplus = S(function() return city:FoodDifference() end) or 0
    s = s .. ((surplus > 0 and grow) and string.format(", grows in %d turns", grow) or ", not growing")
  end
  return pop >= count, s
end

checks.building = function(item, count, cityName)
  local kind, row = Catalog.find(item)
  if kind ~= "Building" then return nil, "no building named " .. item end
  local cities = {}
  if cityName ~= "" then
    local city = ownCity(cityName)
    if not city then return nil, "you have no city named " .. cityName end
    cities = { city }
  else
    for c in me:Cities() do table.insert(cities, c) end
  end
  -- Any building of the same class counts, so a unique replacement does too.
  local class = row.BuildingClass
  local has, building = {}, {}
  for _, c in ipairs(cities) do
    for b in GameInfo.Buildings() do
      if b.BuildingClass == class and c:IsHasBuilding(b.ID) then
        table.insert(has, c:GetName())
        break
      end
    end
    local bID = c:GetProductionBuilding()
    local r = bID and bID >= 0 and GameInfo.Buildings[bID]
    if r and r.BuildingClass == class then
      table.insert(building, string.format("%s in %d turns", c:GetName(), c:GetProductionTurnsLeft()))
    end
  end
  local s = #has > 0 and ("built in " .. table.concat(has, ", ")) or "not built"
  if #building > 0 then s = s .. "; in production: " .. table.concat(building, ", ") end
  return #has > 0, s
end

checks.gold = function(item, count)
  local g = me:GetGold()
  return g >= count, string.format("%d of %d gold (%+d per turn)", g, count, me:CalculateGoldRate())
end

checks.war = function(item)
  local pid = metCiv(item)
  if not pid then return false, item .. ": not met yet" end
  local war = Direct.atWar(me:GetID(), pid)
  return war, war and "at war" or "at peace"
end

checks.peace = function(item)
  local pid = metCiv(item)
  if not pid then return nil, item .. ": not met yet" end
  local war = Direct.atWar(me:GetID(), pid)
  local s = war and "at war" or "at peace"
  if war then
    local locked = S(function() return team:GetNumTurnsLockedIntoWar(Players[pid]:GetTeam()) end) or 0
    if locked > 0 then s = s .. string.format(", peace possible in %d turns", locked) end
  end
  return not war, s
end

checks.met = function(item)
  local pid = metCiv(item)
  return pid ~= nil, pid and "met" or "not met yet"
end

checks.era = function(item)
  local s = Direct.lower(Direct.trim(item))
  local target
  for row in GameInfo.Eras() do
    local name = Direct.lower(Catalog.rowName(row))
    if name == s or Direct.lower(row.Type) == s or (s ~= "" and string.find(name, s, 1, true)) then
      target = row
      break
    end
  end
  if not target then return nil, "no era named " .. item end
  local current = me:GetCurrentEra()
  return current >= target.ID, "you are in the " .. Catalog.rowName(GameInfo.Eras[current])
end

checks.resource = function(item, count)
  local kind, row = Catalog.find(item)
  if kind ~= "Resource" then return nil, "no resource named " .. item end
  local n = me:GetNumResourceAvailable(row.ID, true)
  return n >= count, string.format("%d available of %d", n, count)
end

local out = {}
for line in string.gmatch(triggers or "", "[^\n]+") do
  local f = split(line)
  local id, kind, item, city = f[1] or "", Direct.lower(f[2] or ""), f[3] or "", f[5] or ""
  local count = tonumber(f[4] or "") or 1
  local met, status
  local check = checks[kind]
  if not check then
    status = "unknown condition type " .. kind
  else
    local ok, a, b = pcall(check, item, count, city)
    if ok then met, status = a, b else status = "could not check: " .. tostring(a) end
  end
  local flag = met == true and "1" or (met == false and "0" or "?")
  table.insert(out, id .. "\t" .. flag .. "\t" .. (string.gsub(status or "", "[\t\n]", " ")))
end

return { Text = table.concat(out, "\n") }
