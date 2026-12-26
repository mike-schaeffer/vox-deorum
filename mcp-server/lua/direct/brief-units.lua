-- get-turn-brief, part 2: the player's units, Settlers and their escorts, foreign units near its cities.

-- ===== Units =====
local workers, settlers, military, scouts, greats = 0, 0, 0, 0, 0
local workerClass = GameInfoTypes.UNITCLASS_WORKER
-- Visible hostile units (barbarians and civilizations at war with you) within r tiles of x,y.
local function hostileNear(x, y, r)
  local n = 0
  for pid = 0, GameDefines.MAX_PLAYERS - 1 do
    local p = Players[pid]
    if p and pid ~= playerID and p:IsAlive() and (p:IsBarbarian() or Direct.atWar(playerID, pid)) then
      for u in p:Units() do
        if u:IsCombatUnit() and Direct.dist(x, y, u:GetX(), u:GetY()) <= r then
          local plot = u:GetPlot()
          if plot and plot:IsVisible(me:GetTeam(), false) and not Direct.hiddenFrom(u, me:GetTeam()) then n = n + 1 end
        end
      end
    end
  end
  return n
end
-- Scouts (recon units) fight, but the in-game AI does not use them to escort a Settler or to defend a city.
local function isScout(u)
  local row = GameInfo.Units[u:GetUnitType()]
  return row ~= nil and row.CombatClass == "UNITCOMBAT_RECON"
end
-- Your military land units within r tiles of x,y, including any in a city there. Scouts do not count.
-- The in-game AI escorts a Settler only with a unit the game allows the defense or attack role
-- (Unit_AITypes UNITAI_DEFENSE or UNITAI_ATTACK) and with at least AI_OPERATIONAL_PERCENT_HEALTH_FOR_OPERATION
-- (70%) health: Vox Populi CvAIOperation.cpp, formation MUFORMATION_SETTLER_ESCORT. Archers have only
-- the ranged role, so they never escort.
-- CvUnit::canUseForAIOperation also skips a unit with an enemy unit within 3 tiles, and a garrison its
-- city needs.
local ESCORT_ROLES = { UNITAI_DEFENSE = true, UNITAI_ATTACK = true }
local escortTypes = {}
for row in GameInfo.Unit_AITypes() do
  if ESCORT_ROLES[row.UnitAIType] then escortTypes[row.UnitType] = true end
end
local escortHealth = tonumber(S(function() return GameDefines.AI_OPERATIONAL_PERCENT_HEALTH_FOR_OPERATION end)) or 70
local ESCORT_RULE = string.format("The in-game AI escorts a Settler only with a melee unit that can defend or attack, such as a Warrior or Spearman, with at least %d%% health and no enemy unit within 3 tiles of it; Archers and other ranged units never escort.", escortHealth)
-- The health of a unit in percent.
local function healthPct(u)
  local maxHP = math.max(1, u:GetMaxHitPoints())
  return math.floor(100 * (maxHP - u:GetDamage()) / maxHP)
end
-- Your military land units within r tiles of x,y, including any in a city there, as a Settler escort
-- sees them: escorts (escort-role units free to go), others (they can stay to defend but never
-- escort), and the escort-role units held back, with the reason. Scouts do not count at all.
local function guardsNear(x, y, r)
  local escorts, others, held = 0, 0, {}
  for u in me:Units() do
    if u:IsCombatUnit() and not isScout(u) and u:GetDomainType() == DomainTypes.DOMAIN_LAND and Direct.dist(x, y, u:GetX(), u:GetY()) <= r then
      local row = GameInfo.Units[u:GetUnitType()]
      local aiRow = S(function() return GameInfo.UnitAIInfos[u:GetUnitAIType()] end)
      if (row and escortTypes[row.Type]) or (aiRow and ESCORT_ROLES[aiRow.Type]) then
        local hp = healthPct(u)
        local enemies = hostileNear(u:GetX(), u:GetY(), 3)
        if hp < escortHealth then
          others = others + 1
          table.insert(held, string.format("%s at %d,%d has %d%% health", Catalog.rowName(row), u:GetX(), u:GetY(), hp))
        elseif enemies > 0 then
          others = others + 1
          table.insert(held, string.format("%s at %d,%d has %d enemy unit(s) within 3 tiles", Catalog.rowName(row), u:GetX(), u:GetY(), enemies))
        else
          escorts = escorts + 1
        end
      else
        others = others + 1
      end
    end
  end
  return escorts, others, held
