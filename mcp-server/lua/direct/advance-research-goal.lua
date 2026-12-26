-- Queue the next step toward the player's research goal when nothing useful is queued, as the research
-- path of a human player does.
-- Arguments: playerID
local me = Players[playerID]
local team = Teams[me:GetTeam()]
local goal = Direct.researchGoal(playerID)
if not goal or team:IsHasTech(goal) then return { Text = "No research goal is waiting." } end
local current, queued = me:GetCurrentResearch(), me:GetNextResearch()
if queued and queued >= 0 and queued ~= current and not team:IsHasTech(queued) then return { Text = "Another technology is queued already." } end
local step = Catalog.techStep(me, goal)
if not step or step == current then return { Text = "No further step is open yet." } end
me:SetNextResearch(step)
return { Text = "Queued " .. Catalog.rowName(GameInfo.Technologies[step]) .. "." }
