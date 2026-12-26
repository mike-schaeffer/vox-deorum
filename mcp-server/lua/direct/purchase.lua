-- Why the game will not sell something now. Put after helpers.lua.

-- Return why a city cannot buy an item that it offers for sale: too little gold or faith, a building the
-- city must have to buy the unit with gold (a Caravan needs a Caravansary), or another game rule such
-- as a purchase cooldown, resistance in the city or no room for the unit on its tile.
function Direct.purchaseRefusal(city, unitID, have, cost, currency)
  if have < cost then return "not enough " .. currency end
  if currency == "gold" and unitID >= 0 then
    local unit = GameInfo.Units[unitID]
    for r in GameInfo.Unit_BuildingClassPurchaseRequireds{ UnitType = unit.Type } do
      local class = GameInfo.BuildingClasses[r.BuildingClassType]
      if class and city:GetNumBuildingClass(class.ID) == 0 then
        local b = class.DefaultBuilding and GameInfo.Buildings[class.DefaultBuilding]
        return "cannot buy here: needs a " .. (b and Direct.text(b.Description) or class.Type) .. " in this city"
      end
    end
  end
  return "cannot buy here now, although you have enough " .. currency
end
