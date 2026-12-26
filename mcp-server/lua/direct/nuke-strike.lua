-- nuke-strike: order a nuclear strike with the game's own CanNukeAt check.
-- Arguments: playerID, target, unitAt, allowNewWar, allowOwnLosses
local me = Players[playerID]
local plot, err, city = Direct.resolveTarget(playerID, target)
if not plot then return { Error = err } end
local x, y = plot:GetX(), plot:GetY()
local label = city and (city:GetName() .. " of " .. Direct.knownName(playerID, city:GetOwner()) .. " (" .. x .. "," .. y .. ")") or ("(" .. x .. "," .. y .. ")")

local units = Nuke.units(playerID)
if #units == 0 then return { Error = "You have no nuclear units. Call get-nukes to see how to get them." } end

-- Pick the unit: the one at unitAt, or the nearest one that can reach the target.
local unit = nil
local ux, uy = Direct.parseXY(unitAt)
for _, u in ipairs(units) do
  if ux then
    if u:GetX() == ux and u:GetY() == uy and Nuke.canStrike(u, x, y) then unit = u; break end
  elseif Nuke.canStrike(u, x, y) then
    if unit == nil or Direct.dist(u:GetX(), u:GetY(), x, y) < Direct.dist(unit:GetX(), unit:GetY(), x, y) then unit = u end
  end
end
if not unit then
  return { Error = "None of your nuclear units can strike " .. label .. " from where they stand (out of range, or the game forbids it). Call get-nukes for legal targets." }
end

local b = Nuke.blast(playerID, x, y)
local objection = Nuke.objection(b, allowNewWar, allowOwnLosses)
if objection then return { Error = objection } end

local hit = {}
for _, c in ipairs(b.cities) do table.insert(hit, c:GetName()) end
local hitText = (#hit > 0) and (" Cities in the blast: " .. table.concat(hit, ", ") .. ".") or ""
local unitText = string.format("%s at (%d,%d)", Direct.unitName(unit), unit:GetX(), unit:GetY())

if me:IsTurnActive() then
  if Nuke.launch(unit, x, y) then
    Nuke.log(playerID, x, y, "LAUNCHED")
    return { Text = "Nuclear strike on " .. label .. " launched with " .. unitText .. "." .. hitText, Summary = "Nuclear strike on " .. label }
  end
  return { Error = "The game refused the strike on " .. label .. "." }
end

-- Not our turn yet: the MCP server launches it when the turn starts (see nuke-launch.lua).
return {
  Pending = true, Unit = unit:GetID(), X = x, Y = y,
  Text = "Nuclear strike on " .. label .. " with " .. unitText .. "." .. hitText,
  Summary = "Nuclear strike on " .. label
}
