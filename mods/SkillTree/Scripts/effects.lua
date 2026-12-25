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
-- v0.5.8
--   Speed kept on the fly before each TrySprint / StopSprint / CheckWalkSpeed (the game rewrites
--   DesiredWalkSpeed on every sprint change): walk and sprint +4% / +8%, host's own character.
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

EFFECTS = { pawns = {}, speedPawns = {}, sprintLogs = 0, traceHooked = false, armorHooked = false, armorMode = "param", armorChecks = 0 }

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

function bonusDamage()
    local n = 0
    if SK.owned.damage1 then n = n + 0.05 end
    if SK.owned.damage2 then n = n + 0.05 end
    return n
end

function spreadCut() return SK.owned.spread1 and 0.10 or 0 end
function regenBonus() return SK.owned.regen1 and 0.15 or 0 end
function drainCut() return SK.owned.drain1 and 0.10 or 0 end
function slideBonus() return SK.owned.slide1 and 0.10 or 0 end
function ammoBonus() return SK.owned.ammo1 and 0.15 or 0 end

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
-- v0.5.8: the game rewrites DesiredWalkSpeed itself on every sprint start / stop (measured:
-- TrySprint 450, StopSprint back to 187 = 170 x 1.10), so a value set once is lost at the first
-- sprint. The speed is now kept on the fly: TrySprint / StopSprint / CheckWalkSpeed run about
-- every frame, and before each the raw value the game wrote is raised (walk 187 -> 202, sprint
-- 450 -> 486 at +8%). No timer, no object search: a read and two writes.
-- Only the host's OWN character (locally controlled): another player's game moves him with its
-- own speed, and a different speed on the host would pull him back (corrections).
local function keepSpeed(o, st)
    local bonus = bonusSpeed()
    if bonus <= 0 then return end
    local d = num(readProp(o, "DesiredWalkSpeed"))
    if not d then return end
    if not st.lastSet or math.abs(d - st.lastSet) > 0.05 then
        st.lastRaw = d
        st.lastSet = d * (1 + bonus)
        pcall(function() o.DesiredWalkSpeed = st.lastSet end)
    end
    local w, mv = maxWalk(o)
    if w and st.lastRaw and math.abs(w - st.lastRaw) < 0.5 then
        pcall(function() mv.MaxWalkSpeed = st.lastSet end)
    end
end

local function addrOf(o) return safe(function() return o:GetAddress() end) end

local function onSpeedEvent(fname, ctx)
    local o = safe(function() return ctx:get() end)
    if not valid(o) then return end
    local st = EFFECTS.speedPawns[addrOf(o) or 0]
    if not st then return end
    -- the probe reads first: what the game left since the last call, i.e. the speed the
    -- movement really used (if the game rewrote its raw value every frame, it shows here)
    if cfg.sprintProbe and EFFECTS.sprintLogs < 8 then
        local w = maxWalk(o)
        if w and not (EFFECTS.lastWalk and math.abs(w - EFFECTS.lastWalk) < 1) then
            EFFECTS.lastWalk = w
            EFFECTS.sprintLogs = EFFECTS.sprintLogs + 1
            log("SPRINT: %s, sprinting %s: %s", fname, tostring(readProp(o, "IsSprinting_0")), moveText(o))
        end
    end
    keepSpeed(o, st)
end

function hookSpeed()
    if EFFECTS.speedHooked then return end
    EFFECTS.speedHooked = true
    local ok = 0
    for _, fname in ipairs({ "TrySprint", "StopSprint", "CheckWalkSpeed" }) do
        local cls = fname == "CheckWalkSpeed" and PARENT_CLASS or CHARACTER_CLASS
        if pcall(RegisterHook, cls .. ":" .. fname, function(ctx) onSpeedEvent(fname, ctx) end) then ok = ok + 1 end
    end
    log("EFFECTS: speed hooks in (%d / 3: sprint start, sprint stop, walk speed)", ok)
end

