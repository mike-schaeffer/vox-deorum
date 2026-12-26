-- Catalog, technologies: what is researched, the path to a technology, and the turns it takes.
-- Put after catalog.lua.

-- Whether the player's team has a technology. A missing requirement counts as met.
function Catalog.hasTech(me, techType)
  if not techType or techType == "" then return true end
  local id = GameInfoTypes[techType]
  if not id then return true end
  return Teams[me:GetTeam()]:IsHasTech(id)
end

-- The display name of a technology.
function Catalog.techName(techType)
  local row = techType and GameInfo.Technologies[techType]
  return row and Catalog.rowName(row) or tostring(techType)
end

-- Unresearched technologies needed for goalID, prerequisites first (the goal is last).
function Catalog.techPath(me, goalID)
  local team = Teams[me:GetTeam()]
  local seen, order = {}, {}
  -- Add a technology after the ones it needs.
  local function visit(id)
    if not id or seen[id] or team:IsHasTech(id) then return end
    seen[id] = true
    local row = GameInfo.Technologies[id]
    if not row then return end
    for pre in GameInfo.Technology_PrereqTechs{ TechType = row.Type } do
      visit(GameInfoTypes[pre.PrereqTech])
    end
    table.insert(order, id)
  end
  visit(goalID)
  return order
end

-- The technology to research next on the way to goalID: a researchable one on the path,
-- preferring the one that finishes soonest. Returns id or nil.
function Catalog.techStep(me, goalID)
  local best, bestTurns = nil, nil
  for _, id in ipairs(Catalog.techPath(me, goalID)) do
    if me:CanResearch(id) then
      local t = Catalog.safe(function() return me:GetResearchTurnsLeft(id, true) end) or 999
      if not best or t < bestTurns then best, bestTurns = id, t end
    end
  end
  return best
end

-- Science still needed for a list of technologies, and the turns that takes at the current rate.
function Catalog.pathTurns(me, path)
  local need = 0
  for _, id in ipairs(path) do
    need = need + math.max(0, (Catalog.safe(function() return me:GetResearchCost(id) end) or 0)
      - (Catalog.safe(function() return me:GetResearchProgress(id) end) or 0))
  end
  local rate = math.max(1, me:GetScience())
  return math.ceil(need / rate)
end

-- "about N turns", or a note that the turns are unknown while science is too low to estimate.
function Catalog.turnsText(me, turns)
  if me:GetScience() < 3 then return "turns unknown until your science grows" end
  return "about " .. turns .. " turns"
end

-- The state of a technology without its name: researched, being researched, open, or how far away.
function Catalog.techState(me, id)
  if Teams[me:GetTeam()]:IsHasTech(id) then return "researched" end
  if me:GetCurrentResearch() == id then
    return string.format("being researched, %d turns left", me:GetResearchTurnsLeft(id, true))
  end
  if me:CanResearch(id) then
    return "open to research now, " .. Catalog.turnsText(me, me:GetResearchTurnsLeft(id, true))
  end
  local path = Catalog.techPath(me, id)
  local step = Catalog.techStep(me, id)
  local names = {}
  for i, t in ipairs(path) do
    if i <= 6 then table.insert(names, Catalog.rowName(GameInfo.Technologies[t])) end
  end
  if #path > 6 then table.insert(names, "...") end
  return string.format("%d %s away, %s (%s)%s", #path, #path == 1 and "technology" or "technologies",
    Catalog.turnsText(me, Catalog.pathTurns(me, path)), table.concat(names, " > "),
    step and ("; open step now: " .. Catalog.rowName(GameInfo.Technologies[step])) or "")
end

-- One line on a technology.
function Catalog.techStatus(me, id)
  return Catalog.rowName(GameInfo.Technologies[id]) .. ": " .. Catalog.techState(me, id) .. "."
end
