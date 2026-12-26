-- The technology several steps away that the player works toward. Put after save-data.lua.

-- The technology set with set-research-goal, or nil.
local GOAL_KEY = "VoxDeorumResearchGoal"
-- The technology ID of the goal, or nil.
function Direct.researchGoal(pid)
  local stored = tonumber(Direct.saveGet(GOAL_KEY .. pid))
  if stored == nil or stored < 0 then return nil end
  return stored
end
-- Set the goal, or clear it with nil.
function Direct.setResearchGoal(pid, techID)
  Direct.saveSet(GOAL_KEY .. pid, techID or -1)
end
