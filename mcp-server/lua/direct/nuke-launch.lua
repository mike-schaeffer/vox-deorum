-- Launch step of nuke-strike: runs only when the player's turn is active.
-- Arguments: playerID, unitID, x, y, allowNewWar, allowOwnLosses
local me = Players[playerID]
if not me:IsTurnActive() then return { Waiting = true } end
local u = me:GetUnitByID(unitID)
if u == nil then
  Nuke.log(playerID, x, y, "not launched: the nuclear unit no longer exists")
  return { Error = "Not launched: the nuclear unit no longer exists (destroyed or used) when your turn started." }
end
if not Nuke.canStrike(u, x, y) then
  Nuke.log(playerID, x, y, "not launched: target no longer legal")
  return { Error = "Not launched: when your turn started, the target was no longer legal for this unit (out of range or forbidden)." }
end
-- Other players moved since the order, so the blast may now hit someone else.
local objection = Nuke.objection(Nuke.blast(playerID, x, y), allowNewWar, allowOwnLosses)
if objection then
  Nuke.log(playerID, x, y, "not launched: the blast would have hit others than ordered")
  return { Error = "Not launched when your turn started. " .. objection }
end
if Nuke.launch(u, x, y) then
  Nuke.log(playerID, x, y, "LAUNCHED at the start of turn " .. Game.GetGameTurn())
  return { Text = "LAUNCHED at the start of turn " .. Game.GetGameTurn() .. "." }
end
Nuke.log(playerID, x, y, "not launched: the game refused the strike")
return { Error = "Not launched: the game refused the strike when your turn started." }
