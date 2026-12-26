-- declare-war: declare war on a met civilization or city-state, after the game's own check.
-- Arguments: playerID, target
local me = Players[playerID]
local myTeam = Teams[me:GetTeam()]
local eid = Direct.findPlayer(playerID, target)
if eid == nil then return { Error = "No civilization or city-state that you have met matches '" .. tostring(target) .. "'." } end
if eid == playerID then return { Error = "You cannot declare war on yourself." } end
local theirTeam = Players[eid]:GetTeam()
if theirTeam == me:GetTeam() then return { Error = Direct.civName(eid) .. " is on your team." } end
if myTeam:IsAtWar(theirTeam) then return { Error = "You are already at war with " .. Direct.civName(eid) .. "." } end
if not Direct.withWarPermit(playerID, function() return myTeam:CanDeclareWar(theirTeam, playerID) end) then
  return { Error = "The game does not allow you to declare war on " .. Direct.civName(eid) .. " now (for example, a peace treaty is still running)." }
end

local before = {}
for i = 0, GameDefines.MAX_CIV_PLAYERS - 1 do
  local p = Players[i]
  if p and p:IsAlive() and i ~= playerID then before[i] = Direct.atWar(playerID, i) end
end

Direct.withWarPermit(playerID, function() myTeam:DeclareWar(theirTeam, false, playerID) end)
if not myTeam:IsAtWar(theirTeam) then
  return { Error = "The game did not start the war with " .. Direct.civName(eid) .. "." }
end

local joined = {}
for i, was in pairs(before) do
  if not was and i ~= eid and Direct.atWar(playerID, i) and Direct.hasMet(playerID, i) then table.insert(joined, Direct.civName(i)) end
end
local text = "You are now at war with " .. Direct.civName(eid) .. "."
if #joined > 0 then text = text .. " Also at war now (their allies or defensive pacts): " .. table.concat(joined, ", ") .. "." end
text = text .. " The in-game AI now runs the war. Use focus-army to point it at a target, and set-relationship to keep it from making an early peace."
return { Text = text, Summary = "Declared war on " .. Direct.civName(eid) }
