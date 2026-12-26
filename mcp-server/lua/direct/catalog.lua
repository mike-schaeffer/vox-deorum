-- Names and lookup of the game's items, for scripts that explain or list them.
-- Put after helpers.lua. The files technologies.lua, items.lua, resources.lua and status.lua add to it.
-- Fairness: the player's own data, its own options, met civilizations and revealed cities only.
-- Game rules (requirements, costs) are public knowledge, like the Civilopedia.

local Catalog = {}

-- The result of a call, or nil when the game raises an error.
function Catalog.safe(f, ...)
  local ok, v = pcall(f, ...)
  if ok then return v end
  return nil
end

-- The display name of a game entry.
function Catalog.rowName(row)
  if not row then return "?" end
  local n = Direct.text(row.Description or row.ShortDescription or row.Type)
  if n == "" then n = tostring(row.Type) end
  return n
end

-- The lists that a name is looked up in, in the order that breaks name ties.
Catalog.SOURCES = {
  { "Unit", function() return GameInfo.Units end },
  { "Building", function() return GameInfo.Buildings end },
  { "Project", function() return GameInfo.Projects end },
  { "Technology", function() return GameInfo.Technologies end },
  { "PolicyBranch", function() return GameInfo.PolicyBranchTypes end },
  { "Policy", function() return GameInfo.Policies end },
  { "Resource", function() return GameInfo.Resources end },
  { "Improvement", function() return GameInfo.Improvements end },
  { "Promotion", function() return GameInfo.UnitPromotions end },
  { "Belief", function() return GameInfo.Beliefs end },
}

-- Find a game entry by display name or Type. Exact names win over partial ones.
-- Returns kind, row, or nil plus a list of close names.
function Catalog.find(spec)
  local s = Direct.lower(Direct.trim(spec))
  if s == "" then return nil end
  local partial, near = nil, {}
  for _, cat in ipairs(Catalog.SOURCES) do
    local ok, tbl = pcall(cat[2])
    if ok and tbl then
      for row in tbl() do
        local name = Direct.lower(Catalog.rowName(row))
        if name == s or Direct.lower(row.Type) == s then return cat[1], row end
        if string.find(name, s, 1, true) then
          if not partial then partial = { cat[1], row } end
          if #near < 8 then table.insert(near, Catalog.rowName(row) .. " (" .. cat[1] .. ")") end
        end
      end
    end
  end
  if partial and #near == 1 then return partial[1], partial[2] end
  return nil, near
end