end
-- What n Settlers still lack near a city: escorts, and one more unit of any kind to stay and defend.
local function escortGap(n, escorts, others)
  local missing = math.max(0, n - escorts)
  local defender = (escorts - math.min(escorts, n)) + others < 1
  return missing, defender
end
-- One clause on what the escorts lack, or nil when nothing is missing.
local function escortShortText(n, escorts, others, held)
  local missing, defender = escortGap(n, escorts, others)
  if missing == 0 and not defender then return nil end
  local parts = { string.format("%d of the %d escort(s) needed are within 3 tiles", math.min(escorts, n), n) }
  if #held > 0 then table.insert(parts, "held back: " .. table.concat(held, ", ")) end
  if defender then table.insert(parts, "and one more military unit of any kind must stay to defend the city") end
  return table.concat(parts, "; ")
end
-- The quickest unit that can escort a Settler (see ESCORT_ROLES) a city can train, with its gold price.
local function fastestGuard(city)
  local best, bestTurns = nil, nil
  for row in GameInfo.Units() do
    if row.Domain == "DOMAIN_LAND" and (row.Combat or 0) > 0 and escortTypes[row.Type] and not row.Found then
      if S(function() return city:CanTrain(row.ID) end) then
        local t = S(function() return city:GetUnitProductionTurnsLeft(row.ID, 0) end) or 999
        if not best or t < bestTurns then best, bestTurns = row, t end
      end
    end
  end
  if not best then return "" end
  local buy = ""
  local cost = S(function() return city:GetUnitPurchaseCost(best.ID) end) or 0
  if cost > 0 and S(function() return city:IsCanPurchase(false, true, best.ID, -1, -1, YieldTypes.YIELD_GOLD) end) then
    buy = string.format(", or buy it for %d gold (you have %d)", cost, me:GetGold())
  end
  return string.format(" (quickest there: %s, %d turns%s)", Catalog.rowName(best), bestTurns, buy)
end
-- The in-game AI keeps a Settler in its city until an escort (see ESCORT_ROLES) is free while the
-- garrison stays, even with no enemy in sight.
local ESCORT_TIP = "focus-army does not reliably bring an escort. The sure way is a unit trained or bought in that city."

local readySettlers = {}
for u in me:Units() do
  if u:GetUnitClassType() == workerClass then workers = workers + 1
  elseif u:IsFound() then
    settlers = settlers + 1
    local age = turn - (S(function() return u:GetGameTurnCreated() end) or turn)
    local plot = u:GetPlot()
    local city = (plot and plot:IsCity()) and plot:GetPlotCity() or nil
    table.insert(readySettlers, { unit = u, age = age, city = city })
  elseif S(function() return u:IsGreatPerson() end) then greats = greats + 1
  elseif u:IsCombatUnit() then
    if isScout(u) then scouts = scouts + 1 else military = military + 1 end
  end
end

-- A Settler that is built but has not founded a city. In a city it is checked every turn from the
-- turn it is built; in the field it gets time to walk.
local waitingIn = {}
for _, st in ipairs(readySettlers) do
  if st.city then waitingIn[st.city:GetID()] = (waitingIn[st.city:GetID()] or 0) + 1 end
