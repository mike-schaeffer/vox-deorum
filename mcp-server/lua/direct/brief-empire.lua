-- get-turn-brief, part 1: alert collection, empire numbers, research, policies, happiness, gold, supply.
-- The brief is one script in five parts, joined in this order by GetTurnBriefTool. Later parts read the
-- locals of earlier ones.
-- Arguments: playerID, watch (names from the player's plans, separated by "|"; may be empty),
-- lockReport (what the mod's production lock did before this turn: { { Level = 2 or 3, Text = "..." }, ... }),
-- diplomacyLock (true while the mod keeps the in-game AI from starting wars, ending friendships and denouncing).
-- Fairness: the player's own empire, visible units, met civilizations and revealed cities only.

local me = Players[playerID]
local team = Teams[me:GetTeam()]
local S = Catalog.safe
local alerts = { {}, {}, {} } -- urgent, check, note
-- Add an alert of a level.
local function alert(level, text) table.insert(alerts[level], text) end
local URGENT, CHECK, NOTE = 1, 2, 3
local out = {}
-- Add a line to the brief.
local function add(s) table.insert(out, s) end

local GOLD = Direct.enum(YieldTypes, "YIELD_GOLD", 2)
local PROD = Direct.enum(YieldTypes, "YIELD_PRODUCTION", 1)
local turn = Game.GetGameTurn()

-- ===== Empire numbers =====
local gold, gpt = me:GetGold(), me:CalculateGoldRate()
local science, cpt = me:GetScience(), me:GetTotalJONSCulturePerTurn()
local culture, policyCost = me:GetJONSCulture(), me:GetNextPolicyCost()
local faith, fpt = me:GetFaith(), me:GetTotalFaithPerTurn()
local excess = me:GetExcessHappiness()
local era = GameInfo.Eras[me:GetCurrentEra()]
local policyTurns = cpt > 0 and math.max(0, math.ceil((policyCost - culture) / cpt)) or 999

-- ===== Research =====
local current = me:GetCurrentResearch()
local nextTech = me:GetNextResearch()
local goal = Direct.researchGoal(playerID)
local researchLine
if current and current >= 0 then
  researchLine = string.format("%s, %d turns", Catalog.rowName(GameInfo.Technologies[current]), me:GetResearchTurnsLeft(current, true))
else
  researchLine = "nothing yet"
  alert(CHECK, "No technology is being researched yet. The in-game AI picks one this turn unless you choose with set-research.")
end
if goal and team:IsHasTech(goal) then
  alert(NOTE, "Research goal " .. Catalog.rowName(GameInfo.Technologies[goal]) .. " is reached. Set a new goal with set-research-goal, or clear it with None.")
  goal = nil
end
if goal then
  local path = Catalog.techPath(me, goal)
  researchLine = researchLine .. string.format("; goal %s: %d technologies, %s",
    Catalog.rowName(GameInfo.Technologies[goal]), #path, Catalog.turnsText(me, Catalog.pathTurns(me, path)))
end
if nextTech and nextTech >= 0 and not team:IsHasTech(nextTech) then
  researchLine = researchLine .. "; next " .. Catalog.rowName(GameInfo.Technologies[nextTech])
elseif current and current >= 0 then
  researchLine = researchLine .. "; next not chosen"
  if me:GetResearchTurnsLeft(current, true) <= 2 then
    alert(CHECK, "Nothing is queued after " .. Catalog.rowName(GameInfo.Technologies[current]) ..
      ". The in-game AI will choose. Use set-research, or set-research-goal to have the steps to a later technology queued for you.")
  end
end
local freeTechs = S(function() return me:GetNumFreeTechs() end) or 0
if freeTechs > 0 then alert(URGENT, freeTechs .. " free technology waiting to be chosen.") end

-- ===== Policies =====
local nextPolicy, nextBranch = me:GetNextPolicy()
local policyLine
if nextPolicy and nextPolicy >= 0 then policyLine = Catalog.rowName(GameInfo.Policies[nextPolicy])
elseif nextBranch and nextBranch >= 0 then policyLine = Catalog.rowName(GameInfo.PolicyBranchTypes[nextBranch]) .. " branch"
else policyLine = nil end
local freePolicies = S(function() return me:GetNumFreePolicies() end) or 0
if freePolicies > 0 then alert(URGENT, freePolicies .. " free policy waiting. Choose it with set-policy.") end
if not policyLine and policyTurns <= 3 then
  alert(CHECK, "Next policy comes in " .. policyTurns .. " turns and none is chosen. The in-game AI will pick unless you call set-policy.")
end

-- ===== Happiness =====
if S(function() return me:IsEmpireSuperUnhappy() end) then
  alert(URGENT, "Empire is super unhappy (" .. excess .. "): rebels can appear and cities can revolt. Fix it before anything else.")
elseif S(function() return me:IsEmpireVeryUnhappy() end) then
  alert(URGENT, "Empire is very unhappy (" .. excess .. "): growth stops and your army fights worse. Fix the worst city needs, add luxuries, or stop expanding.")
elseif S(function() return me:IsEmpireUnhappy() end) then
  alert(URGENT, "Empire is unhappy (" .. excess .. "): growth and production suffer. See which needs drive it in the city list.")
elseif excess <= 3 then
  alert(CHECK, "Happiness margin is only " .. excess .. ". A new or conquered city may tip the empire into unhappiness.")
end

-- ===== Gold =====
if gpt < 0 then
  local left = gpt < 0 and math.floor(gold / -gpt) or 0
  alert(URGENT, string.format("Gold per turn is %d. Your treasury of %d lasts about %d turns; after that the game disbands units. Cut costs or raise income.", gpt, gold, left))
end

-- ===== Supply =====
local supplied = S(function() return me:GetNumUnitsSupplied() end) or 0
local toSupply = S(function() return me:GetNumUnitsToSupply() end) or 0
local over = S(function() return me:GetNumUnitsOutOfSupply() end) or 0
if over > 0 then
  alert(URGENT, string.format("%d military units over the supply limit (%d of %d): every city loses %d%% production and %d%% food until you are back under it. At 14 over, no more military units can be trained. Disband, gift or upgrade instead of adding units.", over, toSupply, supplied, math.min(70, over * 5), math.min(70, over * 5)))
elseif supplied > 0 and toSupply >= supplied - 1 then
  alert(NOTE, string.format("Army at the supply limit (%d of %d). More units cost production in every city.", toSupply, supplied))
end
