-- Catalog, items: what a unit, building or project needs, and which city can build it now.
-- Put after technologies.lua.

-- The Type of the player's civilization.
function Catalog.civType(me)
  local civ = GameInfo.Civilizations[me:GetCivilizationType()]
  return civ and civ.Type or ""
end

-- Resources a unit or building consumes: list of {id, name, amount}.
function Catalog.resourceNeeds(tableName, keyField, typeName)
  local out = {}
  local ok = pcall(function()
    for r in GameInfo[tableName]{ [keyField] = typeName } do
      local res = GameInfo.Resources[r.ResourceType]
      if res then table.insert(out, { id = res.ID, name = Catalog.rowName(res), amount = r.Cost or 1 }) end
    end
  end)
  return out
end

-- The resources an item takes and how many the player has free.
function Catalog.resourceLine(me, needs)
  local parts = {}
  for _, n in ipairs(needs) do
    table.insert(parts, string.format("%d %s (you have %d free)", n.amount, n.name, me:GetNumResourceAvailable(n.id, true)))
  end
  return table.concat(parts, ", ")
end

-- Which civilization builds this unit or building as its unique, if any.
function Catalog.uniqueOwner(overrideTable, field, typeName)
  local owner = nil
  pcall(function()
    for r in GameInfo[overrideTable]{ [field] = typeName } do
      if r.CivilizationType and r.CivilizationType ~= "CIVILIZATION_BARBARIAN" and r.CivilizationType ~= "CIVILIZATION_MINOR" then
        owner = r.CivilizationType
      end
    end
  end)
  return owner
end

-- Your civilization's replacement for a generic unit or building class, if you have one.
function Catalog.ownReplacement(me, overrideTable, classField, classType, itemField)
  local rep = nil
  pcall(function()
    for r in GameInfo[overrideTable]{ CivilizationType = Catalog.civType(me), [classField] = classType } do
      rep = r[itemField]
    end
  end)
  return rep
end

-- Where the player can build an item now, and why not elsewhere. Kind is Unit, Building or Project.
-- Returns a list of lines.
function Catalog.buildStatus(me, kind, row, maxReasons)
  local lines = {}
  local can, reasons, order = {}, {}, {}
  for city in me:Cities() do
    local ok, turns, tip
    if kind == "Unit" then
      ok = city:CanTrain(row.ID)
      if ok then turns = city:GetUnitProductionTurnsLeft(row.ID, 0) else tip = Catalog.safe(function() return city:CanTrainTooltip(row.ID) end) end
    elseif kind == "Building" then
      ok = city:CanConstruct(row.ID)
      if ok then turns = city:GetBuildingProductionTurnsLeft(row.ID, 0) else tip = Catalog.safe(function() return city:CanConstructTooltip(row.ID) end) end
    else
      ok = city:CanCreate(row.ID)
      if ok then turns = city:GetProjectProductionTurnsLeft(row.ID, 0) else tip = Catalog.safe(function() return city:CanCreateTooltip(row.ID) end) end
    end
    if ok then
      table.insert(can, string.format("%s %d turns", city:GetName(), turns))
    else
      local why = Direct.plain(tip or "")
      if why == "" then why = "not allowed here" end
      if not reasons[why] then reasons[why] = {}; table.insert(order, why) end
      table.insert(reasons[why], city:GetName())
    end
  end
  if #can > 0 then table.insert(lines, "Can build now in: " .. table.concat(can, ", ") .. ".") end
  local shown = 0
  for _, why in ipairs(order) do
    shown = shown + 1
    if shown > (maxReasons or 3) then break end
    table.insert(lines, string.format("Not in %s: %s", table.concat(reasons[why], ", "), why))
  end
  if #can == 0 and #order == 0 then table.insert(lines, "You have no cities.") end
  return lines
end

-- Structural requirements of a unit, building or project: technology, resources, uniqueness.
function Catalog.requirementLines(me, kind, row)
  local lines = {}
  if row.PrereqTech then
    local have = Catalog.hasTech(me, row.PrereqTech)
    table.insert(lines, "Needs technology " .. Catalog.techName(row.PrereqTech) .. (have and " (researched)." or " (not researched)."))
  end
  if row.ObsoleteTech and kind == "Unit" then
    table.insert(lines, "Becomes obsolete with " .. Catalog.techName(row.ObsoleteTech) .. ".")
  end
  local needs = {}
  if kind == "Unit" then needs = Catalog.resourceNeeds("Unit_ResourceQuantityRequirements", "UnitType", row.Type)
  elseif kind == "Building" then needs = Catalog.resourceNeeds("Building_ResourceQuantityRequirements", "BuildingType", row.Type) end
  if #needs > 0 then table.insert(lines, "Consumes " .. Catalog.resourceLine(me, needs) .. ".") end

  local myCiv = Catalog.civType(me)
  if kind == "Unit" then
    local owner = Catalog.uniqueOwner("Civilization_UnitClassOverrides", "UnitType", row.Type)
    if owner and owner ~= myCiv then
      local civ = GameInfo.Civilizations[owner]
      table.insert(lines, "Unique unit of " .. (civ and Direct.text(civ.ShortDescription) or owner) .. "; you cannot build it.")
    end
    local rep = Catalog.ownReplacement(me, "Civilization_UnitClassOverrides", "UnitClassType", row.Class, "UnitType")
    if rep and rep ~= row.Type then
      local r = GameInfo.Units[rep]
      table.insert(lines, "Your civilization builds " .. Catalog.rowName(r) .. " instead.")
    end
  elseif kind == "Building" then
    local owner = Catalog.uniqueOwner("Civilization_BuildingClassOverrides", "BuildingType", row.Type)
    if owner and owner ~= myCiv then
      local civ = GameInfo.Civilizations[owner]
      table.insert(lines, "Unique building of " .. (civ and Direct.text(civ.ShortDescription) or owner) .. "; you cannot build it.")
    end
    local rep = Catalog.ownReplacement(me, "Civilization_BuildingClassOverrides", "BuildingClassType", row.BuildingClass, "BuildingType")
    if rep and rep ~= row.Type then
      local r = GameInfo.Buildings[rep]
      table.insert(lines, "Your civilization builds " .. Catalog.rowName(r) .. " instead.")
    end
    local class = GameInfo.BuildingClasses[row.BuildingClass]
    if class and class.MaxGlobalInstances and class.MaxGlobalInstances > 0 then
      local built = Catalog.safe(function() return Game.IsBuildingClassMaxedOut(class.ID) end)
      table.insert(lines, built and "World wonder: already built by someone." or "World wonder: not built yet.")
    elseif class and class.MaxPlayerInstances and class.MaxPlayerInstances > 0 then
      table.insert(lines, "National wonder: one per civilization.")
    end
  end
  return lines
end