end
for _, st in ipairs(readySettlers) do
  local u, city = st.unit, st.city
  if city then
    local n = waitingIn[city:GetID()]
    local escorts, others, held = guardsNear(city:GetX(), city:GetY(), 3)
    local short = escortShortText(n, escorts, others, held)
    if short then
      alert(URGENT, string.format("A Settler waits in %s (built %d turn(s) ago) for its escort: %s. %s The in-game AI will not move it before that. Train or buy an escort in %s now%s (set-city-production with Mode first, or buy-in-city). %s",
        city:GetName(), st.age, short, ESCORT_RULE, city:GetName(), fastestGuard(city), ESCORT_TIP))
    elseif st.age >= 2 then
      local near = hostileNear(city:GetX(), city:GetY(), 4)
      alert(st.age >= 5 and URGENT or CHECK, string.format("A Settler is still in %s %d turns after it was built, though its escort is there (%d unit(s) free to escort within 3 tiles)%s. The in-game AI also cancels the trip when it sees enemy units at the site or on the way, or finds no good site: clear the enemies near the city or the site with focus-army, or pick a site away from them.",
        city:GetName(), st.age, escorts, near > 0 and string.format(", and %d hostile unit(s) are within 4 tiles", near) or ""))
    end
  elseif st.age >= 8 then
    local near = hostileNear(u:GetX(), u:GetY(), 4)
    local escorts = guardsNear(u:GetX(), u:GetY(), 3)
    alert(st.age >= 12 and URGENT or CHECK, string.format("A Settler at %d,%d is %d turns old and has not founded a city; %d unit(s) free to escort are within 3 tiles%s. The in-game AI waits when it lost its escort, sees danger or finds no good site. %s Bring such a unit to it, or found the city nearer.",
      u:GetX(), u:GetY(), st.age, escorts, near > 0 and string.format(", %d hostile unit(s) within 4 tiles", near) or "", ESCORT_RULE))
  end
end

-- ===== Visible foreign units near your cities =====
local myCities = {}
for c in me:Cities() do table.insert(myCities, c) end
local threats, watchers = {}, {}
for pid = 0, GameDefines.MAX_PLAYERS - 1 do
  local p = Players[pid]
  if p and pid ~= playerID and p:IsAlive() then
    local hostile = p:IsBarbarian() or Direct.atWar(playerID, pid)
    local major = not p:IsBarbarian() and not p:IsMinorCiv()
    if hostile or major then
      for u in p:Units() do
        if u:IsCombatUnit() then
          local plot = u:GetPlot()
          if plot and plot:IsVisible(me:GetTeam(), false) and not Direct.hiddenFrom(u, me:GetTeam()) then
            local best, bestCity = nil, nil
            for _, c in ipairs(myCities) do
              local d = Direct.dist(c:GetX(), c:GetY(), u:GetX(), u:GetY())
              if not best or d < best then best, bestCity = d, c end
            end
            if best and best <= (hostile and 3 or 4) then
              local bucket = hostile and threats or watchers
              local key = bestCity:GetName() .. "|" .. Direct.civName(pid)
              bucket[key] = bucket[key] or { city = bestCity:GetName(), civ = Direct.civName(pid), n = 0, str = 0, min = 99 }
              local b = bucket[key]
              b.n = b.n + 1
              b.str = b.str + math.max(u:GetBaseCombatStrength(), S(function() return u:GetBaseRangedCombatStrength() end) or 0)
              b.min = math.min(b.min, best)
            end
          end
        end
      end
    end
  end
end
for _, b in pairs(threats) do
  local level = (b.civ == "Barbarians" and b.n <= 1) and CHECK or URGENT
  alert(level, string.format("%d %s unit(s) within %d tiles of %s (total strength %d). Check it with get-map-area.", b.n, b.civ, b.min, b.city, b.str))
end
for _, b in pairs(watchers) do
  if b.n >= 3 then
    alert(CHECK, string.format("%s has %d military units within %d tiles of %s while at peace with you. Could be an attack being prepared.", b.civ, b.n, b.min, b.city))
  end
end