local function applySpeed(pawn, st)
    if not st.speedOn then
        local local_ = safe(function() return pawn:IsLocallyControlled() end)
        if local_ ~= true then
            dlog("EFFECTS: %s is another player's character: speed left to his game", shortName(pawn))
            return false
        end
        st.speedOn = true
        EFFECTS.speedPawns = {}   -- one own character at a time (a new one after a respawn)
        EFFECTS.speedPawns[addrOf(pawn) or 0] = st
        hookSpeed()
    end
    local before = moveText(pawn)
    keepSpeed(pawn, st)
    pcall(function() pawn:CheckWalkSpeed() end)
    log("EFFECTS: %s speed +%d%%: before %s, now %s", shortName(pawn),
        math.floor(bonusSpeed() * 100 + 0.5), before, moveText(pawn))
    return false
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
    if bonusSpeed() > 0 and why == "spawn" then applySpeed(pawn, st) end
    if why == "spawn" then hookDamageTrace() hookArmor() hookWeapons() hookAim() hookStamina() end
    if why == "late" then log("EFFECTS: %s speed 30 s after landing: %s", shortName(pawn), moveText(pawn)) end
end

function onCharacterCreated(obj)
    local e = entry(obj)
    if not e or (e.path or ""):find("Default__", 1, true) then return end
    -- v0.9.1: a new character may reuse an old one's address: its stamina record is dropped
    -- now, at creation. v0.8.0 cleared every record 2 s later, after the stamina bonus had
    -- already been applied: it was applied a second time (0.015 -> 0.01725 -> 0.01984).
    local a = safe(function() return obj:GetAddress() end)
    if a then EFFECTS.stamina[a] = nil end
    ExecuteInGameThread(function() timed("effects", function() applyAll(e, "early") end) end)
    -- v0.5.9: game thread timers (later), same delays
    later(2000, function() timed("effects", function() applyAll(e, "spawn") end) end, "effects")
    later(7000, function() timed("effects", function() applyAll(e, "check") end) end, "effects")
    if bonusSpeed() > 0 and cfg.debugLogs then   -- v0.9.0: speed check 30 s later, tests only
        later(30000, function() timed("effects", function() applyAll(e, "late") end) end, "effects")
    end
end

---------------------------------------------------------------------------
-- Weapon damage (v0.6.0, Combat: Damage +5% / +5%)
---------------------------------------------------------------------------
-- A shot is aimed on the shooter's own machine, then the hit is sent to the host
-- (HitActor(Server) / HitActorMultiple(Server)), whose game applies the weapon's Damage (pistol
-- 14). So the host's copy of every weapon decides the damage of the whole crew: just before each
-- hit is applied, the raw value the game holds is raised (14 -> 14.7 at +5%), like the speed:
-- a new raw value (weapon upgrade, new weapon) is raised again, ours is left alone. No timer.
WEAPON_CLASS = "/Game/Weapon/Weapon_Base.Weapon_Base_C"
EFFECTS.weapons = {}      -- weapon address -> { raw, set }
EFFECTS.weaponLogs = {}   -- weapon class -> lines logged

-- v0.6.1: proof that the raised damage is the one dealt: the first hits (cfg.hitProbe) log the
-- target's health before the hit and on the next frame. The target comes from the HitResult
-- (its Component's owner); the monster's health name is tried among a few usual names.
-- v0.6.4: hit probe. The engine's damage functions are not used for monsters (v0.6.3: no line
-- while hitting zombies and the specimen). At the first hit on a kind of monster, the probe looks
-- through its own Blueprint functions for those about damage / health / hits, hooks them, and
-- logs their first calls with their values: we see the function that takes the weapon's damage
-- and the value it receives (14.70 with +5% = raised damage used). cfg.hitProbe, capped.
EFFECTS.hitLogs = 0
EFFECTS.probedClasses = {}
EFFECTS.probeHooks = 0
local PROBE_WORDS = { "damage", "health", "hit", "hurt", "life", "dead", "death", "kill" }

local function targetOf(hitParam)
    local hit = safe(function() return hitParam:get() end)
    if hit == nil then return nil end
    local comp = safe(function() return hit.Component end)
    if comp ~= nil and safe(function() return comp.Get ~= nil end) then comp = safe(function() return comp:Get() end) end
    local actor = valid(comp) and safe(function() return comp:GetOwner() end) or nil
    if valid(actor) then return actor end
    local h = safe(function() return hit.HitObjectHandle end)
    actor = h and safe(function() return h.Actor end)
    if actor ~= nil and safe(function() return actor.Get ~= nil end) then actor = safe(function() return actor:Get() end) end
    return valid(actor) and actor or nil
