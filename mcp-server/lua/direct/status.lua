-- Catalog, status: one line on anything the player can name. Put after items.lua and resources.lua.

-- "about N turns" until the next policy, from culture stored and culture per turn.
function Catalog.policyTurnsText(me)
  local cpt = me:GetTotalJONSCulturePerTurn()
  if cpt <= 0 then return "no culture income yet" end
  return string.format("about %d turns away", math.max(0, math.ceil((me:GetNextPolicyCost() - me:GetJONSCulture()) / cpt)))
end

-- Short status of a policy or policy branch.
function Catalog.policyStatus(me, kind, row)
  local okNext, nextPolicy, nextBranch = pcall(function() return me:GetNextPolicy() end)
  if kind == "PolicyBranch" then
    if me:IsPolicyBranchFinished(row.ID) then return Catalog.rowName(row) .. ": branch finished." end
    if me:IsPolicyBranchUnlocked(row.ID) then return Catalog.rowName(row) .. ": branch open." end
    if okNext and nextBranch == row.ID then
      return Catalog.rowName(row) .. ": chosen as your next policy, " .. Catalog.policyTurnsText(me) .. "."
    end
    if me:CanUnlockPolicyBranch(row.ID) then return Catalog.rowName(row) .. ": can be opened with your next policy." end
    local era = row.EraPrereq and GameInfo.Eras[row.EraPrereq]
    if era and me:GetCurrentEra() < era.ID then
      return Catalog.rowName(row) .. ": cannot be opened before the " .. Catalog.rowName(era) .. "."
    end
    return Catalog.rowName(row) .. ": not open; a future policy can open it unless a rival branch you chose blocks it."
  end
  if me:HasPolicy(row.ID) then return Catalog.rowName(row) .. ": adopted." end
  if okNext and nextPolicy == row.ID then
    return Catalog.rowName(row) .. ": chosen as your next policy, " .. Catalog.policyTurnsText(me) .. "."
  end
  if me:CanAdoptPolicy(row.ID) then return Catalog.rowName(row) .. ": can be adopted with your next policy." end
  local branch = row.PolicyBranchType and GameInfo.PolicyBranchTypes[row.PolicyBranchType]
  return Catalog.rowName(row) .. ": not available yet" .. (branch and (" (" .. Catalog.rowName(branch) .. " branch; open it and take earlier policies first)") or "") .. "."
end

-- One line on a city.
function Catalog.cityLine(me, city)
  local owner = city:GetOwner()
  local d, from = Direct.nearestOwnCity(me:GetID(), city:GetX(), city:GetY())
  local who = owner == me:GetID() and "your city" or Direct.knownName(me:GetID(), owner)
  local rel = ""
  if owner ~= me:GetID() then rel = Direct.atWar(me:GetID(), owner) and ", at war with you" or ", at peace with you" end
  local s = string.format("%s (%s%s): population %d, defense %d, health %d%%", city:GetName(), who, rel,
    city:GetPopulation(), Direct.cityStrength(city), Direct.cityHealth(city))
  if owner ~= me:GetID() and d then s = s .. string.format(", %d tiles from your %s", d, from:GetName()) end
  return s .. "."
end

-- One line on a civilization.
function Catalog.civLine(me, pid)
  local p = Players[pid]
  local war = Direct.atWar(me:GetID(), pid) and "at war with you" or "at peace with you"
  return string.format("%s: %s, %d cities, score %d.", Direct.civName(pid), war, p:GetNumCities(), p:GetScore())
end

-- One-line status for the turn brief's watch list. Returns nil when the name is unknown.
function Catalog.watchLine(me, spec)
  local kind, row = Catalog.find(spec)
  if not kind then
    local city = Direct.findCity(me:GetID(), spec)
    if city then return Catalog.cityLine(me, city) end
    local pid = Direct.findPlayer(me:GetID(), spec)
    if pid and pid ~= me:GetID() then return Catalog.civLine(me, pid) end
    return nil
  end
  if kind == "Technology" then return Catalog.techStatus(me, row.ID) end
  if kind == "Policy" or kind == "PolicyBranch" then return Catalog.policyStatus(me, kind, row) end
  if kind == "Unit" or kind == "Building" or kind == "Project" then
    local parts = Catalog.buildStatus(me, kind, row, 1)
    if row.PrereqTech and not Catalog.hasTech(me, row.PrereqTech) then
      parts = { "needs " .. Catalog.techName(row.PrereqTech) .. ", which is " .. Catalog.techState(me, GameInfoTypes[row.PrereqTech]) .. "." }
    end
    return Catalog.rowName(row) .. ": " .. table.concat(parts, " ")
  end
  if kind == "Resource" then
    local name = Catalog.rowName(row) .. " (" .. Catalog.resourceKind(row) .. ")"
    local reveal = row.TechReveal and not Catalog.hasTech(me, row.TechReveal)
    if reveal then
      return string.format("%s: not on your map yet; it appears with %s, which is %s. Then %s.", name,
        Catalog.techName(row.TechReveal), Catalog.techState(me, GameInfoTypes[row.TechReveal]), Catalog.resourceUse(me, row))
    end
    local counts = ""
    if (row.ResourceUsage or 0) > 0 then
      counts = string.format(" %d free, %d used, %d total.", me:GetNumResourceAvailable(row.ID, true),
        me:GetNumResourceUsed(row.ID), me:GetNumResourceTotal(row.ID, true))
    end
    return string.format("%s:%s To get it: %s. Where: %s.", name, counts, Catalog.resourceUse(me, row, true), Catalog.resourceSourcesText(me, row))
  end
  return nil
end
