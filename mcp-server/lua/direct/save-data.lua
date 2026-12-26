-- Values kept in the save data. Put after helpers.lua, in a script with the client target.

-- State that must survive a loaded save is kept in the save data, because the game's Lua state starts
-- over on load. Returns nil when it cannot be opened.
local function openSaveData()
  local ok, data = pcall(function() return Modding.OpenSaveData() end)
  if ok then return data end
  return nil
end
-- Read a value that is stored in the save.
function Direct.saveGet(key)
  local data = openSaveData()
  -- The parentheses turn "no value", which the standalone server returns for an unknown key, into nil.
  if data then return (data.GetValue(key)) end
  return nil
end
-- Store a value in the save.
function Direct.saveSet(key, value)
  local data = openSaveData()
  if data then data.SetValue(key, value) end
end
