-- get-nukes: the player's nuclear units, their legal targets, how to get more, and past strikes.
-- Arguments: playerID
local me = Players[playerID]
local team = me:GetTeam()
local out = {}
local units = Nuke.units(playerID)

-- Known foreign cities, for target search.
local targets = {}
for i = 0, GameDefines.MAX_CIV_PLAYERS - 1 do
  local p = Players[i]
  if i ~= playerID and p and p:IsAlive() and not p:IsBarbarian() and Direct.hasMet(playerID, i) then
    for c in p:Cities() do
      if c:Plot():IsRevealed(team, false) then table.insert(targets, c) end
    end
  end
end

if #units == 0 then
  table.insert(out, "You have no nuclear units.")
else
  table.insert(out, string.format("Your nuclear units (%d). Blast radius %d tiles around the target.", #units, Nuke.RADIUS))
  for _, u in ipairs(units) do
    local range = u:Range()
    local rangeText = (range and range > 0) and (range .. " tiles") or "unlimited"
    table.insert(out, string.format("- %s at (%d,%d), range %s:", Direct.unitName(u), u:GetX(), u:GetY(), rangeText))
    local list = {}
    for _, c in ipairs(targets) do
      if Nuke.canStrike(u, c:GetX(), c:GetY()) then
        local b = Nuke.blast(playerID, c:GetX(), c:GetY())
        local note = ""
        if #b.newWar > 0 then note = note .. " NEW WAR with " .. table.concat(b.newWar, ", ") end
        if b.ownCities > 0 or b.ownUnits > 0 then note = note .. string.format(" hits your own %d cities and %d units", b.ownCities, b.ownUnits) end
        table.insert(list, { d = Direct.dist(u:GetX(), u:GetY(), c:GetX(), c:GetY()),
          s = string.format("%s (%d,%d) of %s, population %d, %d tiles away%s",
            c:GetName(), c:GetX(), c:GetY(), Direct.knownName(playerID, c:GetOwner()), c:GetPopulation(),
            Direct.dist(u:GetX(), u:GetY(), c:GetX(), c:GetY()), note) })
      end
    end
    table.sort(list, function(a, b) return a.d < b.d end)
    if #list == 0 then
      table.insert(out, "  no known foreign city is in range from here.")
    else
      for i, t in ipairs(list) do
        if i > 8 then table.insert(out, string.format("  ... and %d more cities in range.", #list - 8)); break end
        table.insert(out, "  " .. t.s)
      end
    end
  end
end

-- How to get more nuclear units.
local buildable = {}
for row in GameInfo.Units() do
  if row.NukeDamageLevel and row.NukeDamageLevel > 0 then
    local best, bestTurns = nil, 9999
    for c in me:Cities() do
      if Direct.withProductionPermit(playerID, function() return c:CanTrain(row.ID) end) then
        local t = c:GetUnitProductionTurnsLeft(row.ID, 0)
        if t < bestTurns then best, bestTurns = c, t end
      end
    end
    if best then table.insert(buildable, string.format("%s (fastest in %s, %d turns)", Direct.text(row.Description), best:GetName(), bestTurns)) end
  end
end
if #buildable > 0 then
  table.insert(out, "You can build now: " .. table.concat(buildable, "; ") .. ".")
else
  table.insert(out, "You cannot build nuclear units yet (you need the technology and the Manhattan Project, and uranium for each unit).")
end

local log = Nuke.logFor(playerID)
if #log > 0 then
  table.insert(out, "Recent strike results:")
  for i = math.max(1, #log - 4), #log do
    local e = log[i]
    table.insert(out, string.format("- turn %d, target (%d,%d): %s", e.turn, e.x, e.y, e.result))
  end
end
return { Text = table.concat(out, "\n") }
