-- get-turn-brief, part 3: wars, the attitude of the player's in-game AI, and friendships.

-- Declarations of Friendship the player had at its last turn brief, so the next brief can say when and
-- how one ended. Stored as "targetID:signedTurn" pairs separated by commas.
local FRIENDS_KEY = "VoxDeorumFriendships"
-- The player's friendships at the last brief, as target ID to signing turn.
local function friendsGet(pid)
  local out = {}
  for target, signed in string.gmatch(tostring(Direct.saveGet(FRIENDS_KEY .. pid) or ""), "(%d+):(%-?%d+)") do
    out[tonumber(target)] = tonumber(signed)
  end
  return out
end
-- Keep the friendships for the next brief.
local function friendsSet(pid, friends)
  local parts = {}
  for target, signed in pairs(friends) do table.insert(parts, target .. ":" .. signed) end
  Direct.saveSet(FRIENDS_KEY .. pid, table.concat(parts, ","))
end

-- The in-game diplomacy AI's attitude (approach) toward another major civilization, in plain words.
-- Returns the approach Type (e.g. MAJOR_CIV_APPROACH_HOSTILE) and its description.
local APPROACH_TEXT = {
  MAJOR_CIV_APPROACH_WAR = "planning war",
  MAJOR_CIV_APPROACH_HOSTILE = "hostile",
  MAJOR_CIV_APPROACH_DECEPTIVE = "deceptive (a friendly face over war plans)",
  MAJOR_CIV_APPROACH_GUARDED = "guarded",
  MAJOR_CIV_APPROACH_AFRAID = "afraid",
  MAJOR_CIV_APPROACH_FRIENDLY = "friendly",
  MAJOR_CIV_APPROACH_NEUTRAL = "neutral",
}
-- The approach of a civilization toward a target.
local function approach(pid, target)
  local ok, id = pcall(function() return Players[pid]:GetMajorCivApproach(target) end)
  if not ok or id == nil then return nil, "unknown" end
  local row = GameInfo.MajorCivApproachTypes[id]
  local t = row and row.Type or nil
  return t, (t and APPROACH_TEXT[t]) or "unknown"
end

-- ===== Wars =====
local wars, peaceNotes = {}, {}
for pid = 0, GameDefines.MAX_CIV_PLAYERS - 1 do
  local p = Players[pid]
  if p and pid ~= playerID and p:IsAlive() and not p:IsBarbarian() and Direct.atWar(playerID, pid) and Direct.hasMet(playerID, pid) then
    local turnsAtWar = S(function() return team:GetNumTurnsAtWar(p:GetTeam()) end) or 0
    local ww = S(function() return me:GetWarWearinessPercent(pid) end) or 0
    local locked = S(function() return team:GetNumTurnsLockedIntoWar(p:GetTeam()) end) or 0
    local score = (not p:IsMinorCiv()) and S(function() return me:GetWarScore(pid) end) or nil
    table.insert(wars, string.format("%s (%d turns, war weariness %d%%%s%s)", Direct.civName(pid), turnsAtWar, ww,
      score and string.format(", war score %+d: %s", score, score > 0 and "you lead" or (score < 0 and "they lead" or "even")) or "",
      locked > 0 and (", no peace possible for " .. locked .. " more turns") or ""))
    if not p:IsMinorCiv() then
      if p:IsHuman() then
        table.insert(peaceNotes, string.format("Peace with %s, a human player, comes only from a deal in your conversation with them.", Direct.civName(pid)))
      else
        local willing = S(function() return me:IsWantsPeaceWithPlayer(pid) end)
        table.insert(peaceNotes, string.format("Peace with %s: propose-peace offers them a white peace; their in-game AI accepts only when it wants peace and demands nothing more%s. Without an offer, the two in-game AIs sign peace by themselves only when both want it, and your own AI %s now. A peace offer exists only when propose-peace recorded it; set-relationship sends them nothing.",
          Direct.civName(pid), turnsAtWar < 5 and " (never in the first 5 turns of a war)" or "", willing and "wants it" or "does not want it"))
      end
    end
    if not p:IsMinorCiv() and ww >= 25 then
      alert(CHECK, string.format("War weariness against %s is %d%%. It keeps rising while the war goes on; peace resets it.", Direct.civName(pid), ww))
    end
  end
end

