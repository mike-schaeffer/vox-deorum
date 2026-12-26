-- focus-army: ask the in-game tactical AI to concentrate on an area for the next turns.
-- Arguments: playerID, target
local me = Players[playerID]
local plot, err, city = Direct.resolveTarget(playerID, target)
if not plot then return { Error = err } end
local x, y = plot:GetX(), plot:GetY()
me:AddTemporaryDominanceZone(x, y)
local turns = (GameDefines and GameDefines.AI_TACTICAL_MAP_TEMP_ZONE_TURNS) or 5
local label = city and (city:GetName() .. " (" .. Direct.knownName(playerID, city:GetOwner()) .. ")") or ("(" .. x .. "," .. y .. ")")
local nd, nearest = Direct.nearestOwnCity(playerID, x, y)
local near = nearest and string.format(" Your nearest city is %s, %d tiles away.", nearest:GetName(), nd) or ""
return {
  Text = string.format("The tactical AI will treat the area within 2 tiles of %s as a priority zone for about %d turns.%s Repeat the call to keep the focus longer.", label, turns, near),
  Summary = "Army focus on " .. label
}
