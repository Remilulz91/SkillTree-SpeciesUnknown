-- SkillTree / effects.lua - what the skills do in a mission (v0.4: Survival branch).
--
-- Only the host's game applies the crew bonuses: it owns every player's health, and the game
-- sends the values to the other players (who need no mod). In a friend's game, his tree applies
-- and yours does nothing.
--
-- Event-driven: the game tells us when a mission character is created (NotifyOnNewObject); the
-- bonus is applied 2 s later (the game sets the character up first) and checked again 5 s later.
-- No loop over the world's objects.
--
-- v0.4.0
--   Max HP +10 / +10 : MaxHealth of every crew member's character (and Health, when full)
-- v0.4.1
--   Damage taken -5% / -5% : cut in BP_ParentCharacter_C:CheckDamage(Damage, DamageType), the
--   one function every hit goes through on the host (traced: zombie punch, specimen slice,
--   frost explosion), after the game's own multipliers. The Damage parameter is lowered before
--   the function runs; if the game ignores it, the missing health is given back on the next
--   frame instead (logged once as "refund mode").
-- v0.5.0
--   Speed +4% / +4% : SpeedMultiplier of every crew member's character (1 in the game, only its
--   QA debug changes it), replicated with OnRep_SpeedMultiplier so each player's own game moves
--   him at the new speed too. The walk speed it gives (CheckWalkSpeed) is logged to verify.
-- v0.5.1
--   A green flash showed on screen ~2 s after landing: OnRep_SpeedMultiplier is no longer called
--   on the host (cfg.speedOnRep, off), only CheckWalkSpeed. Walk speed logged 0.5 s later too.
-- v0.5.2
--   The flash stayed: it is the game's healing effect (Health going up, seen through
--   OnRep_Health). Max HP is now set as soon as the character is created, before the player
--   sees it, without calling OnRep_Health (cfg.healthOnRep, off); checked again at 2 s and 7 s.
--   Host test only: the server's own game state (game mode present) is required.
-- v0.5.3
--   Walk speed stayed at 187 with SpeedMultiplier + CheckWalkSpeed. The flash came from health,
--   so OnRep_SpeedMultiplier is called again (speedOnRep, on). If the walk speed still has not
--   moved 0.5 s later, the game's WalkSpeedMultiplier (1.10) is raised instead (plan B, logged).
-- v0.5.7
--   Sprint probe: watches the movement speed itself (no "sprinting" line in v0.5.6).
-- v0.5.6
--   The game closed after landing: the v0.5.5 sprint probe queued a timer on every StopSprint
--   call (about every frame). It now reads at once, queues nothing (cfg.sprintProbe).
-- v0.5.5
--   Plan B worked (202, still 202 30 s later): DesiredWalkSpeed is now raised directly, the
--   multipliers are left alone. Sprint probe logs sprint state changes only.
-- v0.5.4
--   Neither moved the walk speed (187): DesiredWalkSpeed is computed once. Plan B now raises
--   DesiredWalkSpeed itself, plan C the movement's MaxWalkSpeed if still 187. Sprint probe: the
--   walk speed is logged after the first sprints, and 30 s after landing (reset by the game?).

EFFECTS = { pawns = {}, traceHooked = false, armorHooked = false, armorMode = "param", armorChecks = 0 }

CHARACTER_CLASS = "/Game/Blueprints/Player/BP_Character.BP_Character_C"
PARENT_CLASS = "/Game/Blueprints/Player/BP_ParentCharacter.BP_ParentCharacter_C"

