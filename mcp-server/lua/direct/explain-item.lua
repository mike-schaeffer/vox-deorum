-- explain-item: what a game item is, what it needs, and whether and where the player can have it now.
-- Arguments: playerID, itemName
local me = Players[playerID]

local kind, row = Catalog.find(itemName)
if not kind then
  local city = Direct.findCity(playerID, itemName)
  if city then return { Text = Catalog.cityLine(me, city) } end
  local pid = Direct.findPlayer(playerID, itemName)
  if pid and pid ~= playerID then return { Text = Catalog.civLine(me, pid) } end
  local near = row or {}
  local hint = #near > 0 and (" Close names: " .. table.concat(near, "; ") .. ".") or ""
  return { Error = "Nothing in the game is named '" .. tostring(itemName) .. "'." .. hint .. " Use the name exactly as the game shows it." }
end

local lines = { string.format("# %s (%s)", Catalog.rowName(row), kind) }
-- Add a line unless it is empty.
local function add(s) if s and s ~= "" then table.insert(lines, s) end end
-- Add which cities can build the item, and why others cannot.
local function addBuildStatus()
  local status = Direct.withProductionPermit(playerID, function() return Catalog.buildStatus(me, kind, row, 4) end)
  for _, l in ipairs(status) do add(l) end
end
-- Add the game's own help and advice texts.
local function pedia(r)
  local help = r.Help and Direct.plain(Direct.text(r.Help)) or ""
  if help == r.Help then help = "" end
  local strat = r.Strategy and Direct.plain(Direct.text(r.Strategy)) or ""
  if strat == r.Strategy then strat = "" end
  if help ~= "" then add("Effect: " .. string.sub(help, 1, 900)) end
  if strat ~= "" then add("Advice from the Civilopedia: " .. string.sub(strat, 1, 500)) end
end

if kind == "Unit" then
  local stats = {}
  if row.Combat and row.Combat > 0 then table.insert(stats, "strength " .. row.Combat) end
  if row.RangedCombat and row.RangedCombat > 0 then table.insert(stats, "ranged " .. row.RangedCombat .. ", range " .. (row.Range or 0)) end
  if row.Moves then table.insert(stats, "moves " .. row.Moves) end
  if row.Cost and row.Cost > 0 then table.insert(stats, "cost " .. row.Cost .. " production") end
  if row.FaithCost and row.FaithCost > 0 then table.insert(stats, row.FaithCost .. " faith") end
  add("Stats: " .. table.concat(stats, ", ") .. ".")
  pedia(row)
  for _, l in ipairs(Catalog.requirementLines(me, kind, row)) do add(l) end
  addBuildStatus()
elseif kind == "Building" or kind == "Project" then
  local stats = {}
  if row.Cost and row.Cost > 0 then table.insert(stats, "cost " .. row.Cost .. " production") end
  if row.GoldMaintenance and row.GoldMaintenance > 0 then table.insert(stats, "upkeep " .. row.GoldMaintenance .. " gold per turn") end
  if #stats > 0 then add("Stats: " .. table.concat(stats, ", ") .. ".") end
  pedia(row)
  for _, l in ipairs(Catalog.requirementLines(me, kind, row)) do add(l) end
  addBuildStatus()
elseif kind == "Technology" then
  add(Catalog.techStatus(me, row.ID))
  local unlocks = {}
  -- Projects name the column TechPrereq; a filter on a column a table lacks crashes the game.
  for _, set in ipairs({ { GameInfo.Units, "PrereqTech" }, { GameInfo.Buildings, "PrereqTech" }, { GameInfo.Projects, "TechPrereq" } }) do
    for r in set[1]{ [set[2]] = row.Type } do
      if #unlocks < 20 then table.insert(unlocks, Catalog.rowName(r)) end
    end
  end
  if #unlocks > 0 then add("Unlocks: " .. table.concat(unlocks, ", ") .. ".") end
  local reveals = {}
  for r in GameInfo.Resources{ TechReveal = row.Type } do table.insert(reveals, Catalog.rowName(r)) end
  if #reveals > 0 then add("Reveals: " .. table.concat(reveals, ", ") .. ".") end
  local leads = {}
  for r in GameInfo.Technology_PrereqTechs{ PrereqTech = row.Type } do
    local t = GameInfo.Technologies[r.TechType]
    if t then table.insert(leads, Catalog.rowName(t)) end
  end
  if #leads > 0 then add("Leads to: " .. table.concat(leads, ", ") .. ".") end
  pedia(row)
elseif kind == "Policy" or kind == "PolicyBranch" then
  add(Catalog.policyStatus(me, kind, row))
  pedia(row)
elseif kind == "Resource" then
  add(Catalog.watchLine(me, Catalog.rowName(row)))
  pedia(row)
else
  pedia(row)
end

return { Text = table.concat(lines, "\n") }
