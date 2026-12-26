-- get-turn-brief, part 5: the final text.

-- ===== Production lock =====
-- The mod keeps the in-game AI from replacing your production between turns (VoxDeorumProductionLock.lua).
if type(lockReport) == "table" then
  for _, line in ipairs(lockReport) do
    if type(line) == "table" and type(line.Text) == "string" then alert(line.Level == 2 and CHECK or NOTE, line.Text) end
  end
end

-- ===== Output =====
add(string.format("# Turn brief (turn %d, computed by the game for you)", turn))
local labels = { "Urgent", "Check", "Note" }
local any = false
for level = 1, 3 do
  for _, text in ipairs(alerts[level]) do
    if not any then add("## Alerts"); any = true end
    add("- " .. labels[level] .. ": " .. text)
  end
end
if not any then add("## Alerts\n- None. Nothing in your empire needs a fix this turn.") end

add("## Empire")
local ga = S(function() return me:GetGoldenAgeTurns() end) or 0
add(string.format("- Era: %s. Cities: %d. Gold %d (%+d per turn). Science %d per turn. Faith %d (%+d per turn). Happiness margin %d.%s",
  era and Catalog.rowName(era) or "?", cityCount, gold, gpt, science, faith, fpt, excess,
  ga > 0 and (" Golden age: " .. ga .. " turns left.") or ""))
add("- Research: " .. researchLine .. ".")
-- The in-game AI picks pantheon and religion beliefs, so name the pantheon and where faith goes next.
do
  local line
  if S(function() return me:HasCreatedPantheon() end) then
    local b = S(function() return me:GetBeliefInPantheon() end)
    local row = (b and b >= 0) and GameInfo.Beliefs[b] or nil
    local name = row and Direct.text(row.ShortDescription or row.Type) or "a pantheon"
    local effect = row and row.Description and Direct.text(row.Description):gsub("%[ICON_[%w_]+%]%s*", ""):gsub("%s+", " ") or ""
    line = string.format("- Pantheon: %s%s, chosen by the in-game AI (no tool picks beliefs).", name, effect ~= "" and (" (" .. effect .. ")") or "")
  else
    local need = S(function() return Game.GetMinimumFaithNextPantheon() end)
    line = string.format("- No pantheon yet: the in-game AI founds one when faith reaches %s.", need and tostring(need) or "the pantheon cost")
  end
  local religion = S(function() return me:GetReligionCreatedByPlayer() end)
  if religion and religion > 0 and GameInfo.Religions[religion] then
    line = line .. " Religion founded: " .. Direct.text(GameInfo.Religions[religion].Description) .. "."
  end
  local prophet = S(function() return me:GetMinimumFaithNextGreatProphet() end)
  if prophet and prophet > 0 and S(function() return me:HasCreatedPantheon() end) then
    line = line .. string.format(" Faith now builds toward a Great Prophet at %d faith (you have %d).", prophet, faith)
  end
  add(line)
end
add(string.format("- Culture %d of %d for the next policy (%s), %s.", culture, policyCost,
  policyTurns >= 999 and "no culture income" or (policyTurns .. " turns"),
  policyLine and ("next: " .. policyLine) or "next policy not chosen"))
add(string.format("- Units: %d military (supply %d of %d), %d scouts, %d workers, %d settlers, %d great people. Scouts do not escort Settlers or defend cities; Archers and other ranged units defend but never escort Settlers.", military, toSupply, supplied, scouts, workers, settlers, greats))
local known = {}
for pid = 0, GameDefines.MAX_MAJOR_CIVS - 1 do
  local p = Players[pid]
  if p and pid ~= playerID and p:IsAlive() and Direct.hasMet(playerID, pid) then table.insert(known, Direct.civName(pid)) end
end
add("- Known civilizations: " .. (#known > 0 and table.concat(known, ", ") or "none") .. ".")
if #wars > 0 then add("- At war with: " .. table.concat(wars, "; ") .. ".") else add("- At peace with everyone.") end
for _, note in ipairs(peaceNotes) do add("- " .. note) end
if #strategic > 0 then add("- Strategic resources: " .. table.concat(strategic, ", ") .. ".") end

if #diploLines > 0 then
  add("## Attitude of your in-game AI toward other leaders")
  if diplomacyLock then
    add("War, friendships and denouncements are your decisions. Your in-game AI does not declare war for you: use declare-war, or agree on a war in a deal. It keeps your friendships and denounces nobody, unless you set a negative Public value toward that civilization. It still makes peace by itself, and alliances and defensive pacts can still bring you into a war. The attitudes below also shape its deals with other AI civilizations.")
  else
    add("Between your turns your in-game AI conducts diplomacy by this attitude: it ends friendships when it is hostile or planning war, and declares wars by itself when it plans war. Your set-relationship values shift it.")
  end
  for _, l in ipairs(diploLines) do add(l) end
end

add("## Cities")
for _, l in ipairs(cityLines) do add(l) end
table.sort(unhappyDetails, function(a, b) return a.unh > b.unh end)
if #unhappyDetails > 0 then
  add("Why the unhappiest cities are unhappy (the game's own breakdown):")
  for i = 1, math.min(3, #unhappyDetails) do add("- " .. unhappyDetails[i].text) end
end

-- ===== Watch list from the player's plans =====
local watched, seen = {}, {}
for name in string.gmatch(tostring(watch or ""), "[^|]+") do
  local n = Direct.trim(name)
  if n ~= "" and not seen[Direct.lower(n)] and #watched < 15 then
    seen[Direct.lower(n)] = true
    local line = S(function() return Catalog.watchLine(me, n) end)
    if line then table.insert(watched, "- " .. line) end
  end
end
if #watched > 0 then
  add("## What your plans mention, as of now")
  for _, l in ipairs(watched) do add(l) end
end

return { Text = table.concat(out, "\n") }
