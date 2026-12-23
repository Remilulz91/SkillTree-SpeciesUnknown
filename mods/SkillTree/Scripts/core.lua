-- SkillTree / core.lua - Configuration, logging, helpers, language.
-- Loaded by main.lua into the mod's shared environment (no "local" at file level for names
-- the other files need).

---------------------------------------------------------------------------
-- Configuration
---------------------------------------------------------------------------
okCfg, cfg = pcall(require, "config")
if not okCfg or type(cfg) ~= "table" then cfg = {} end
function default(k, v) if cfg[k] == nil then cfg[k] = v end end
default("enabled", true)
default("language", "auto")
default("debugLogs", false)
default("hookRetrySeconds", 3)
default("gamepadNav", true)
default("pageMargins", { 0, 0, 0, 0 })   -- left, top, right, bottom: extra margins (the game's pages have none)
default("pageAnimation", true)
default("showWallet", true)   -- U.Credits wallet visible on the Skills page
default("testPoints", 0)      -- extra points for tests (not saved)
default("ownedColor", { R = 0.45, G = 1.0, B = 0.55, A = 1.0 })   -- tint of an unlocked skill
default("healthOnRep", false)   -- v0.4/0.5.1 called OnRep_Health on the host: the healing flash
default("sprintProbe", true)    -- log the first 8 changes of the movement speed (walk / sprint)
default("hitProbe", true)       -- log what changes on the target of the first 6 weapon hits (v0.6 tests)
default("traceDamage", false)  -- log the damage functions run when a player is hit (v0.4 tests)
default("missionDump", false)  -- log the game state at the end of a mission (to tell a failed capture)
default("resetSkills", false) -- true: every launch starts with no point and no skill (tests)
default("animOutSeconds", 0.15)   -- page left: fade out (the game's value)
default("animDelaySeconds", 0.05) -- pause between both (the menu's interDelay)
default("animInSeconds", 0.15)    -- page shown: fade in (the game's value)

---------------------------------------------------------------------------
-- Logging (SkillTree.log next to the mod, rewritten at every launch)
---------------------------------------------------------------------------
function modDir()
    local ok, info = pcall(debug.getinfo, modDir, "S")
    if ok and info and type(info.source) == "string" then
        local src = info.source:gsub("^@", "")
        local scripts = src:match("^(.*)[/\\][^/\\]+$")
        if scripts then return scripts:match("^(.*)[/\\][^/\\]+$") or scripts end
    end
    return "."
end

LOG_PATH = modDir() .. "\\SkillTree.log"
logFile = io.open(LOG_PATH, "w")

function log(fmt, ...)
    local msg
    if select("#", ...) > 0 then
        local ok, s = pcall(string.format, fmt, ...)
        msg = ok and s or (tostring(fmt) .. " <format err>")
    else
        msg = tostring(fmt)
    end
    pcall(print, "[" .. MOD .. "] " .. msg .. "\n")
    if logFile then
        pcall(function()
            logFile:write(tostring(os.date("%H:%M:%S")) .. " " .. msg .. "\n")
            logFile:flush()
        end)
    end
end

function dlog(fmt, ...) if cfg.debugLogs then log(fmt, ...) end end

errCount = 0
function logErr(where, err)
    errCount = errCount + 1
    if errCount <= 30 then log("ERROR %s: %s", where, tostring(err)) end
    if errCount == 30 then log("(further errors hidden)") end
end

logged = {}
function logOnce(key, fmt, ...)
    if logged[key] then return end
    logged[key] = true
    log(fmt, ...)
end

-- Time a piece of work; "PERF" line in debug mode, "SLOW" line above slowMs (default 8 ms).
-- v0.2: menu clicks allow 25 ms (one-off; the game's own navigation rebuild takes ~10 ms)
function timed(name, fn, slowMs)
    local t0 = os.clock()
    local ok, err = pcall(fn)
    local dt = (os.clock() - t0) * 1000
    if not ok then logErr(name, err) end
    if dt > (slowMs or 8) then log("SLOW %s: %.1f ms", name, dt)
    else dlog("PERF %s: %.2f ms", name, dt) end
    return ok, err
end

---------------------------------------------------------------------------
-- Timers, on the game's own thread (v0.5.9)
---------------------------------------------------------------------------
-- ExecuteWithDelay and LoopAsync run their callback on another thread, with the same Lua memory
-- as the hooks: when both run at the same moment the game crashes in UE4SS.dll (seen with
-- MysteryContract v0.4.0, crash dump). An ExecuteInGameThread inside does not help: the outer
-- callback still runs on the other thread. ExecuteInGameThreadWithDelay runs on the game thread.
-- Older UE4SS without it: the old timers are kept as a fallback.
hasGameTimers = type(ExecuteInGameThreadWithDelay) == "function"

-- fn once, in ms milliseconds, on the game thread
function later(ms, fn, where)
    local function run()
        local ok, err = pcall(fn)
        if not ok then logErr(where or "timer", err) end
    end
    if hasGameTimers then
        local ok, err = pcall(ExecuteInGameThreadWithDelay, ms, run)
        if ok then return end
        logErr((where or "timer") .. " (game thread timer)", err)
    end
    ExecuteWithDelay(ms, function() ExecuteInGameThread(run) end)
end

-- fn every ms milliseconds, on the game thread, until it returns true. Each step schedules the
-- next one at its end, even after an error (pcall): never two steps waiting at once.
function every(ms, fn, where)
    if not hasGameTimers then
        local stop = false
        LoopAsync(ms, function()
            if stop then return true end
            ExecuteInGameThread(function()
                if stop then return end
                local ok, done = pcall(fn)
                if not ok then logErr(where or "loop", done) elseif done == true then stop = true end
            end)
            return stop
        end)
        return
    end
    local function step()
        local ok, done = pcall(fn)
        if not ok then logErr(where or "loop", done) done = false end
        if done == true then return end
        local okT, err = pcall(ExecuteInGameThreadWithDelay, ms, step)
        if not okT then logErr((where or "loop") .. " (game thread timer)", err) end
    end
    local okT, err = pcall(ExecuteInGameThreadWithDelay, ms, step)
    if not okT then logErr((where or "loop") .. " (game thread timer)", err) end
end

---------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------
function safe(f, ...)
    local ok, r = pcall(f, ...)
    if ok then return r end
    return nil
end

function valid(o)
    if o == nil or type(o) ~= "userdata" then return false end
    return safe(function() return o:IsValid() end) == true
end

function shortName(o) return safe(function() return o:GetFName():ToString() end) or "?" end
function className(o) return shortName(safe(function() return o:GetClass() end)) end
function fullName(o) return safe(function() return o:GetFullName() end) end
function readProp(o, name) return safe(function() return o[name] end) end
function addr(o) return safe(function() return o:GetAddress() end) end

-- IMPORTANT (AlliedDefense v0.2/v0.4 crashes): never keep a UObject across frames, the GC may
-- have freed it. We keep path + address and find the object again before each use.
function entry(o)
    local fn = fullName(o)
    if not fn then return nil end
    return { path = (fn:gsub("^%S+%s+", "")), addr = addr(o) }
end

function live(e)
    if not e then return nil end
    local o = safe(function() return StaticFindObject(e.path) end)
    if not valid(o) then return nil end
    if e.addr ~= nil and addr(o) ~= e.addr then return nil end
    return o
end

function textOf(w)
    local t = safe(function() return w:GetText():ToString() end)
    return type(t) == "string" and t or nil
end

function setText(w, t)
    if not valid(w) then return end
    if textOf(w) ~= t then pcall(function() w:SetText(FText(t)) end) end
end

-- Children of a native panel (a user widget is not walked into)
function children(w)
    local out = {}
    local n = safe(function() return w:GetChildrenCount() end)
    if type(n) ~= "number" then return out end
    for i = 0, n - 1 do
        local c = safe(function() return w:GetChildAt(i) end)
        if valid(c) then out[#out + 1] = c end
    end
    return out
end

-- First widget named `name` under w (native panels only, depth-limited)
function findByName(w, name, depth)
    depth = depth or 0
    if not valid(w) or depth > 12 then return nil end
    if shortName(w) == name then return w end
    for _, c in ipairs(children(w)) do
        local r = findByName(c, name, depth + 1)
        if r then return r end
    end
    return nil
end

function localController()
    for _, pc in ipairs(safe(function() return FindAllOf("BP_MyPlayerController_C") end) or {}) do
        if valid(pc) and safe(function() return pc:IsLocalController() end) == true then return pc end
    end
    return nil
end

---------------------------------------------------------------------------
-- Language: { English, French } pairs
---------------------------------------------------------------------------
lang = "en"
culture = nil

-- reference: a text the game shows in its own language (our CHALLENGES button)
function detectLanguage(reference)
    local want = cfg.language
    if want == "en" or want == "fr" then lang = want return end
    local t = reference and reference:lower() or nil
    local new
    if t == "défis" or t == "defis" then new = "fr"
    elseif t and t ~= "" then new = "en"
    else
        if not culture then
            culture = "?"
            local lib = StaticFindObject("/Script/Engine.Default__KismetInternationalizationLibrary")
            if valid(lib) then
                local c = safe(function() return lib:GetCurrentLanguage() end)
                if c ~= nil and type(c) ~= "string" then c = safe(function() return c:ToString() end) end
                if type(c) == "string" and c ~= "" then culture = c end
            end
        end
        new = culture:lower():sub(1, 2) == "fr" and "fr" or "en"
    end
    if new ~= lang then
        lang = new
        log("Language: %s", lang)
    end
end

function L(pair)
    if type(pair) ~= "table" then return tostring(pair) end
    return lang == "fr" and pair[2] or pair[1]
end
