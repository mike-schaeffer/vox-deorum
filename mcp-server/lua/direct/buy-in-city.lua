-- buy-in-city: buy a unit or project at once with gold or faith; for a building, gold is an investment in Vox Populi.
-- Arguments: playerID, cityName, itemName, currency ("gold" or "faith")
return Direct.withProductionPermit(playerID, function()
  local me = Players[playerID]
  local city = Direct.findOwnCity(playerID, cityName)
  if not city then return { Error = "You have no city named '" .. tostring(cityName) .. "'. Your cities: " .. Direct.ownCityNames(playerID) } end
  local kind, id, display = Direct.findItem(itemName)
  if not kind then
    return { Error = "No unit, building or project is named '" .. tostring(itemName) .. "'. Call get-build-options for exact names and prices." }
  end

  local useFaith = Direct.lower(currency) == "faith"
  local yield = useFaith and Direct.enum(YieldTypes, "YIELD_FAITH", 5) or Direct.enum(YieldTypes, "YIELD_GOLD", 2)
  local u, b, p = -1, -1, -1
  local cost = 0
  if kind == "Unit" then
    u = id
    cost = useFaith and city:GetUnitFaithPurchaseCost(id, true) or city:GetUnitPurchaseCost(id)
  elseif kind == "Building" then
    b = id
    cost = useFaith and city:GetBuildingFaithPurchaseCost(id) or city:GetBuildingPurchaseCost(id)
  else
    p = id
    if useFaith then return { Error = "Projects cannot be bought with faith." } end
    cost = city:GetProjectPurchaseCost(id)
  end

  local have = useFaith and me:GetFaith() or me:GetGold()
  local cname = useFaith and "faith" or "gold"
  if not city:IsCanPurchase(false, true, u, b, p, yield) then
    local why = ""
    local ok, tip = pcall(function()
      if u >= 0 then return useFaith and city:GetFaithPurchaseUnitTooltip(u) or city:GetPurchaseUnitTooltip(u) end
      if b >= 0 then return useFaith and city:GetFaithPurchaseBuildingTooltip(b) or city:GetPurchaseBuildingTooltip(b) end
      return ""
    end)
    if ok and tip and Direct.plain(tip) ~= "" then why = " The game says: " .. Direct.plain(tip) end
    return { Error = string.format("%s cannot be bought in %s with %s.%s Call get-build-options for what can be bought.", display, city:GetName(), cname, why) }
  end
  if not city:IsCanPurchase(true, true, u, b, p, yield) then
    return { Error = string.format("%s: %s. It costs %d %s and you have %d.", display, Direct.purchaseRefusal(city, u, have, cost, cname), cost, cname, have) }
  end

  city:Purchase(u, b, p, yield)
  local left = useFaith and me:GetFaith() or me:GetGold()
  local spent = have - left
  if spent <= 0 then
    return { Error = "The game did not complete the purchase of " .. display .. " in " .. city:GetName() .. "." }
  end
  -- Vox Populi: gold spent on a building is an investment. It cuts the remaining production
  -- instead of finishing the building, which still has to be produced.
  if kind == "Building" and city:GetNumRealBuilding(id) == 0 then
    local turns = city:GetBuildingProductionTurnsLeft(id, 0)
    local queued = city:GetProductionBuilding() == id
    local advice = queued and "It is being produced now."
      or "It is NOT what the city produces now: put it first with set-city-production (Mode first), or the investment waits."
    return {
      Text = string.format("Invested %d %s in %s in %s. In Vox Populi this does not finish the building: it cuts the production still needed, and the building needs about %d more turns of production. %s You have %d %s left.",
        spent, cname, display, city:GetName(), turns, advice, left, cname),
      Summary = string.format("Invested %d %s in %s in %s", spent, cname, display, city:GetName())
    }
  end
  return {
    Text = string.format("Bought %s in %s for %d %s. You have %d %s left.", display, city:GetName(), spent, cname, left, cname),
    Summary = string.format("Bought %s in %s for %d %s", display, city:GetName(), spent, cname)
  }
end)
