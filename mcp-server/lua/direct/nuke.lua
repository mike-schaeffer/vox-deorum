-- Shared nuclear-strike code for get-nukes, nuke-strike and the launch step.
-- The game runs unit missions only while the owner's turn is active (CvUnitMission::ContinueMission),
-- and a strategist decides between turns. The server therefore launches a strike ordered between turns
-- once the player's next turn is active: Vox Deorum pauses the game there, before the in-game AI moves
-- any unit (CvGame::update, ShouldPauseGameCore).

local Nuke = {}
Nuke.RADIUS = (GameDefines and GameDefines.NUKE_BLAST_RADIUS) or 2
if Nuke.RADIUS < 1 then Nuke.RADIUS = 1 end

-- The ID of the nuclear strike mission.
function Nuke.missionID()
  local row = GameInfo.Missions and GameInfo.Missions["MISSION_NUKE"]
  if row then return row.ID end
  return MissionTypes and MissionTypes.MISSION_NUKE
end

-- The game's own check of range and war rules. A target at peace is legal when the game allows the war.
function Nuke.canStrike(unit, x, y)
  return Direct.withWarPermit(unit:GetOwner(), function() return unit:CanNukeAt(x, y) end)
end

-- The player's units that can launch a nuclear strike.
function Nuke.units(pid)
  local list = {}
  for u in Players[pid]:Units() do
    if u:CanNuke() then table.insert(list, u) end
  end
  return list
end

-- What the player can see inside the blast area: other civilizations hit, and own losses.
function Nuke.blast(pid, x, y)
  local team = Players[pid]:GetTeam()
  local victims, ownCities, ownUnits, cities = {}, 0, 0, {}
  for dx = -Nuke.RADIUS, Nuke.RADIUS do
    for dy = -Nuke.RADIUS, Nuke.RADIUS do
      local p = Direct.plot(x + dx, y + dy)
      if p and Direct.dist(x, y, p:GetX(), p:GetY()) <= Nuke.RADIUS and p:IsRevealed(team, false) then
        local owner = p:GetRevealedOwner(team, false)
        if owner ~= nil and owner >= 0 then
          if owner == pid then
            if p:IsCity() then ownCities = ownCities + 1 end
          else
            victims[owner] = true
          end
        end
        if p:IsCity() then table.insert(cities, p:GetPlotCity()) end
        if p:IsVisible(team, false) then
          for i = 0, p:GetNumUnits() - 1 do
            local u = p:GetUnit(i)
            if u and not Direct.hiddenFrom(u, team) then
              if u:GetOwner() == pid then
                ownUnits = ownUnits + 1
              elseif u:IsCombatUnit() then
                victims[u:GetOwner()] = true
              end
            end
          end
        end
      end
    end
  end
  local atWar, newWar = {}, {}
  for owner, _ in pairs(victims) do
    if Players[owner] and Players[owner]:IsAlive() and not Players[owner]:IsBarbarian() then
      if Direct.atWar(pid, owner) then table.insert(atWar, Direct.knownName(pid, owner)) else table.insert(newWar, Direct.knownName(pid, owner)) end
    end
  end
  return { atWar = atWar, newWar = newWar, ownCities = ownCities, ownUnits = ownUnits, cities = cities }
end

-- Why the blast needs the player's consent, or nil when there is no objection or it was given.
function Nuke.objection(blast, allowNewWar, allowOwnLosses)
  if #blast.newWar > 0 and not allowNewWar then
    return "This strike would hit " .. table.concat(blast.newWar, ", ") .. ", and you are not at war with them. The game would declare war on them for you. To do it anyway, call again with AllowNewWar = true."
  end
  if (blast.ownCities > 0 or blast.ownUnits > 0) and not allowOwnLosses then
    return string.format("The blast (radius %d) would also hit %d of your cities and %d of your units. Pick another target, or call again with AllowOwnLosses = true.", Nuke.RADIUS, blast.ownCities, blast.ownUnits)
  end
  return nil
end

-- Order the strike. Returns whether the unit is spent, which means that it launched.
function Nuke.launch(unit, x, y)
  local pid, uid = unit:GetOwner(), unit:GetID()
  Direct.withWarPermit(pid, function() unit:PushMission(Nuke.missionID(), x, y, 0, 0, 1) end)
  local still = Players[pid]:GetUnitByID(uid)
  if still == nil or still:IsDead() or still:IsDelayedDeath() then return true end
  return false
end

-- The last 20 strikes, kept in the save data, one line each: player|turn|x|y|result.
local NUKE_LOG_KEY = "VoxDeorumNukeLog"
-- The past strikes of all players from the save.
local function loadNukeLog()
  local text = Direct.saveGet(NUKE_LOG_KEY)
  if type(text) ~= "string" then return {} end
  local list = {}
  for line in string.gmatch(text, "[^\n]+") do
    local p, t, x, y, r = line:match("^(%-?%d+)|(%-?%d+)|(%-?%d+)|(%-?%d+)|(.*)$")
    if p then table.insert(list, { player = tonumber(p), turn = tonumber(t), x = tonumber(x), y = tonumber(y), result = r }) end
  end
  return list
end

-- Add a strike to the log. The log keeps the last 20.
function Nuke.log(pid, x, y, result)
  local list = loadNukeLog()
  table.insert(list, { player = pid, turn = Game.GetGameTurn(), x = x, y = y, result = result })
  while #list > 20 do table.remove(list, 1) end
  local lines = {}
  for _, e in ipairs(list) do
    table.insert(lines, string.format("%d|%d|%d|%d|%s", e.player, e.turn, e.x, e.y, (tostring(e.result):gsub("[|\n]", " "))))
  end
  Direct.saveSet(NUKE_LOG_KEY, table.concat(lines, "\n"))
end

-- The logged strikes of one player.
function Nuke.logFor(pid)
  local list = {}
  for _, e in ipairs(loadNukeLog()) do
    if e.player == pid then table.insert(list, e) end
  end
  return list
end