end

local function valueText(p)
    local v = safe(function() return p:get() end)
    if type(v) == "number" then return (v == math.floor(v)) and string.format("%d", v) or string.format("%.2f", v) end
    if type(v) == "boolean" then return tostring(v) end
    if type(v) == "userdata" and safe(function() return v.GetFullName ~= nil end) then
        return valid(v) and (shortName(v) or "?") or "None"
    end
    return "_"
end

local function probeClass(target)
    local cls = safe(function() return target:GetClass() end)
    local cname = className(target) or "?"
    if not valid(cls) or EFFECTS.probedClasses[cname] then return end
    EFFECTS.probedClasses[cname] = true
    local names = {}
    local guard = 0
    while valid(cls) and guard < 8 and EFFECTS.probeHooks < 40 do
        guard = guard + 1
        local cfull = safe(function() return cls:GetFullName() end) or ""
        if cfull:find("/Script/", 1, true) then break end
        safe(function()
            cls:ForEachFunction(function(f)
                if EFFECTS.probeHooks >= 40 then return true end
                local fname = shortName(f) or ""
                local low = fname:lower()
                local match = false
                for _, w in ipairs(PROBE_WORDS) do if low:find(w, 1, true) then match = true break end end
                if not match or low:find("dispatch", 1, true) or low:find("^onrep") then return end
                local path = (safe(function() return f:GetFullName() end) or ""):gsub("^%S+%s+", "")
                local owner = shortName(cls) or "?"
                if pcall(RegisterHook, path, function(ctx, ...)
                    if EFFECTS.hitLogs >= 16 then return end
                    EFFECTS.hitLogs = EFFECTS.hitLogs + 1
                    local args = {}
                    for i, prm in ipairs({ ... }) do
                        if i > 5 then break end
                        args[#args + 1] = valueText(prm)
                    end
                    local self = safe(function() return ctx:get() end)
                    log("HIT: %s:%s (%s) on %s", owner, fname, table.concat(args, ", "),
                        valid(self) and shortName(self) or "?")
                end) then
                    EFFECTS.probeHooks = EFFECTS.probeHooks + 1
                    names[#names + 1] = owner .. ":" .. fname
                end
            end)
        end)
        cls = safe(function() return cls:GetSuperStruct() end)
    end
    log("HIT: probe on %s: %d function(s): %s", cname, #names, #names > 0 and table.concat(names, ", ") or "none")
end

-- raise the host's copy of a weapon's damage (a new raw value is raised again, ours is left)
local function raiseWeapon(w, why)
    local bonus = bonusDamage()
    if bonus <= 0 then return end
    local d = num(readProp(w, "Damage"))
    if not d then return end
    local addr = safe(function() return w:GetAddress() end) or 0
    local st = EFFECTS.weapons[addr]
    if st and math.abs(d - st.set) <= 0.001 then return end
    st = { raw = d, set = d * (1 + bonus) }
    EFFECTS.weapons[addr] = st
    pcall(function() w.Damage = st.set end)
    local cls = className(w) or "?"
    local n = EFFECTS.weaponLogs[cls] or 0
    if n < 3 or cfg.debugLogs then
        EFFECTS.weaponLogs[cls] = n + 1
        local owner = readProp(w, "PawnOwner")
        log("WEAPON: %s (%s, %s) damage %.2f -> %.2f (+%d%%)", cls, why,
            valid(owner) and shortName(owner) or "no owner", d, num(readProp(w, "Damage")) or -1,
            math.floor(bonus * 100 + 0.5))
    end
end

local function onWeaponHit(fname, ctx, hitParam)
    if bonusDamage() <= 0 then return end
    local w = safe(function() return ctx:get() end)
    if not valid(w) or safe(function() return w:HasAuthority() end) ~= true then return end
    raiseWeapon(w, fname)
    if cfg.hitProbe and (fname == "HitActor" or fname == "HitActor(Server)") and EFFECTS.probeHooks < 40 then
        local target = targetOf(hitParam)
        if target then probeClass(target) end
    end
end

---------------------------------------------------------------------------
-- Weapons branch (v0.7.0, Host): Spread -10%, Max ammo +15%
---------------------------------------------------------------------------
-- A shot is aimed on the shooter's own machine with his copy of the weapon (spread), and his
-- copy keeps his magazine: the host's mod can only change the host's own weapons. Just before
-- each shot of a weapon held by the host's own character (Fire / CE_OnFire), its spread values
-- are lowered and its ammo maximums raised, like the speed: a new raw value (upgrade) is changed
-- again, ours is left alone. A weapon the host dropped and another player picked up gets its
-- game values back at its next shot. No timer.
local SPREAD_PROPS = { "MaxSpread", "SpreadIntensity", "SpreadShootMin", "SpreadShootMax" }
local AMMO_PROPS = { "AmmoMax", "AmmoInventoryMax" }
EFFECTS.aim = {}        -- weapon address -> { prop = { raw, set } }
EFFECTS.aimLogs = {}    -- weapon class -> lines logged

local function keepProp(w, st, prop, factor, isInt)
    local v = num(readProp(w, prop))
    if not v or v == 0 then return nil end   -- 0: nothing to scale (unused by this weapon)
    local k = st[prop]
    if k and math.abs(v - k.set) < 0.0001 then return nil end
    local set = v * factor
    if isInt then
        set = math.floor(set + 0.5)
        -- v0.8.2: small counts (electric gun: 1 charge, 3 in reserve) gained nothing once
        -- rounded: a raised count of 2 or more gets at least +1 (a single charge stays 1)
        if factor > 1 and set <= v and v >= 2 then set = v + 1 end
    end
    if math.abs(set - v) < 0.0001 then return nil end   -- nothing would change
    st[prop] = { raw = v, set = set }
    pcall(function() w[prop] = set end)
    return string.format("%s %s -> %s", prop, isInt and string.format("%d", v) or string.format("%.4g", v),
        isInt and string.format("%d", set) or string.format("%.4g", set))
end

local function restoreProps(w, st)
    for prop, k in pairs(st) do
        local v = num(readProp(w, prop))
        if v and math.abs(v - k.set) < 0.0001 then pcall(function() w[prop] = k.raw end) end
    end
end

local function applyAim(w, mine, why)
    local addr = safe(function() return w:GetAddress() end) or 0
    local st = EFFECTS.aim[addr]
    if not mine then
        if st then restoreProps(w, st) EFFECTS.aim[addr] = nil end
        return
    end
    if not st then st = {} EFFECTS.aim[addr] = st end
    local changes = {}
    if spreadCut() > 0 then
        for _, p in ipairs(SPREAD_PROPS) do
            local c = keepProp(w, st, p, 1 - spreadCut(), false)
            if c then changes[#changes + 1] = c end
        end
    end
    if ammoBonus() > 0 then
        for _, p in ipairs(AMMO_PROPS) do
            local c = keepProp(w, st, p, 1 + ammoBonus(), true)
            if c then changes[#changes + 1] = c end
        end
    end
    if #changes > 0 then
        local cls = className(w) or "?"
        local n = EFFECTS.aimLogs[cls] or 0
        if n < 3 or cfg.debugLogs then
            EFFECTS.aimLogs[cls] = n + 1
            log("AIM: %s (%s): %s", cls, why, table.concat(changes, ", "))
        end
    end
end

local function isMine(pawn)
    return valid(pawn) and safe(function() return pawn:IsLocallyControlled() end) == true
        and safe(function() return pawn:HasAuthority() end) == true
end

local function onWeaponFire(fname, ctx)
    local w = safe(function() return ctx:get() end)
    if not valid(w) then return end
    applyAim(w, isMine(readProp(w, "PawnOwner")), fname)
end

-- v0.8.1: the laser and the flamethrower never went through Fire / CE_OnFire (no AIM line for
-- them in v0.8.0): the weapon is now also changed when a character picks it up
-- (GrabNewWeapon). Once per weapon class, its ammo-like numbers are logged (AIMPROBE) to see
-- what these weapons use instead of AmmoMax, if anything.
local AMMO_WORDS = { "ammo", "fuel", "energy", "battery", "charge", "heat", "gauge", "magazine", "clip", "bullet" }
EFFECTS.aimProbed = {}

local function probeAmmo(w)
    local cname = className(w) or "?"
    if EFFECTS.aimProbed[cname] then return end
    EFFECTS.aimProbed[cname] = true
    local found = {}
    local cls = safe(function() return w:GetClass() end)
    local guard = 0
    while valid(cls) and guard < 6 do
        guard = guard + 1
        if (safe(function() return cls:GetFullName() end) or ""):find("/Script/", 1, true) then break end
        safe(function()
            cls:ForEachProperty(function(p)
                local n = shortName(p) or ""
                local low = n:lower()
                for _, word in ipairs(AMMO_WORDS) do
                    if low:find(word, 1, true) then
                        local v = readProp(w, n)
                        if type(v) == "number" or type(v) == "boolean" then
                            found[#found + 1] = string.format("%s=%s", n, tostring(v))
                        end
                        break
                    end
                end
            end)
        end)
        cls = safe(function() return cls:GetSuperStruct() end)
    end
    log("AIMPROBE: %s: %s", cname, #found > 0 and table.concat(found, ", ") or "no ammo-like number")
end

local function onGrabWeapon(ctx, weaponParam)
    local pawn = safe(function() return ctx:get() end)
    local w = weaponParam and safe(function() return weaponParam:get() end)
    if not valid(pawn) or not valid(w) then return end
    if safe(function() return pawn:HasAuthority() end) ~= true then return end
    local mine = isMine(pawn)
    if mine then probeAmmo(w) end
    applyAim(w, mine, "picked up")
end

function hookAim()
    if EFFECTS.aimHooked or (spreadCut() <= 0 and ammoBonus() <= 0) then return end
    EFFECTS.aimHooked = true
    local ok = 0
    for _, fname in ipairs({ "Fire", "CE_OnFire" }) do
        if pcall(RegisterHook, WEAPON_CLASS .. ":" .. fname, function(ctx) onWeaponFire(fname, ctx) end) then ok = ok + 1 end
    end
    for _, cls in ipairs({ CHARACTER_CLASS, PARENT_CLASS }) do
        if pcall(RegisterHook, cls .. ":GrabNewWeapon", onGrabWeapon) then ok = ok + 1 end
    end
    log("EFFECTS: host weapon hooks in (%d: fire, pick-up; spread -%d%%, max ammo +%d%%)", ok,
        math.floor(spreadCut() * 100 + 0.5), math.floor(ammoBonus() * 100 + 0.5))
end

---------------------------------------------------------------------------
-- Stamina branch (v0.8.0, Host): Recovery +15%, Use -10%, Slide +10%
---------------------------------------------------------------------------
-- The host's own character only (each player's game runs his stamina). The game's values
-- (measured with SkillTreeDiag): StaminaIncreaseSpeed 0.01, StaminaDecreaseSpeed 0.01 (stamina
-- 0..1), SlidingSpeed 650. Kept like the speed: before each UpdateStamina / SlideMovement /
-- BPI_Sliding_StartSliding of the host's character, a new raw value the game wrote (stamina
-- upgrade level...) is changed again, ours is left alone. No timer.
EFFECTS.stamina = {}       -- character address -> { prop = { raw, set } }
EFFECTS.staminaLogs = 0

local function onStaminaEvent(fname, ctx)
    local o = safe(function() return ctx:get() end)
    if not valid(o) then return end
    local addr = safe(function() return o:GetAddress() end) or 0
    local st = EFFECTS.stamina[addr]
    if st == false then return end
    if not st then
        local mine = safe(function() return o:IsLocallyControlled() end) == true
            and safe(function() return o:HasAuthority() end) == true
        if not mine then EFFECTS.stamina[addr] = false return end
        st = {}
        EFFECTS.stamina[addr] = st
    end
    local changes = {}
    local function keep(prop, factor)
        local c = keepProp(o, st, prop, factor, false)
        if c then changes[#changes + 1] = c end
    end
    if regenBonus() > 0 then keep("StaminaIncreaseSpeed", 1 + regenBonus()) end
    if drainCut() > 0 then keep("StaminaDecreaseSpeed", 1 - drainCut()) end
    if slideBonus() > 0 then keep("SlidingSpeed", 1 + slideBonus()) end
    if #changes > 0 and (EFFECTS.staminaLogs < 6 or cfg.debugLogs) then
        EFFECTS.staminaLogs = EFFECTS.staminaLogs + 1
        log("STAMINA: %s (%s): %s", shortName(o) or "?", fname, table.concat(changes, ", "))
    end
end

function hookStamina()
    if EFFECTS.staminaHooked or (regenBonus() <= 0 and drainCut() <= 0 and slideBonus() <= 0) then return end
    EFFECTS.staminaHooked = true
    local ok, names = 0, {}
    for _, fname in ipairs({ "UpdateStamina", "SlideMovement", "BPI_Sliding_StartSliding" }) do
        for _, cls in ipairs({ CHARACTER_CLASS, PARENT_CLASS }) do
            if pcall(RegisterHook, cls .. ":" .. fname, function(ctx) onStaminaEvent(fname, ctx) end) then
                ok = ok + 1
                names[#names + 1] = (cls:match("%.([%w_]+)$") or "?") .. ":" .. fname
            end
        end
    end
    log("EFFECTS: stamina hooks in (%d: %s; recovery +%d%%, use -%d%%, slide +%d%%)", ok, table.concat(names, ", "),
        math.floor(regenBonus() * 100 + 0.5), math.floor(drainCut() * 100 + 0.5), math.floor(slideBonus() * 100 + 0.5))
end

-- v0.6.2: weapons that do not go through HitActor (flamethrower, laser, electric, cryo... to
-- check) get the raise too: 2 s after the host's game creates a weapon, its Damage is raised.
local function onWeaponCreated(obj)
    local a = safe(function() return obj:GetAddress() end)   -- v0.9.1: same for a new weapon
    if a then EFFECTS.weapons[a] = nil EFFECTS.aim[a] = nil end
    if bonusDamage() <= 0 then return end
    local e = entry(obj)
    if not e or (e.path or ""):find("Default__", 1, true) then return end
    later(2000, function()
        local w = live(e)
        if not w then return end
        local gsl = safe(function() return StaticFindObject("/Script/Engine.Default__GameplayStatics") end)
        local gm = valid(gsl) and safe(function() return gsl:GetGameMode(w) end) or nil
        if not valid(gm) or safe(function() return w:HasAuthority() end) ~= true then return end
        raiseWeapon(w, "created")
    end, "weapon created")
end

function hookWeapons()
    if EFFECTS.weaponsHooked or bonusDamage() <= 0 then return end
    EFFECTS.weaponsHooked = true
    local ok = 0
    for _, fname in ipairs({ "HitActor(Server)", "HitActorMultiple(Server)", "HitActor", "HitActorMultiple" }) do
        if pcall(RegisterHook, WEAPON_CLASS .. ":" .. fname, function(ctx, hitParam) onWeaponHit(fname, ctx, hitParam) end) then
            ok = ok + 1
        end
    end
    log("EFFECTS: weapon damage hooks in (%d / 4, +%d%%)", ok, math.floor(bonusDamage() * 100 + 0.5))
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
        if EFFECTS.armorChecks < 5 or cfg.debugLogs then   -- v0.9.0: 5 lines (20 while testing)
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
local okWeapons = pcall(NotifyOnNewObject, WEAPON_CLASS, function(obj) onWeaponCreated(obj) end)
if not okWeapons then log("EFFECTS: weapon watch failed (damage raised on hits only)") end
local okNotify, errNotify = pcall(NotifyOnNewObject, CHARACTER_CLASS, function(obj)
    onCharacterCreated(obj)
end)
log(okNotify and "EFFECTS: watching mission characters (max HP, damage taken, speed, weapon damage, spread, ammo, stamina)" or "EFFECTS: watch failed: %s",
    tostring(errNotify))
