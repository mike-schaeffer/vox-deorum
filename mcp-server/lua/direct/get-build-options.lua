-- get-build-options: what one of the player's cities can build now, with turns and purchase prices.
-- Arguments: playerID, cityName
return Direct.withProductionPermit(playerID, function()
  local me = Players[playerID]
  local city = Direct.findOwnCity(playerID, cityName)
  if not city then return { Error = "You have no city named '" .. tostring(cityName) .. "'. Your cities: " .. Direct.ownCityNames(playerID) } end

  local GOLD = Direct.enum(YieldTypes, "YIELD_GOLD", 2)
  local FAITH = Direct.enum(YieldTypes, "YIELD_FAITH", 5)

  -- The prices of an item in gold and faith, with the reason when the city cannot buy it now.
  local function price(unitID, buildingID, projectID, cost, faithCost)
    local parts = {}
    if cost and cost > 0 and city:IsCanPurchase(false, true, unitID, buildingID, projectID, GOLD) then
      local note = city:IsCanPurchase(true, true, unitID, buildingID, projectID, GOLD) and ""
        or " (" .. Direct.purchaseRefusal(city, unitID, me:GetGold(), cost, "gold") .. ")"
      table.insert(parts, cost .. " gold" .. note)
    end
    if faithCost and faithCost > 0 and city:IsCanPurchase(false, true, unitID, buildingID, projectID, FAITH) then
      local note = city:IsCanPurchase(true, true, unitID, buildingID, projectID, FAITH) and ""
        or " (" .. Direct.purchaseRefusal(city, unitID, me:GetFaith(), faithCost, "faith") .. ")"
      table.insert(parts, faithCost .. " faith" .. note)
    end
    if #parts == 0 then return "" end
    return ", buy for " .. table.concat(parts, " or ")
  end

  local out = {}
  local current = "nothing"
  if city:GetProductionNameKey() and city:GetProductionNameKey() ~= "" then
    current = Direct.text(city:GetProductionNameKey()) .. " (" .. city:GetProductionTurnsLeft() .. " turns)"
  end
  table.insert(out, string.format("%s: population %d, producing %s. You have %d gold and %d faith.",
    city:GetName(), city:GetPopulation(), current, me:GetGold(), me:GetFaith()))

  table.insert(out, "Units:")
  local n = 0
  for row in GameInfo.Units() do
    if city:CanTrain(row.ID) then
      local s = ""
      if row.Combat and row.Combat > 0 then s = s .. ", strength " .. row.Combat end
      if row.RangedCombat and row.RangedCombat > 0 then s = s .. ", ranged " .. row.RangedCombat .. " range " .. (row.Range or 0) end
      local turns = city:GetUnitProductionTurnsLeft(row.ID, 0)
      table.insert(out, string.format("- %s: %d turns%s%s", Direct.text(row.Description), turns, s,
        price(row.ID, -1, -1, city:GetUnitPurchaseCost(row.ID), city:GetUnitFaithPurchaseCost(row.ID, true))))
      n = n + 1
    end
  end
  if n == 0 then table.insert(out, "- none") end

  table.insert(out, "Buildings and wonders:")
  n = 0
  for row in GameInfo.Buildings() do
    if city:CanConstruct(row.ID) then
      local turns = city:GetBuildingProductionTurnsLeft(row.ID, 0)
      table.insert(out, string.format("- %s: %d turns%s", Direct.text(row.Description), turns,
        price(-1, row.ID, -1, city:GetBuildingPurchaseCost(row.ID), city:GetBuildingFaithPurchaseCost(row.ID))))
      n = n + 1
    end
  end
  if n == 0 then table.insert(out, "- none") end

  table.insert(out, "Projects:")
  n = 0
  for row in GameInfo.Projects() do
    if city:CanCreate(row.ID) then
      local turns = city:GetProjectProductionTurnsLeft(row.ID, 0)
      table.insert(out, string.format("- %s: %d turns%s", Direct.text(row.Description), turns,
        price(-1, -1, row.ID, city:GetProjectPurchaseCost(row.ID), 0)))
      n = n + 1
    end
  end
  if n == 0 then table.insert(out, "- none") end
  table.insert(out, "Use these exact names with set-city-production and buy-in-city.")
  return { Text = table.concat(out, "\n") }
end)
