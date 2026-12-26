-- Permits of the mod's locks. Put after helpers.lua, in a script with the client target.

-- Run a step of the player's strategist while one of the mod's locks lets it through. The locks refuse
-- what the in-game AI starts by itself. Their events exist only in the client target, and without the
-- mod nothing listens.
local function withPermit(event, pid, step)
  -- Open or close the permit in the mod.
  local function permit(on) pcall(function() LuaEvents[event](pid, on) end) end
  permit(true)
  local ok, result = pcall(step)
  permit(false)
  if not ok then error(result, 0) end
  return result
end
-- For a check or an action that may start a war.
function Direct.withWarPermit(pid, step) return withPermit("VoxDeorumDiplomacyLockPermit", pid, step) end
-- For a check or a change of what a city builds or buys.
function Direct.withProductionPermit(pid, step) return withPermit("VoxDeorumProductionLockPermit", pid, step) end