-- ===== Attitude of your in-game AI, and friendships =====
-- The player's in-game diplomacy AI acts between its turns: without the lock it ends friendships when its
-- attitude toward the friend is hostile or war, and declares wars by itself. The attitude is the player's
-- own side's state, so showing it is fair. Friendships are remembered in the save data, so an ended one is
-- reported once.
local diploLines = {}
do
  local duration = S(function() return Game.GetRelationshipDuration() end) or 50
  local before = friendsGet(playerID)
  local now = {}
  for pid = 0, GameDefines.MAX_MAJOR_CIVS - 1 do
    local p = Players[pid]
    if p and pid ~= playerID and p:IsAlive() and not p:IsMinorCiv() and Direct.hasMet(playerID, pid) then
      local name = Direct.civName(pid)
      local aType, aText = approach(playerID, pid)
      local atWar = Direct.atWar(playerID, pid)
      local dof = S(function() return me:IsDoF(pid) end)
      local pub = -(S(function() return me:GetScenarioModifier1(pid) end) or 0)
      local priv = -(S(function() return me:GetScenarioModifier2(pid) end) or 0)
      local parts = { "your in-game AI is " .. aText }
      if atWar then table.insert(parts, "at war") end
      if dof then
        local since = S(function() return me:GetDoFCounter(pid) end) or 0
        now[pid] = turn - since -- a renewed friendship counts from its renewal
        table.insert(parts, string.format("Declaration of Friendship, %d turns left", math.max(0, duration - since)))
      end
      if S(function() return me:IsDenouncedPlayer(pid) end) then table.insert(parts, "you denounced them") end
      if S(function() return p:IsDenouncedPlayer(playerID) end) then table.insert(parts, "they denounced you") end
      table.insert(parts, string.format("your set-relationship: public %+d, private %+d", pub, priv))
      table.insert(diploLines, "- " .. name .. ": " .. table.concat(parts, "; ") .. ".")
      local hostile = aType == "MAJOR_CIV_APPROACH_WAR" or aType == "MAJOR_CIV_APPROACH_HOSTILE"
      if diplomacyLock then
        if dof and pub < 0 then
          alert(CHECK, string.format("Your Public value toward your friend %s is negative (%+d). This permits your in-game AI to end the friendship or denounce them. To keep the friendship, set Public to 0 or more.", name, pub))
        end
      elseif dof and hostile then
        alert(CHECK, string.format("Your in-game AI is %s toward %s although you have a Declaration of Friendship with them. Between your turns it may end the friendship and later declare war by itself. To keep the friendship, call set-relationship toward %s with Public +100: this removes its war attitude toward them. If you want war, declare it yourself with declare-war.", aText, name, name))
      elseif aType == "MAJOR_CIV_APPROACH_WAR" and not atWar then
        alert(CHECK, string.format("Your in-game AI is planning war on %s and will declare it by itself when its army is ready. To stop that, call set-relationship toward %s with Public +100. To start the war now, use declare-war.", name, name))
      end
    end
  end
  for pid, signed in pairs(before) do
    if not now[pid] and Players[pid] then
      local name = Direct.civName(pid)
      local aType, aText = approach(playerID, pid)
      local why
      if not Players[pid]:IsAlive() then
        why = "they were eliminated"
      elseif Direct.atWar(playerID, pid) then
        why = "it ended with the war between you"
      elseif turn - signed >= duration then
        why = string.format("it expired, because a friendship lasts %d turns. Your diplomat can renew it", duration)
      elseif S(function() return Players[pid]:IsDenouncedPlayer(playerID) end) then
        why = "they denounced you"
      elseif S(function() return me:IsDenouncedPlayer(pid) end) then
        why = "your own in-game AI denounced them"
      elseif aType == "MAJOR_CIV_APPROACH_WAR" or aType == "MAJOR_CIV_APPROACH_HOSTILE" then
        why = string.format("your own in-game AI ended it, because its attitude toward them is %s. To have the friendship back, %srenew it through your diplomat", aText, diplomacyLock and "" or "raise set-relationship toward them (Public +100 removes the war attitude) and ")
      else
        why = string.format("they most likely ended it, because your in-game AI's attitude toward them is %s", aText)
      end
      alert(CHECK, string.format("Your Declaration of Friendship with %s (signed on turn %d) has ended: %s.", name, signed, why))
    end
  end
  friendsSet(playerID, now)
end
