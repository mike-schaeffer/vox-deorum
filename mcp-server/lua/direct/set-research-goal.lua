-- set-research-goal: keep a technology that is not open yet as the player's research goal.
-- Arguments: playerID, techID (-1 clears the goal)
local me = Players[playerID]
if techID == -1 then
  Direct.setResearchGoal(playerID, nil)
  return { Text = "The research goal is cleared.", Summary = "Research goal cleared" }
end

local goalName = Catalog.rowName(GameInfo.Technologies[techID])
if Teams[me:GetTeam()]:IsHasTech(techID) then return { Error = goalName .. " is already researched." } end
if me:GetCurrentResearch() == techID then return { Error = goalName .. " is already being researched." } end
local step = Catalog.techStep(me, techID)
if not step then return { Error = goalName .. " cannot be reached: none of its prerequisites is open to research." } end

Direct.setResearchGoal(playerID, techID)
local running = step == me:GetCurrentResearch()
if not running then me:SetNextResearch(step) end
local path = Catalog.techPath(me, techID)
return {
  Text = string.format("%s is your research goal: %d %s away, %s at your current science. %s: %s. The later steps are queued one by one at the start of your turns.",
    goalName, #path, #path == 1 and "technology" or "technologies", Catalog.turnsText(me, Catalog.pathTurns(me, path)),
    running and "The first step is already being researched" or "First step queued",
    Catalog.rowName(GameInfo.Technologies[step])),
  Summary = "Research goal: " .. goalName,
}
