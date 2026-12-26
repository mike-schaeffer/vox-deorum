-- set-city-production: put a unit, building or project into one of the player's city queues.
-- Arguments: playerID, cityName, itemName, mode ("replace", "first" or "append")
return Direct.withProductionPermit(playerID, function()
  local city = Direct.findOwnCity(playerID, cityName)
  if not city then return { Error = "You have no city named '" .. tostring(cityName) .. "'. Your cities: " .. Direct.ownCityNames(playerID) } end
  local kind, id, display = Direct.findItem(itemName)
  if not kind then
    return { Error = "No unit, building or project is named '" .. tostring(itemName) .. "'. Call get-build-options for the exact names in " .. city:GetName() .. "." }
  end

  local orderType, can
  if kind == "Unit" then
    orderType = Direct.enum(OrderTypes, "ORDER_TRAIN", 0)
    can = city:CanTrain(id)
  elseif kind == "Building" then
    orderType = Direct.enum(OrderTypes, "ORDER_CONSTRUCT", 1)
    can = city:CanConstruct(id)
  else
    orderType = Direct.enum(OrderTypes, "ORDER_CREATE", 2)
    can = city:CanCreate(id)
  end
  if not can then
    local why = ""
    local ok, tip = pcall(function()
      if kind == "Unit" then return city:CanTrainTooltip(id)
      elseif kind == "Building" then return city:CanConstructTooltip(id)
      else return city:CanCreateTooltip(id) end
    end)
    if ok and tip and Direct.plain(tip) ~= "" then why = " The game says: " .. Direct.plain(tip) end
    return { Error = city:GetName() .. " cannot build " .. display .. " now." .. why .. " Call get-build-options for what it can build." }
  end

  -- The production queue of a city as text.
  local function queueText()
    local items = {}
    for i = 0, city:GetOrderQueueLength() - 1 do
      local t, d = city:GetOrderFromQueue(i)
      local row = nil
      if t == Direct.enum(OrderTypes, "ORDER_TRAIN", 0) then row = GameInfo.Units[d]
      elseif t == Direct.enum(OrderTypes, "ORDER_CONSTRUCT", 1) then row = GameInfo.Buildings[d]
      elseif t == Direct.enum(OrderTypes, "ORDER_CREATE", 2) then row = GameInfo.Projects[d]
      elseif t == Direct.enum(OrderTypes, "ORDER_MAINTAIN", 3) then row = GameInfo.Processes[d] end
      table.insert(items, row and Direct.text(row.Description) or "?")
    end
    if #items == 0 then return "empty" end
    return table.concat(items, ", then ")
  end

  local before = queueText()
  mode = Direct.lower(mode)
  -- A city builds a building or a project once, but the game accepts it into the queue again.
  if kind ~= "Unit" and mode ~= "replace" then
    for i = city:GetOrderQueueLength() - 1, 0, -1 do
      local t, d = city:GetOrderFromQueue(i)
      if t == orderType and d == id then
        if mode ~= "first" then
          return { Error = display .. " is already in the queue of " .. city:GetName() .. " [" .. before .. "]. Use mode first to move it to the front." }
        end
        city:PopOrder(i)
      end
    end
  end
  if mode == "replace" then
    city:PushOrder(orderType, id, -1, 0, true, false)
  elseif mode == "first" then
    city:PushOrder(orderType, id, -1, 0, false, false)
  else
    mode = "append"
    city:PushOrder(orderType, id, -1, 0, false, true)
  end
  local after = queueText()
  local turnsLeft = 0
  if kind == "Unit" then turnsLeft = city:GetUnitProductionTurnsLeft(id, 0)
  elseif kind == "Building" then turnsLeft = city:GetBuildingProductionTurnsLeft(id, 0)
  else turnsLeft = city:GetProjectProductionTurnsLeft(id, 0) end

  return {
    Text = string.format("%s: queue was [%s], now [%s]. %s takes about %d turns here.", city:GetName(), before, after, display, turnsLeft),
    Summary = string.format("%s in %s (%s)", display, city:GetName(), mode)
  }
end)