-- bonuses of the unlocked skills (host's tree)
function bonusHealth()
    local n = 0
    if SK.owned.hp1 then n = n + 10 end
    if SK.owned.hp2 then n = n + 10 end
    return n
end

function damageCut()
    local n = 0
    if SK.owned.armor1 then n = n + 0.05 end
    if SK.owned.armor2 then n = n + 0.05 end
    return n
end

function bonusSpeed()
    local n = 0
    if SK.owned.speed1 then n = n + 0.04 end
    if SK.owned.speed2 then n = n + 0.04 end
    return n
end

local function num(v) return type(v) == "number" and v or nil end

---------------------------------------------------------------------------
-- Speed
---------------------------------------------------------------------------
local function moveText(pawn)
    local mv = readProp(pawn, "CharacterMovement")
    local maxW = valid(mv) and num(readProp(mv, "MaxWalkSpeed")) or nil
    local desired = num(readProp(pawn, "DesiredWalkSpeed"))
    local base = num(readProp(pawn, "BaseWalkSpeed"))
    local wm = num(readProp(pawn, "WalkSpeedMultiplier"))
    return string.format("MaxWalkSpeed %s, DesiredWalkSpeed %s (base %s x %s)",
        maxW and string.format("%.1f", maxW) or "?", desired and string.format("%.1f", desired) or "?",
        base and string.format("%.0f", base) or "?", wm and string.format("%.2f", wm) or "?")
end

local function maxWalk(pawn)
    local mv = readProp(pawn, "CharacterMovement")
    return valid(mv) and num(readProp(mv, "MaxWalkSpeed")) or nil, mv
end

-- v0.5.5: the walk speed the game aims at (DesiredWalkSpeed, computed once at spawn: 170 x 1.10
-- = 187), raised and applied by the game's CheckWalkSpeed (measured: 187 -> 202, still 202 30 s
-- later). SpeedMultiplier / WalkSpeedMultiplier are no longer touched (no effect on the speed).
-- Plan C (movement's MaxWalkSpeed) only if the walk speed has not moved 0.5 s later.
local function applySpeed(pawn, st)
    local bonus = bonusSpeed()
    local dw = num(readProp(pawn, "DesiredWalkSpeed"))
    if not dw then log("EFFECTS: %s DesiredWalkSpeed unreadable", shortName(pawn)) return false end
    if not st.desiredBase then st.desiredBase = dw end
    local want = st.desiredBase * (1 + bonus)
    if math.abs(dw - want) < 0.05 then return false end
    local before = moveText(pawn)
    local w0 = maxWalk(pawn)
    pcall(function() pawn.DesiredWalkSpeed = want end)
    local okCheck = pcall(function() pawn:CheckWalkSpeed() end)
    log("EFFECTS: %s DesiredWalkSpeed %.1f -> %.1f (+%d%%, CheckWalkSpeed %s): before %s", shortName(pawn), dw,
        num(readProp(pawn, "DesiredWalkSpeed")) or -1, math.floor(bonus * 100 + 0.5), okCheck and "ok" or "failed", before)
    local e = entry(pawn)
    ExecuteWithDelay(500, function()
        ExecuteInGameThread(function()
            local o = live(e)
            if not o then return end
            local w, mv = maxWalk(o)
            log("EFFECTS: %s speed 0.5 s later: %s", shortName(o), moveText(o))
            if not w0 or not w or math.abs(w - w0) > 0.5 or not cfg.speedPlanB then return end
            pcall(function() mv.MaxWalkSpeed = w0 * (1 + bonus) end)
            st.planC = true
            log("EFFECTS: %s plan C: MaxWalkSpeed %.1f -> %.1f", shortName(o), w, num(readProp(mv, "MaxWalkSpeed")) or -1)
        end)
    end)
    return true
end

---------------------------------------------------------------------------
-- Max HP
---------------------------------------------------------------------------
local function applyHealth(pawn, st)
    local bonus = bonusHealth()
    local maxH = num(readProp(pawn, "MaxHealth"))
    local hp = num(readProp(pawn, "Health"))
    if not maxH or not hp then log("EFFECTS: %s health unreadable", shortName(pawn)) return end
    if not st.base then st.base = maxH end
    local want = st.base + bonus
    if math.abs(maxH - want) < 0.01 then return false end
    local full = hp >= maxH - 0.01
    pcall(function() pawn.MaxHealth = want end)
    if full then pcall(function() pawn.Health = want end) end
    if cfg.healthOnRep then pcall(function() pawn:OnRep_Health() end) end
    log("EFFECTS: %s MaxHealth %.0f -> %.0f (+%d), Health %.0f -> %.0f",
        shortName(pawn), maxH, num(readProp(pawn, "MaxHealth")) or -1, bonus, hp, num(readProp(pawn, "Health")) or -1)
    return true
end

local function applyAll(e, why)
    local pawn = live(e)
    if not pawn then return end
    if className(pawn) ~= "BP_Character_C" then return end
    -- the server's game: a freshly created actor may still claim authority on a client, the
    -- game mode only exists on the server
    local gsl = safe(function() return StaticFindObject("/Script/Engine.Default__GameplayStatics") end)
    local gm = valid(gsl) and safe(function() return gsl:GetGameMode(pawn) end) or nil
    if not valid(gm) or safe(function() return pawn:HasAuthority() end) ~= true then
        dlog("EFFECTS: %s not ours (another player hosts): nothing applied", shortName(pawn))
        return
    end
    local st = EFFECTS.pawns[e.path]
    if not st then st = {} EFFECTS.pawns[e.path] = st end
    if bonusHealth() > 0 then
        local changed = applyHealth(pawn, st)
        if changed and st.healthSet then log("EFFECTS: the game had reset MaxHealth (%s): applied again", why) end
        if changed then st.healthSet = true end
    end
    if bonusSpeed() > 0 and why ~= "early" then
        local changed = applySpeed(pawn, st)
        if changed and st.speedSet then log("EFFECTS: the game had reset SpeedMultiplier (%s): applied again", why) end
        if changed then st.speedSet = true end
    end
    if why == "spawn" then hookDamageTrace() hookArmor() hookSprintProbe() end
    if why == "late" then log("EFFECTS: %s speed 30 s after landing: %s", shortName(pawn), moveText(pawn)) end
end

function onCharacterCreated(obj)
    local e = entry(obj)
    if not e or (e.path or ""):find("Default__", 1, true) then return end
    ExecuteInGameThread(function() timed("effects", function() applyAll(e, "early") end) end)
    ExecuteWithDelay(2000, function()
        ExecuteInGameThread(function() timed("effects", function() applyAll(e, "spawn") end) end)
    end)
    ExecuteWithDelay(7000, function()
        ExecuteInGameThread(function() timed("effects", function() applyAll(e, "check") end) end)
    end)
    if bonusSpeed() > 0 then
        ExecuteWithDelay(30000, function()
            ExecuteInGameThread(function() timed("effects", function() applyAll(e, "late") end) end)
        end)
    end
end

---------------------------------------------------------------------------
-- Damage taken (armor skills)
---------------------------------------------------------------------------
local function onCheckDamage(ctx, damage, damageType)
    local cut = damageCut()
    if cut <= 0 then return end
    local self = safe(function() return ctx:get() end)
    if not valid(self) or safe(function() return self:HasAuthority() end) ~= true then return end
    local d = num(safe(function() return damage:get() end))
    if not d or d <= 0 then return end
    local hp = num(readProp(self, "Health"))
    local want = d * (1 - cut)
    if EFFECTS.armorMode == "param" then pcall(function() damage:set(want) end) end
    local e = entry(self)
    ExecuteInGameThread(function()
        local o = live(e)
        local after = o and num(readProp(o, "Health")) or nil
        if not hp or not after then return end
        local lost = hp - after
        -- the parameter was ignored: the full damage was taken -> give back the cut part
        if EFFECTS.armorMode == "param" and math.abs(lost - d) < 0.05 and math.abs(d - want) > 0.05 then
            EFFECTS.armorMode = "refund"
            log("ARMOR: the game ignored the lowered damage: refund mode from now on")
        end
        if EFFECTS.armorMode == "refund" and after > 0 and lost > 0.05 then
            local back = math.min(d - want, lost)
            local maxH = num(readProp(o, "MaxHealth")) or after + back
            pcall(function() o.Health = math.min(after + back, maxH) end)
            pcall(function() o:OnRep_Health() end)
            after = num(readProp(o, "Health")) or after
            lost = hp - after
        end
        if EFFECTS.armorChecks < 20 or cfg.debugLogs then
            EFFECTS.armorChecks = EFFECTS.armorChecks + 1
            log("ARMOR: %s hit for %.2f -> %.2f (-%d%%, %s): Health %.1f -> %.1f (lost %.2f)",
                shortName(o) or "?", d, want, math.floor(cut * 100 + 0.5), EFFECTS.armorMode, hp, after, lost)
        end
    end)
end

function hookArmor()
    if EFFECTS.armorHooked then return end
    EFFECTS.armorHooked = true
    local ok, err = pcall(RegisterHook, PARENT_CLASS .. ":CheckDamage", onCheckDamage)
    log(ok and "EFFECTS: damage taken hook in (CheckDamage, -%d%% now)" or "EFFECTS: damage hook failed: %s",
        ok and math.floor(damageCut() * 100 + 0.5) or tostring(err))
end

---------------------------------------------------------------------------
-- Sprint probe (v0.5.4): walk speed 0.3 s after the first sprints start / stop
---------------------------------------------------------------------------
function hookSprintProbe()
    if EFFECTS.sprintHooked or bonusSpeed() <= 0 or not cfg.sprintProbe then return end
    EFFECTS.sprintHooked = true
    EFFECTS.sprintLogs = 0
    -- v0.5.6: the game calls StopSprint about every frame. v0.5.5 queued a delayed read on each
    -- call: thousands of timers, and the game closed. Now nothing is queued: the hook reads the
    -- sprint state right away, and does nothing at all once 8 changes are logged.
    for _, fname in ipairs({ "TrySprint", "StopSprint" }) do
        pcall(RegisterHook, CHARACTER_CLASS .. ":" .. fname, function(ctx)
            if EFFECTS.sprintLogs >= 8 then return end
            local o = safe(function() return ctx:get() end)
            if not valid(o) then return end
            -- v0.5.7: no "sprinting" line came in v0.5.6: the movement speed itself is watched
            -- (a change of 1 or more is logged), with both sprint flags of the game
            local w = maxWalk(o)
            if not w or (EFFECTS.lastWalk and math.abs(w - EFFECTS.lastWalk) < 1) then return end
            EFFECTS.lastWalk = w
            EFFECTS.sprintLogs = EFFECTS.sprintLogs + 1
            log("SPRINT: %s, IsSprinting %s, IsSprinting_0 %s: %s", fname, tostring(readProp(o, "IsSprinting")),
                tostring(readProp(o, "IsSprinting_0")), moveText(o))
        end)
    end
end

---------------------------------------------------------------------------
-- Damage trace (v0.4.0, traceDamage): which functions run on the host when a player is hit,
-- with their damage value and the health before -> after (read on the next frame)
---------------------------------------------------------------------------
local TRACE = {
    { PARENT_CLASS, "ReceiveAnyDamage" },
    { PARENT_CLASS, "ReceivePointDamage" },
    { PARENT_CLASS, "ReceiveRadialDamage" },
    { PARENT_CLASS, "CheckDamage" },
    { PARENT_CLASS, "CheckDamageType" },
    { PARENT_CLASS, "CheckDamageTypeMultiplier" },
    { PARENT_CLASS, "HitDamageFromMonster" },
    { PARENT_CLASS, "HitDamageFromPlayer" },
    { PARENT_CLASS, "BPI_DamageSpecial_SetDamage" },
    { PARENT_CLASS, "GetDamageEvent" },
    { PARENT_CLASS, "HealthHandle" },
    { CHARACTER_CLASS, "HitDamageFromMonster" },
    { CHARACTER_CLASS, "GetDamageEvent" },
    { CHARACTER_CLASS, "GetDamage" },
    { CHARACTER_CLASS, "HealthHandle" },
}

local function paramText(p)
    local v = safe(function() return p:get() end)
    if type(v) == "number" then return string.format("%.2f", v) end
    if type(v) == "boolean" then return tostring(v) end
    if type(v) == "userdata" then
        if safe(function() return v.GetFullName ~= nil end) then return valid(v) and shortName(v) or "None" end
        return "{}"
    end
    return tostring(v)
end

function hookDamageTrace()
    if EFFECTS.traceHooked or not cfg.traceDamage then return end
    EFFECTS.traceHooked = true
    local ok = 0
    for _, t in ipairs(TRACE) do
        local cls, fname = t[1], t[2]
        local short = (cls:match("%.([%w_]+)$") or cls) .. ":" .. fname
        local done = pcall(RegisterHook, cls .. ":" .. fname, function(ctx, ...)
            local self = safe(function() return ctx:get() end)
            if not valid(self) then return end
            local args = {}
            for i, p in ipairs({ ... }) do
                if i > 4 then break end
                args[#args + 1] = paramText(p)
            end
            local hp = num(readProp(self, "Health"))
            local e = entry(self)
            local auth = safe(function() return self:HasAuthority() end)
            ExecuteInGameThread(function()
                local o = live(e)
                local after = o and num(readProp(o, "Health")) or nil
                log("DAMAGE %s (%s) %s on %s: Health %s -> %s", short, table.concat(args, ", "),
                    auth and "host" or "client", shortName(self) or "?",
                    hp and string.format("%.1f", hp) or "?", after and string.format("%.1f", after) or "?")
            end)
        end)
        if done then ok = ok + 1 end
    end
    log("EFFECTS: damage trace in (%d / %d functions)", ok, #TRACE)
end

---------------------------------------------------------------------------
-- Start: the game tells us of every new mission character
---------------------------------------------------------------------------
local okNotify, errNotify = pcall(NotifyOnNewObject, CHARACTER_CLASS, function(obj)
    onCharacterCreated(obj)
end)
log(okNotify and "EFFECTS: watching mission characters (max HP, damage taken, speed)" or "EFFECTS: watch failed: %s",
    tostring(errNotify))
