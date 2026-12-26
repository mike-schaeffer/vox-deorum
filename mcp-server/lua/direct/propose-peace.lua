-- propose-peace: offer a white peace (peace, nothing else) to a major AI civilization you are at war with.
-- Arguments: playerID, target
-- The other side's in-game AI answers as it answers a human player in Vox Populi (CvDealAI::DoTradeScreenOpened,
-- IsOfferPeace): it talks only when it wants peace with you (IsWantsPeaceWithPlayer: no peace block, at least
-- 5 turns of war, its peace score high enough), and a white peace is enough only while the treaty it demands
-- is a white peace. That demand comes from its war score against you: from PEACE_WILLINGNESS_ACCEPT_THRESHOLD_ARMISTICE
-- (15) up it wants concessions, which this tool does not offer. A refusal is returned as text, so the action log
-- records the offer and the answer. The answer does not change within a turn.
local me = Players[playerID]
local myTeam = Teams[me:GetTeam()]
local eid = Direct.findPlayer(playerID, target)
if eid == nil then return { Error = "No civilization that you have met matches '" .. tostring(target) .. "'." } end
if eid == playerID then return { Error = "You cannot make peace with yourself." } end
local them = Players[eid]
local name = Direct.civName(eid)
if them:IsMinorCiv() then return { Error = "propose-peace works only with major civilizations, not with city-states such as " .. name .. "." } end
if not myTeam:IsAtWar(them:GetTeam()) then return { Error = "You are not at war with " .. name .. "." } end
if them:IsHuman() then
  return { Error = name .. " is a human player. Peace with a human comes only from a deal in your conversation with them." }
end

local turn = Game.GetGameTurn()
local turnsAtWar = myTeam:GetNumTurnsAtWar(them:GetTeam()) or 0
local locked = math.max(myTeam:GetNumTurnsLockedIntoWar(them:GetTeam()) or 0, Teams[them:GetTeam()]:GetNumTurnsLockedIntoWar(me:GetTeam()) or 0)
if locked > 0 then
  return { Error = string.format("No peace with %s is possible for %d more turns (a war agreement locks this war).", name, locked) }
end

local theirScore = them:GetWarScore(playerID) or 0
local demandAt = tonumber(GameDefines.PEACE_WILLINGNESS_ACCEPT_THRESHOLD_ARMISTICE) or 15
-- The answer for a refused offer.
local function refused(reason, short)
  return {
    Text = string.format("You offered %s a white peace. They refused: %s The war goes on (turn %d of the war, war score %+d for you).", name, reason, turnsAtWar, -theirScore),
    Summary = string.format("Offered %s a white peace on turn %d: refused, %s", name, turn, short),
  }
end

if turnsAtWar < 5 then
  return refused("an AI civilization makes no peace in the first 5 turns of a war.", "war too young")
end
if not them:IsWantsPeaceWithPlayer(playerID) then
  return refused("their leaders do not want to end this war now. An AI weighs the war score, the war weariness and the danger to its cities, and decides again each turn.", "they do not want peace now")
end
if theirScore >= demandAt then
  return refused(string.format("they lead this war (war score %+d for them) and want more than a white peace.", theirScore), "they want more than a white peace")
end

-- The trade the in-game AI makes for a white peace: a peace treaty from each side, checked as the game checks it.
-- A raised step still clears the scratch deal, because clearing it is what frees it for the next user.
local deal, busy = Game.GetScratchDeal()
if deal == nil then return { Error = "The peace treaty cannot be prepared now (" .. tostring(busy) .. "). Try again." } end
local PEACE = TradeableItems.TRADE_ITEM_PEACE_TREATY
local duration = Game.GetPeaceDuration()
-- Sign the peace through a deal.
local function signPeace()
  deal:SetFromPlayer(playerID)
  deal:SetToPlayer(eid)
  if not deal:IsPossibleToTradeItem(playerID, eid, PEACE, duration, -1, -1, false)
    or not deal:IsPossibleToTradeItem(eid, playerID, PEACE, duration, -1, -1, false) then
    return "The game does not allow a peace treaty with " .. name .. " now."
  end
  deal:AddPeaceTreaty(playerID, duration)
  deal:AddPeaceTreaty(eid, duration)
  if not deal:Enact() or myTeam:IsAtWar(them:GetTeam()) then
    return "The game did not sign the peace treaty with " .. name .. "; the war goes on."
  end
end
local ok, problem = pcall(signPeace)
deal:ClearItems()
if not ok then error(problem, 0) end
if problem then return { Error = problem } end

-- City-states allied with them stay at war with you: the white peace covers only the two of you.
local still = {}
for pid = GameDefines.MAX_MAJOR_CIVS, GameDefines.MAX_CIV_PLAYERS - 1 do
  local p = Players[pid]
  if p and p:IsAlive() and p:IsMinorCiv() and Direct.atWar(playerID, pid) and Direct.hasMet(playerID, pid) then
    local okAlly, ally = pcall(function() return p:GetAlly() end)
    if not okAlly then ally = -1 end
    if ally == eid then table.insert(still, Direct.civName(pid)) end
  end
end
local text = string.format("%s accepted a white peace. The war is over after %d turns; the treaty forbids a new war between you for %d turns.", name, turnsAtWar, duration)
if #still > 0 then text = text .. " Their allied city-states are still at war with you: " .. table.concat(still, ", ") .. "." end
return { Text = text, Summary = string.format("Made a white peace with %s after %d turns of war", name, turnsAtWar) }
