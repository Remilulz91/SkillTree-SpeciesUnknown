-- SkillTreeDiag v0.5 - UE4SS (Lua) diagnostic for Species: Unknown
-- Author: Remilulz_91
--
-- Prepares the SkillTree mod (a skill tree opened from the Escape menu, next to CHALLENGES):
--   Alt+F5  UI scan    : every widget on screen, as a tree (buttons, texts, visibility),
--                        plus every "menu-like" widget class that exists (pause, challenges...)
--   Alt+F6  stats scan : players (Blueprint properties, movement), player state, controller,
--                        game mode / state, game instance; replicated properties tagged [NET]
--   Alt+F7  monitor    : logs widgets entering / leaving the screen, dumps them once per class
--   Alt+F8  hooks      : spies menu buttons (BndEvt__...) and mission-flow functions
--   Alt+F3  marker     : numbered marker in the log
--   Alt+F2  summary    : hook call counts + widget classes seen
--
-- Lessons kept from AlliedDefenseDiag / LightSenseDiag:
--   - no NotifyOnNewObject / ExecuteWithDelay (callbacks outside the game thread crashed v0.1);
--   - every key and every loop tick runs inside ExecuteInGameThread;
--   - hooks OFF really unregisters them: turn them OFF before leaving a mission.
--
-- v0.2 (after the first log):
--   - widget tree depth 12 -> 30: the pause menu buttons sat at depth 13 and were cut;
--   - nested user widgets of interest (main page, challenges page, WBP_MainButton) dumped too;
--   - monitor every 2 s instead of 500 ms (the game keeps ~4 000 widgets alive), tick timed;
--   - game hooks installed before the menu ones, settings / glossary / debug pages not spied
--     (in v0.1 they filled the 120 hooks and the mission-end functions were never spied);
--   - mission end functions spied (FinishGame, SetEndState, SetUpEndData, PreTravelToLobby...);
--   - player weapons dumped; replication flags tried through GetPropertyFlags too.
-- v0.3 (SkillTree v0.1: our buttons are skipped by the gamepad):
--   - Alt+F9: navigation dump of the open Escape menu: registeredDynWidgets, the WanaCross
--     interaction component (class + arrays listed), the WanaCross_Button class (native level
--     too) and, side by side, every value of the CHALLENGES button and of our SKILLS button;
--   - Alt+F8 now spies the gamepad navigation (game hooks off: hookGame = false).
-- v0.4 (SkillTree v0.2.3: our transition does not move like the game's):
--   - Alt+F1: page animation spy. Lists every WidgetAnimation of the menu's pages with its
--     length, spies the menu's page switch (_LaunchSwitchPage, SwitchPage, GetAnimInfo) and,
--     while a switch plays, samples opacity / translation / scale / angle of every page and of
--     its first two levels of children every 15 ms (changes only, time in ms).
-- v0.5 (SkillTree v0.2.4: the Skills page looks smaller than the game's pages):
--   - Alt+F12: layout dump of the page on screen: viewport size and DPI scale, then for every
--     widget (depth 7) its real size / position on screen, its slot (canvas anchors, offsets,
--     size, alignment; box padding, alignment, size rule) and the font size of every text.
--
-- READ-ONLY: no property written, no function blocked, no widget created.

local VERSION = "0.5.0"
local MOD = "SkillTreeDiag"

---------------------------------------------------------------------------
-- Configuration
---------------------------------------------------------------------------
local okCfg, cfg = pcall(require, "config")
if not okCfg or type(cfg) ~= "table" then cfg = {} end
local function default(k, v) if cfg[k] == nil then cfg[k] = v end end
default("playerBaseClass", "BP_ParentCharacter_C")
default("gameInstanceClass", "BP_MyGameInstance_C")
default("modifier", "ALT")
default("keys", { summary = "F2", marker = "F3", ui = "F5", stats = "F6", monitor = "F7", hooks = "F8", nav = "F9" })
default("hookGame", false)
default("navHookPatterns", { "nav", "focus", "hover", "select", "button", "register", "setup" })
default("navHookExclude", { "tick", "^executeubergraph" })
default("animSampleMs", 15)
default("layoutDepth", 7)
default("animSampleSeconds", 3)
default("uiClassPatterns", { "pause", "menu", "escape", "challenge", "quest", "option" })
default("treeMaxDepth", 30)
default("treeMaxLines", 2000)
default("classDumpPatterns", { "pausemenu_mainpage", "pausemenu_challengepage", "mainbutton" })
default("slowTickMs", 30)
default("weaponProps", { "Weapon", "WeaponHolster", "OldWeapon" })
default("uiHookClassExclude", { "settings", "glossary", "debug" })
default("dumpWidgetClass", true)
default("monitorIntervalMs", 2000)
default("autoDumpOnScreen", true)
default("logNewClasses", true)
default("highlightPatterns", { "health", "stamina", "speed", "damage", "revive" })
default("movementProps", { "MaxWalkSpeed", "MaxWalkSpeedCrouched", "JumpZVelocity" })
default("tagReplicated", true)
default("uiHookPatterns", { "bndevt", "click", "open", "close" })
default("gameHookPatterns", { "end", "extract", "success", "complete" })
default("hookExclude", { "^executeubergraph", "^receivetick$", "^userconstructionscript$", "tick" })
default("maxHooks", 150)
default("logHookInstall", false)
default("hookDedupSeconds", 2.0)

---------------------------------------------------------------------------
-- Log (one timestamped file per game launch, in the mod folder)
---------------------------------------------------------------------------
local function modDir()
    local ok, info = pcall(debug.getinfo, modDir, "S")
    if ok and info and type(info.source) == "string" then
        local src = info.source:gsub("^@", "")
        local scripts = src:match("^(.*)[/\\][^/\\]+$")
        if scripts then return scripts:match("^(.*)[/\\][^/\\]+$") or scripts end
    end
    return "."
end

local LOG_PATH = modDir() .. "\\SkillTreeDiag_" .. os.date("%Y%m%d_%H%M%S") .. ".log"
local logFile = io.open(LOG_PATH, "a")

local function log(fmt, ...)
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

---------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------
local function safe(f, ...)
    local ok, r = pcall(f, ...)
    if ok then return r end
    return nil
end

local function valid(o)
    if o == nil or type(o) ~= "userdata" then return false end
    return safe(function() return o:IsValid() end) == true
end

local function fullName(o)  return safe(function() return o:GetFullName() end) or "?" end
local function shortName(o) return safe(function() return o:GetFName():ToString() end) or "?" end
local function classOf(o)   return safe(function() return o:GetClass() end) end
local function className(o) return shortName(classOf(o)) end
local function fieldClassName(p) return safe(function() return p:GetClass():GetFName():ToString() end) or "?" end
local function isDefaultObject(o) return string.find(shortName(o), "Default__", 1, true) ~= nil end
local function objPath(o) return (fullName(o):gsub("^%S+%s+", "")) end
local function addr(o) return safe(function() return o:GetAddress() end) end
local function readProp(o, name) return safe(function() return o[name] end) end
local function isBp(name) return type(name) == "string" and name:sub(-2) == "_C" end
local function objKey(o) return addr(o) or fullName(o) end

local function matchAny(name, patterns)
    local n = string.lower(name or "")
    for _, p in ipairs(patterns or {}) do
        if safe(function() return n:find(p) end) then return true end
    end
    return false
end

local function inList(name, list)
    for _, n in ipairs(list or {}) do if n == name then return true end end
    return false
end

-- Class chain of an object: { {cls=UClass, name="BP_X_C"}, ... } from most derived to UObject
local function classChain(o)
    local out = {}
    local c = classOf(o)
    local guard = 0
    while valid(c) and guard < 40 do
        out[#out + 1] = { cls = c, name = shortName(c) }
        local cur = c
        c = safe(function() return cur:GetSuperStruct() end)
        guard = guard + 1
    end
    return out
end

local function chainNames(o)
    local n = {}
    for _, l in ipairs(classChain(o)) do n[#n + 1] = l.name end
    return n
end

local function chainHas(o, name) return inList(name, chainNames(o)) end

local function fmtNum(v)
    if math.type and math.type(v) == "integer" then return tostring(v) end
    if v == math.floor(v) and math.abs(v) < 1e15 then return string.format("%d", v) end
    return string.format("%.2f", v)
end

local function fmtVec(v)
    local x = safe(function() return v.X end)
    if type(x) ~= "number" then return nil end
    return string.format("(%.0f, %.0f, %.0f)", x, safe(function() return v.Y end) or 0, safe(function() return v.Z end) or 0)
end

local function pawnTag(o)
    if valid(readProp(o, "PlayerState")) and chainHas(o, "Pawn") then return " [PLAYER]" end
    return ""
end

local function fmtValue(v)
    if v == nil then return "nil" end
    local t = type(v)
    if t == "number" then return fmtNum(v) end
    if t == "table" then return fmtVec(v) or tostring(v) end
    if t ~= "userdata" then return tostring(v) end
    local n = safe(function() return v:GetArrayNum() end)
    if type(n) == "number" then return "TArray[" .. n .. "]" end
    local isObj = safe(function() return v.IsValid ~= nil and v.GetFullName ~= nil end)
    if isObj then
        if not valid(v) then return "None" end
        return shortName(v) .. " <" .. className(v) .. ">" .. pawnTag(v)
    end
    local s = safe(function() return v:ToString() end)
    if type(s) == "string" then return '"' .. s .. '"' end
    return fmtVec(v) or tostring(v)
end

local function findAll(cname)
    local out = {}
    for _, a in ipairs(safe(function() return FindAllOf(cname) end) or {}) do
        if valid(a) and not isDefaultObject(a) then out[#out + 1] = a end
    end
    return out
end

local function findFirst(cname)
    for _, a in ipairs(findAll(cname)) do return a end
    return nil
end

-- Host or client? The GameMode only exists on the server (host / solo).
local function authorityLabel()
    if valid(findFirst("GameModeBase")) then return "HOST/SOLO (GameMode present)" end
    return "CLIENT (no GameMode here)"
end

---------------------------------------------------------------------------
-- Class dumps (properties + functions), highlighted names marked "**"
---------------------------------------------------------------------------
local dumped = {}   -- class full name -> true (reset on every scan)

local CPF_NET = 0x20   -- property is replicated
local netApi = nil   -- "has", "get" or false (unavailable), found on the first property
local function netTag(p)
    if not cfg.tagReplicated or netApi == false then return "" end
    if netApi == nil or netApi == "has" then
        local r = safe(function() return p:HasAnyPropertyFlags(CPF_NET) end)
        if type(r) == "boolean" then netApi = "has" return r and " [NET]" or "" end
    end
    if netApi == nil or netApi == "get" then
        local f = safe(function() return p:GetPropertyFlags() end)
        if type(f) == "number" then
            netApi = "get"
            return (math.floor(f / CPF_NET) % 2 == 1) and " [NET]" or ""
        end
    end
    if netApi == nil then
        netApi = false
        log("NOTE: replication flags unavailable in this UE4SS build (use the OnRep_ functions instead)")
    end
    return ""
end

local function propList(cls)
    local out = {}
    safe(function()
        cls:ForEachProperty(function(p)
            out[#out + 1] = { name = shortName(p), type = fieldClassName(p), net = netTag(p) }
        end)
    end)
    return out
end

local function funcParams(f)
    local params = {}
    safe(function()
        f:ForEachProperty(function(p)
            params[#params + 1] = { name = shortName(p), type = fieldClassName(p) }
        end)
    end)
    return params
end

local function isLocalVar(name)
    return name:find("^CallFunc_") or name:find("^K2Node_") or name:find("^Temp_") or name:find("^LocalVar")
end

local function dumpClassLevel(cls, obj, levelName)
    log("    [%s] %s", levelName, fullName(cls))
    for _, p in ipairs(propList(cls)) do
        local mark = matchAny(p.name, cfg.highlightPatterns) and "**" or "  "
        log("    %s prop  %-36s %-20s = %s%s", mark, p.name, p.type, fmtValue(readProp(obj, p.name)), p.net)
    end
    local funcs = {}
    safe(function() cls:ForEachFunction(function(f) funcs[#funcs + 1] = f end) end)
    for _, f in ipairs(funcs) do
        local ps = {}
        for _, p in ipairs(funcParams(f)) do
            if not isLocalVar(p.name) then ps[#ps + 1] = p.name .. ":" .. p.type end
        end
        local fname = shortName(f)
        local mark = matchAny(fname, cfg.highlightPatterns) and "**" or "  "
        log("    %s func  %s(%s)", mark, fname, table.concat(ps, ", "))
    end
end

-- Values only (class already dumped): highlighted properties of this instance
local function dumpLevelValues(cls, obj, levelName)
    local parts = {}
    for _, p in ipairs(propList(cls)) do
        if matchAny(p.name, cfg.highlightPatterns) then
            parts[#parts + 1] = p.name .. "=" .. fmtValue(readProp(obj, p.name))
        end
    end
    log("    [%s] (dumped above) values: %s", levelName, #parts > 0 and table.concat(parts, " | ") or "-")
end

local STOP = { Actor = true, Pawn = true, Character = true, Controller = true, PlayerController = true,
               PlayerState = true, GameModeBase = true, GameStateBase = true, GameInstance = true,
               UserWidget = true, Widget = true, ActorComponent = true, Object = true }

-- Blueprint levels only (until an engine STOP class)
local function dumpObject(obj, label)
    if not valid(obj) then log("  %s: None", label) return end
    local chain = classChain(obj)
    local names = {}
    for _, l in ipairs(chain) do names[#names + 1] = l.name end
    log("  %s %s : %s", label, shortName(obj), table.concat(names, " > "))
    for _, l in ipairs(chain) do
        if STOP[l.name] then break end
        if isBp(l.name) then
            local key = fullName(l.cls)
            if dumped[key] then
                dumpLevelValues(l.cls, obj, l.name)
            else
                dumped[key] = true
                dumpClassLevel(l.cls, obj, l.name)
            end
        end
    end
end

---------------------------------------------------------------------------
-- Widgets
---------------------------------------------------------------------------
local VIS = { [0] = "Visible", [1] = "Collapsed", [2] = "Hidden", [3] = "HitTestInvisible",
              [4] = "SelfHitTestInvisible" }

local function wchildren(wd)
    local out = {}
    local n = safe(function() return wd:GetChildrenCount() end)
    if type(n) == "number" then
        for i = 0, n - 1 do
            local c = safe(function() return wd:GetChildAt(i) end)
            if valid(c) then out[#out + 1] = c end
        end
    else
        -- a UserWidget: its content is the root of its own WidgetTree
        local tree = readProp(wd, "WidgetTree")
        local root = valid(tree) and readProp(tree, "RootWidget") or nil
        if valid(root) then out[1] = root end
    end
    return out
end

local function wtext(wd, cname)
    if not cname:find("Text") then return nil end
    local t = safe(function() return wd:GetText():ToString() end)
    if type(t) == "string" and t ~= "" then return t:gsub("[\r\n]+", " / ") end
    return nil
end

local function wvis(wd)
    local v = safe(function() return wd:GetVisibility() end)
    if type(v) == "number" then return VIS[v] or tostring(v) end
    return "?"
end

local function onScreen(w) return safe(function() return w:IsInViewport() end) == true end

-- One line per widget: name <class> visibility [BUTTON] "text"
local function dumpTree(wd, depth, state)
    if state.lines >= cfg.treeMaxLines then
        if not state.cut then state.cut = true log("    ... (tree cut at %d lines)", cfg.treeMaxLines) end
        return
    end
    if depth > cfg.treeMaxDepth or not valid(wd) then return end
    local cname = className(wd)
    local tags = ""
    if chainHas(wd, "Button") then tags = tags .. " [BUTTON]" end
    if chainHas(wd, "UserWidget") and depth > 0 then tags = tags .. " [USERWIDGET]" end
    local t = wtext(wd, cname)
    local idx = state.idx and ("#" .. state.idx .. " ") or ""
    log("    %s%s%s <%s> %s%s%s", string.rep("  ", depth), idx, shortName(wd), cname, wvis(wd), tags,
        t and (' "' .. t .. '"') or "")
    state.lines = state.lines + 1
    -- v0.2: nested user widgets of interest -> their class is dumped after the tree
    if depth > 0 and matchAny(cname, cfg.classDumpPatterns) and not state.queued[cname] then
        state.queued[cname] = true
        state.classes[#state.classes + 1] = wd
    end
    for i, c in ipairs(wchildren(wd)) do
        state.idx = i - 1   -- index in the parent panel (the order a switcher / box uses)
        dumpTree(c, depth + 1, state)
    end
    state.idx = nil
end

local function dumpBlueprintClasses(w)
    for _, l in ipairs(classChain(w)) do
        if STOP[l.name] then break end
        if isBp(l.name) then
            local key = fullName(l.cls)
            if not dumped[key] then
                dumped[key] = true
                dumpClassLevel(l.cls, w, l.name)
            end
        end
    end
end

local function dumpWidget(w, label)
    log("  %s %s <%s> on screen=%s visibility=%s", label, shortName(w), className(w),
        tostring(onScreen(w)), wvis(w))
    log("    path: %s", objPath(w))
    local state = { lines = 0, classes = {}, queued = {} }
    dumpTree(w, 0, state)
    if cfg.dumpWidgetClass then
        dumpBlueprintClasses(w)
        for _, nested in ipairs(state.classes) do
            log("  -- nested %s <%s>", shortName(nested), className(nested))
            dumpBlueprintClasses(nested)
        end
    end
end

local function allWidgets() return findAll("UserWidget") end

-- Alt+F5
local function scanUI()
    dumped = {}
    log("================ UI SCAN (%s) ================", authorityLabel())
    local widgets = allWidgets()
    local shown, menuClasses, menuOrder = {}, {}, {}
    for _, w in ipairs(widgets) do
        if onScreen(w) then shown[#shown + 1] = w end
        local cn = className(w)
        if matchAny(cn, cfg.uiClassPatterns) then
            if not menuClasses[cn] then
                menuClasses[cn] = { n = 0, shown = 0, path = objPath(classOf(w)) }
                menuOrder[#menuOrder + 1] = cn
            end
            menuClasses[cn].n = menuClasses[cn].n + 1
            if onScreen(w) then menuClasses[cn].shown = menuClasses[cn].shown + 1 end
        end
    end
    log("UserWidgets: %d alive, %d on screen", #widgets, #shown)
    log("-- Menu-like widget classes (alive, even off screen):")
    table.sort(menuOrder)
    for _, cn in ipairs(menuOrder) do
        local m = menuClasses[cn]
        log("  %-44s x%d (on screen %d)  %s", cn, m.n, m.shown, m.path)
    end
    log("-- Widgets on screen (tree):")
    for i, w in ipairs(shown) do dumpWidget(w, "SCREEN #" .. i) end
    log("================ UI SCAN END ================")
end

---------------------------------------------------------------------------
-- Alt+F6 - stats scan
---------------------------------------------------------------------------
local function scanStats()
    dumped = {}
    log("================ STATS SCAN (%s) ================", authorityLabel())
    local players = findAll(cfg.playerBaseClass)
    log("Players: %d", #players)
    local seenStates, seenCtrls = {}, {}
    for i, p in ipairs(players) do
        dumpObject(p, "PLAYER #" .. i)
        local mv = readProp(p, "CharacterMovement")
        if valid(mv) then
            local parts = {}
            for _, n in ipairs(cfg.movementProps) do parts[#parts + 1] = n .. "=" .. fmtValue(readProp(mv, n)) end
            log("    movement <%s>: %s", className(mv), table.concat(parts, " | "))
        end
        -- v0.2: weapons (damage values)
        local seenW = {}
        for _, wp in ipairs(cfg.weaponProps) do
            local wo = readProp(p, wp)
            if valid(wo) and not seenW[objKey(wo)] then
                seenW[objKey(wo)] = true
                dumpObject(wo, "  WEAPON (" .. wp .. ")")
            end
        end
        local ps = readProp(p, "PlayerState")
        if valid(ps) and not seenStates[objKey(ps)] then
            seenStates[objKey(ps)] = true
            log("    player name: %s", fmtValue(safe(function() return ps:GetPlayerName() end)))
            dumpObject(ps, "  PLAYERSTATE")
        end
        local ctrl = readProp(p, "Controller")
        if valid(ctrl) and not seenCtrls[objKey(ctrl)] then
            seenCtrls[objKey(ctrl)] = true
            dumpObject(ctrl, "  CONTROLLER")
        end
    end
    -- the local controller even without a pawn (lobby, spectator)
    for _, c in ipairs(findAll("PlayerController")) do
        if not seenCtrls[objKey(c)] then
            seenCtrls[objKey(c)] = true
            dumpObject(c, "CONTROLLER (no pawn)")
        end
    end
    dumpObject(findFirst("GameModeBase"), "GAMEMODE")
    dumpObject(findFirst("GameStateBase"), "GAMESTATE")
    dumpObject(findFirst(cfg.gameInstanceClass) or findFirst("GameInstance"), "GAMEINSTANCE")
    log("================ STATS SCAN END ================")
end

---------------------------------------------------------------------------
-- Alt+F7 - monitor: widgets entering / leaving the screen
---------------------------------------------------------------------------
local monitor = { on = false, gen = 0, busy = false, shown = {}, ticks = 0 }
local classesSeen, classOrder = {}, {}
local autoDumped = {}

local function monitorTick()
    local t0 = os.clock()
    monitor.ticks = monitor.ticks + 1
    local now = {}
    for _, w in ipairs(allWidgets()) do
        local cn = className(w)
        if not classesSeen[cn] then
            classesSeen[cn] = true
            classOrder[#classOrder + 1] = cn
            if cfg.logNewClasses and monitor.ticks > 1 then
                log("NEW CLASS   %s%s", cn, matchAny(cn, cfg.uiClassPatterns) and "  ** menu-like" or "")
            end
        end
        if onScreen(w) then
            local k = objKey(w)
            now[k] = { name = shortName(w), cls = cn, w = w }
            if not monitor.shown[k] and monitor.ticks > 1 then
                log("SCREEN IN   %s <%s>", shortName(w), cn)
                if cfg.autoDumpOnScreen and not autoDumped[cn] then
                    autoDumped[cn] = true
                    dumpWidget(w, "AUTO DUMP")
                end
            end
        end
    end
    for k, v in pairs(monitor.shown) do
        if not now[k] then log("SCREEN OUT  %s <%s>", v.name, v.cls) end
    end
    monitor.shown = now
    local dt = (os.clock() - t0) * 1000
    if dt > cfg.slowTickMs then log("SLOW monitor tick: %.0f ms", dt) end
end

local function toggleMonitor()
    monitor.on = not monitor.on
    monitor.gen = monitor.gen + 1
    if not monitor.on then log("MONITOR: OFF (%d ticks)", monitor.ticks) return end
    monitor.shown, monitor.ticks = {}, 0
    log("MONITOR: ON (%d ms) - widgets already on screen are not logged, only changes", cfg.monitorIntervalMs)
    local myGen = monitor.gen
    LoopAsync(cfg.monitorIntervalMs, function()
        if not monitor.on or monitor.gen ~= myGen then return true end
        if not monitor.busy then
            monitor.busy = true
            ExecuteInGameThread(function()
                local ok, err = pcall(monitorTick)
                if not ok then log("MONITOR error: %s", tostring(err)) end
                monitor.busy = false
            end)
        end
        return false
    end)
end

---------------------------------------------------------------------------
-- Alt+F8 - hooks (log only). OFF really unregisters every hook.
---------------------------------------------------------------------------
local hooks = { on = false, list = {}, paths = {}, counts = {}, lastLine = {} }
local SIMPLE = { BoolProperty = true, ByteProperty = true, EnumProperty = true, IntProperty = true,
                 Int64Property = true, FloatProperty = true, DoubleProperty = true, NameProperty = true,
                 StrProperty = true, TextProperty = true, ObjectProperty = true, ClassProperty = true }

local function fmtArgs(spec, args)
    local out = {}
    for i = 1, #args do
        local p = spec.params[i]
        local name = p and p.name or ("arg" .. i)
        if p and SIMPLE[p.type] then
            out[#out + 1] = name .. "=" .. fmtValue(safe(function() return args[i]:get() end))
        else
            out[#out + 1] = name .. "=<" .. (p and p.type or "?") .. ">"
        end
    end
    return table.concat(out, ", ")
end

local function onCall(spec, ctx, args)
    hooks.counts[spec.label] = (hooks.counts[spec.label] or 0) + 1
    if not hooks.on then return end
    local self = safe(function() return ctx:get() end)
    local who = valid(self) and (shortName(self) .. pawnTag(self)) or "?"
    local line = spec.label .. "(" .. fmtArgs(spec, args) .. ")"
    local key = who .. "|" .. spec.label
    local now = os.clock()
    local prev = hooks.lastLine[key]
    if prev and prev.line == line and (now - prev.t) < cfg.hookDedupSeconds then return end
    hooks.lastLine[key] = { line = line, t = now }
    log("CALL     %-30s %s", who, line)
end

local function hookFunction(path, label, params)
    if hooks.paths[path] then return end
    if #hooks.list >= cfg.maxHooks then return end
    hooks.paths[path] = true
    local spec = { label = label, params = params }
    local ok, pre, post = pcall(RegisterHook, path, function(ctx, ...)
        local args = { ... }
        local ok2, e2 = pcall(onCall, spec, ctx, args)
        if not ok2 then log("HOOK error %s: %s", label, tostring(e2)) end
    end)
    if ok then
        hooks.list[#hooks.list + 1] = { path = path, pre = pre, post = post }
        if cfg.logHookInstall then log("HOOK +  %s", path) end
    else
        log("HOOK x  %s : %s", path, tostring(pre))
    end
end

local function paramsOf(f)
    local ps = {}
    for _, p in ipairs(funcParams(f)) do
        if isLocalVar(p.name) then break end
        ps[#ps + 1] = p
    end
    return ps
end

local hookedClasses = {}
local function hookBlueprintFunctions(obj, patterns)
    if not valid(obj) then return end
    for _, l in ipairs(classChain(obj)) do
        if STOP[l.name] then break end
        if isBp(l.name) and not hookedClasses[l.name] then
            hookedClasses[l.name] = true
            local clsPath = objPath(l.cls)
            local funcs = {}
            safe(function() l.cls:ForEachFunction(function(f) funcs[#funcs + 1] = f end) end)
            for _, f in ipairs(funcs) do
                local fname = shortName(f)
                if matchAny(fname, patterns) and not matchAny(fname, cfg.hookExclude) then
                    hookFunction(clsPath .. ":" .. fname, l.name .. ":" .. fname, paramsOf(f))
                end
            end
        end
    end
end

local function registerHooks()
    hookedClasses = {}
    -- v0.3: gamepad navigation of the open Escape menu first
    local menu = openMenu()
    if menu then
        local saved = cfg.hookExclude
        cfg.hookExclude = cfg.navHookExclude
        hookBlueprintFunctions(readProp(menu, "widgetInteractor"), cfg.navHookPatterns)
        hookBlueprintFunctions(menu, cfg.navHookPatterns)
        hookBlueprintFunctions(readProp(menu, "WBP_PauseMenu_MainPage"), cfg.navHookPatterns)
        cfg.hookExclude = saved
    else
        log("HOOKS: no Escape menu on screen - open it first for the navigation hooks")
    end
    local nNav = #hooks.list
    if not cfg.hookGame then
        log("HOOKS installed: %d (navigation; game hooks off)", nNav)
        return
    end
    -- v0.2: mission flow and stats FIRST (in v0.1 the menus used up every hook)
    hookBlueprintFunctions(findFirst("GameStateBase"), cfg.gameHookPatterns)
    hookBlueprintFunctions(findFirst("GameModeBase"), cfg.gameHookPatterns)
    for _, c in ipairs(findAll("PlayerController")) do hookBlueprintFunctions(c, cfg.gameHookPatterns) end
    for _, p in ipairs(findAll(cfg.playerBaseClass)) do hookBlueprintFunctions(p, cfg.gameHookPatterns) end
    hookBlueprintFunctions(findFirst(cfg.gameInstanceClass), cfg.gameHookPatterns)
    local nGame = #hooks.list
    -- then the menu-like widgets (pause menu, challenges page...): button clicks
    for _, w in ipairs(allWidgets()) do
        local cn = className(w)
        if matchAny(cn, cfg.uiClassPatterns) and not matchAny(cn, cfg.uiHookClassExclude) then
            hookBlueprintFunctions(w, cfg.uiHookPatterns)
        end
    end
    log("HOOKS installed: %d (game %d, menus %d, max %d)", #hooks.list, nGame, #hooks.list - nGame, cfg.maxHooks)
end

local function unregisterHooks()
    local n = 0
    for _, h in ipairs(hooks.list) do
        local ok = pcall(UnregisterHook, h.path, h.pre, h.post)
        if ok then n = n + 1 else log("UNHOOK x  %s", h.path) end
    end
    log("HOOKS removed: %d / %d", n, #hooks.list)
    hooks.list, hooks.paths = {}, {}
end

local function toggleHooks()
    hooks.on = not hooks.on
    hooks.lastLine = {}
    if hooks.on then
        registerHooks()
        log("HOOKS: ON - turn them OFF (%s+%s) before leaving the mission", cfg.modifier or "", cfg.keys.hooks)
    else
        unregisterHooks()
        log("HOOKS: OFF")
    end
end

---------------------------------------------------------------------------
-- Alt+F9 - gamepad navigation dump (v0.3)
---------------------------------------------------------------------------
function openMenu()
    for _, m in ipairs(findAll("WBP_MainPauseMenuUserWidget_C")) do
        if onScreen(m) then return m end
    end
    return nil
end

-- object arrays listed element by element
local function listArray(label, arr)
    local names = {}
    safe(function()
        arr:ForEach(function(i, e)
            if #names < 60 then
                local v = safe(function() return e:get() end)
                names[#names + 1] = fmtValue(v)
            end
        end)
    end)
    log("    %s (%d): %s", label, #names, #names > 0 and table.concat(names, " | ") or "-")
end

local function dumpArrays(obj, label)
    for _, l in ipairs(classChain(obj)) do
        if STOP[l.name] then break end
        for _, p in ipairs(propList(l.cls)) do
            if p.type == "ArrayProperty" or p.type == "MapProperty" or p.type == "SetProperty" then
                local v = readProp(obj, p.name)
                if v ~= nil then listArray(label .. "." .. p.name, v) end
            end
        end
    end
end

-- every property of the first (most derived) class level, for two objects side by side
local function compare(a, b, la, lb)
    local cls = classOf(a)
    if not valid(cls) then return end
    log("  -- %s vs %s (%s)", la, lb, shortName(cls))
    local seen = 0
    local c = cls
    while valid(c) and seen < 4 do
        local cn = shortName(c)
        if cn == "Widget" or cn == "Visual" or cn == "Object" then break end
        for _, p in ipairs(propList(c)) do
            local va, vb = fmtValue(readProp(a, p.name)), valid(b) and fmtValue(readProp(b, p.name)) or "-"
            log("    %s %-32s %-20s %s | %s", va == vb and "  " or "!=", p.name, p.type, va, vb)
        end
        c = safe(function() return c:GetSuperStruct() end)
        seen = seen + 1
    end
end

local function navDump()
    dumped = {}
    local menu = openMenu()
    log("================ NAV DUMP ================")
    if not menu then log("No Escape menu on screen: open it (and the SKILLS page if you want it too) first") return end
    log("menu %s", shortName(menu))
    listArray("menu.registeredDynWidgets", readProp(menu, "registeredDynWidgets"))
    local page = readProp(menu, "WBP_PauseMenu_MainPage")
    local inter = readProp(menu, "widgetInteractor")
    dumpObject(inter, "INTERACTOR")
    if valid(inter) then dumpArrays(inter, "interactor") end
    if valid(page) then dumpArrays(page, "mainpage") end
    dumpArrays(menu, "menu")
    -- the CHALLENGES button and ours (the button right under it in the list)
    local chall = valid(page) and readProp(page, "WBP_MainButtonChallenges") or nil
    local ours = nil
    if valid(chall) then
        local gloss = readProp(page, "WBP_MainButtonGlossary")
        local vb = valid(gloss) and safe(function() return gloss:GetParent():GetParent() end) or nil
        for _, row in ipairs(valid(vb) and wchildren(vb) or {}) do
            for _, k in ipairs(wchildren(row)) do
                local t = safe(function() return k.TxtMain:GetText():ToString() end)
                if t == "Compétences" or t == "Skills" then ours = k end
            end
        end
    end
    log("CHALLENGES button: %s | SKILLS button: %s", fmtValue(chall), fmtValue(ours))
    if valid(chall) then
        compare(chall, ours, "CHALLENGES", "SKILLS")
        compare(readProp(chall, "WanaCross_Button"), valid(ours) and readProp(ours, "WanaCross_Button") or nil,
            "CHALLENGES.WanaCross_Button", "SKILLS.WanaCross_Button")
        local wb = readProp(chall, "WanaCross_Button")
        if valid(wb) then
            local cls = classOf(wb)
            if valid(cls) and not dumped[fullName(cls)] then
                dumped[fullName(cls)] = true
                dumpClassLevel(cls, wb, shortName(cls))
            end
        end
    end
    log("================ NAV DUMP END ================")
end

---------------------------------------------------------------------------
-- Alt+F1 - page animation spy (v0.4)
---------------------------------------------------------------------------
local anim = { on = false, hooks = {}, last = {}, t0 = nil, lastSwitch = 0, gen = 0, busy = false }

local function animLength(a)
    local s = safe(function() return a:GetStartTime() end)
    local e = safe(function() return a:GetEndTime() end)
    if type(s) == "number" and type(e) == "number" then return string.format("%.2f s (%.2f -> %.2f)", e - s, s, e) end
    return "length ?"
end

-- WidgetAnimation properties of a user widget (all its Blueprint levels)
local function listAnims(w, label)
    for _, l in ipairs(classChain(w)) do
        if STOP[l.name] then break end
        for _, p in ipairs(propList(l.cls)) do
            if p.type == "ObjectProperty" then
                local v = readProp(w, p.name)
                if valid(v) and className(v) == "WidgetAnimation" then
                    log("    %s.%s : %s", label, p.name, animLength(v))
                end
            end
        end
    end
end

local function fmtTransform(w)
    local rt = readProp(w, "RenderTransform")
    local f = function(x) return type(x) == "number" and string.format("%.1f", x) or "?" end
    local tx = safe(function() return rt.Translation.X end)
    local ty = safe(function() return rt.Translation.Y end)
    local sx = safe(function() return rt.Scale.X end)
    local sy = safe(function() return rt.Scale.Y end)
    local an = safe(function() return rt.Angle end)
    local op = safe(function() return w:GetRenderOpacity() end) or readProp(w, "RenderOpacity")
    local co = readProp(w, "ColorAndOpacity")
    local ca = safe(function() return co.A end)
    return string.format("op=%s tr=(%s,%s) sc=(%s,%s) ang=%s vis=%s%s", f(op), f(tx), f(ty), f(sx), f(sy), f(an),
        wvis(w), type(ca) == "number" and (" colA=" .. f(ca)) or "")
end

local function sampleTargets()
    local menu = openMenu()
    if not menu then return {} end
    local out = {}
    local sw = readProp(menu, "WanaCross_WidgetSwitcher")
    if valid(sw) then
        out[#out + 1] = { w = sw, label = "switcher" }
        for i, page in ipairs(wchildren(sw)) do
            local pl = "page" .. (i - 1) .. ":" .. shortName(page)
            out[#out + 1] = { w = page, label = pl }
            for j, c in ipairs(wchildren(page)) do
                out[#out + 1] = { w = c, label = pl .. "/" .. shortName(c) }
                for k, cc in ipairs(wchildren(c)) do
                    if k <= 3 then out[#out + 1] = { w = cc, label = pl .. "/" .. shortName(c) .. "/" .. shortName(cc) } end
                end
            end
        end
    end
    return out
end

local function animSample()
    local now = os.clock()
    if now - anim.lastSwitch > cfg.animSampleSeconds then return end
    for _, t in ipairs(sampleTargets()) do
        local s = fmtTransform(t.w)
        if anim.last[t.label] ~= s then
            anim.last[t.label] = s
            log("ANIM %6.0f ms  %-60s %s", (now - (anim.t0 or now)) * 1000, t.label, s)
        end
    end
end

local function animHook(path, label)
    local ok, pre, post = pcall(RegisterHook, path, function(ctx, ...)
        local args = { ... }
        local parts = {}
        for i = 1, #args do
            local v = safe(function() return args[i]:get() end)
            local s = fmtValue(v)
            if valid(v) and className(v) == "WidgetAnimation" then s = s .. " [" .. animLength(v) .. "]" end
            parts[#parts + 1] = s
        end
        local now = os.clock()
        if now - anim.lastSwitch > cfg.animSampleSeconds then anim.t0 = now anim.last = {} end
        anim.lastSwitch = now
        log("ANIM %6.0f ms  CALL %s(%s)", (now - anim.t0) * 1000, label, table.concat(parts, ", "))
    end)
    if ok then anim.hooks[#anim.hooks + 1] = { path = path, pre = pre, post = post }
    else log("ANIM hook x %s: %s", path, tostring(pre)) end
end

local function toggleAnim()
    anim.on = not anim.on
    anim.gen = anim.gen + 1
    if not anim.on then
        for _, h in ipairs(anim.hooks) do pcall(UnregisterHook, h.path, h.pre, h.post) end
        anim.hooks = {}
        log("ANIM SPY: OFF")
        return
    end
    local menu = openMenu()
    if not menu then log("ANIM SPY: open the Escape menu first") anim.on = false return end
    log("================ ANIM SPY ON ================")
    log("  menu interDelay = %s", fmtValue(readProp(menu, "interDelay")))
    listAnims(menu, "menu")
    local sw = readProp(menu, "WanaCross_WidgetSwitcher")
    for i, page in ipairs(valid(sw) and wchildren(sw) or {}) do listAnims(page, "page" .. (i - 1) .. ":" .. shortName(page)) end
    -- the page switch of the menu and the pages' animation info
    local seen = {}
    for _, l in ipairs(classChain(menu)) do
        if STOP[l.name] then break end
        local funcs = {}
        safe(function() l.cls:ForEachFunction(function(f) funcs[#funcs + 1] = shortName(f) end) end)
        for _, fn in ipairs(funcs) do
            local low = fn:lower()
            if (low:find("switchpage") or low:find("launchswitch") or low:find("breadcrumb")) and not seen[fn] then
                seen[fn] = true
                animHook(objPath(l.cls) .. ":" .. fn, l.name .. ":" .. fn)
            end
        end
    end
    for i, page in ipairs(valid(sw) and wchildren(sw) or {}) do
        for _, l in ipairs(classChain(page)) do
            if STOP[l.name] then break end
            local funcs = {}
            safe(function() l.cls:ForEachFunction(function(f) funcs[#funcs + 1] = shortName(f) end) end)
            for _, fn in ipairs(funcs) do
                local low = fn:lower()
                local key = l.name .. ":" .. fn
                if (low:find("getaniminfo") or low:find("activate") or low:find("fade")) and not seen[key]
                    and not low:find("ubergraph") then
                    seen[key] = true
                    animHook(objPath(l.cls) .. ":" .. fn, key)
                end
            end
        end
    end
    log("ANIM SPY: %d hooks - now open a page of the menu (Challenges, Tutorials...) and come back", #anim.hooks)
    local myGen = anim.gen
    LoopAsync(cfg.animSampleMs, function()
        if not anim.on or anim.gen ~= myGen then return true end
        if not anim.busy and os.clock() - anim.lastSwitch <= cfg.animSampleSeconds then
            anim.busy = true
            ExecuteInGameThread(function()
                local ok, err = pcall(animSample)
                if not ok then log("ANIM sample error: %s", tostring(err)) end
                anim.busy = false
            end)
        end
        return false
    end)
end

---------------------------------------------------------------------------
-- Alt+F12 - layout dump (v0.5)
---------------------------------------------------------------------------
local function n1(x) return type(x) == "number" and string.format("%.1f", x) or "?" end
local function v2(v) return v and ("(" .. n1(safe(function() return v.X end)) .. ", " .. n1(safe(function() return v.Y end)) .. ")") or "?" end
local function margin(m)
    if not m then return "?" end
    return string.format("L%s T%s R%s B%s", n1(safe(function() return m.Left end)), n1(safe(function() return m.Top end)),
        n1(safe(function() return m.Right end)), n1(safe(function() return m.Bottom end)))
end

local SBL, WLL
local function libs()
    SBL = SBL or safe(function() return StaticFindObject("/Script/UMG.Default__SlateBlueprintLibrary") end)
    WLL = WLL or safe(function() return StaticFindObject("/Script/UMG.Default__WidgetLayoutLibrary") end)
end

-- real size and top-left on screen (slate units of the widget, then absolute pixels)
local function geometry(w)
    local g = safe(function() return w:GetCachedGeometry() end)
    if not g or not valid(SBL) then return "geo ?" end
    local ls = safe(function() return SBL:GetLocalSize(g) end)
    local as = safe(function() return SBL:GetAbsoluteSize(g) end)
    local tl = safe(function() return SBL:LocalToAbsolute(g, { X = 0.0, Y = 0.0 }) end)
    return string.format("size %s px %s at %s", v2(ls), v2(as), v2(tl))
end

local function slotInfo(w)
    local s = readProp(w, "Slot")
    if not valid(s) then return "" end
    local cn = className(s)
    if cn == "CanvasPanelSlot" then
        local a = safe(function() return s:GetAnchors() end)
        local o = safe(function() return s:GetOffsets() end)
        local al = safe(function() return s:GetAlignment() end)
        local auto = safe(function() return s:GetAutoSize() end)
        return string.format(" | canvas anchors min%s max%s offsets %s align%s auto=%s",
            v2(safe(function() return a.Minimum end)), v2(safe(function() return a.Maximum end)), margin(o), v2(al), tostring(auto))
    end
    local parts = { " | " .. cn:gsub("Slot$", "") }
    local p = readProp(s, "Padding")
    if p then parts[#parts + 1] = "pad " .. margin(p) end
    local h, v = readProp(s, "HorizontalAlignment"), readProp(s, "VerticalAlignment")
    if h ~= nil or v ~= nil then parts[#parts + 1] = "h" .. tostring(h) .. " v" .. tostring(v) end
    local z = readProp(s, "Size")
    local rule = z and safe(function() return z.SizeRule end)
    if rule ~= nil then parts[#parts + 1] = "size " .. tostring(rule) .. ":" .. n1(safe(function() return z.Value end)) end
    return table.concat(parts, " ")
end

local function extraInfo(w, cn)
    local parts = {}
    if cn:find("Text") then
        local sz = safe(function() return w.Font.Size end)
        if sz then parts[#parts + 1] = "font " .. n1(sz) end
        local t = wtext(w, cn)
        if t then parts[#parts + 1] = '"' .. t:sub(1, 40) .. '"' end
    elseif cn == "SizeBox" then
        for _, n in ipairs({ "WidthOverride", "HeightOverride", "MinDesiredWidth", "MaxDesiredWidth" }) do
            if readProp(w, "bOverride_" .. n) == true then parts[#parts + 1] = n .. "=" .. n1(readProp(w, n)) end
        end
    elseif cn == "ScaleBox" then
        parts[#parts + 1] = "stretch=" .. tostring(readProp(w, "Stretch")) .. " userScale=" .. n1(readProp(w, "UserSpecifiedScale"))
    end
    local ds = safe(function() return w:GetDesiredSize() end)
    if ds then parts[#parts + 1] = "desired " .. v2(ds) end
    return #parts > 0 and (" | " .. table.concat(parts, " ")) or ""
end

local function layoutTree(w, depth, prefix, state)
    if depth > cfg.layoutDepth or not valid(w) or state.n > 900 then return end
    local cn = className(w)
    local vis = wvis(w)
    if vis == "Collapsed" then return end
    state.n = state.n + 1
    log("LAYOUT %s%s <%s> %s%s%s", string.rep("  ", depth), shortName(w), cn, geometry(w), slotInfo(w), extraInfo(w, cn))
    for _, c in ipairs(wchildren(w)) do layoutTree(c, depth + 1, prefix, state) end
end

local function layoutDump()
    libs()
    local menu = openMenu()
    log("================ LAYOUT DUMP ================")
    if not menu then log("No Escape menu on screen: open the page to measure first") return end
    if valid(WLL) then
        log("viewport size %s  scale (DPI) %s", v2(safe(function() return WLL:GetViewportSize(menu) end)),
            n1(safe(function() return WLL:GetViewportScale(menu) end)))
    end
    log("menu: %s", geometry(menu))
    local sw = readProp(menu, "WanaCross_WidgetSwitcher")
    local idx = valid(sw) and safe(function() return sw:GetActiveWidgetIndex() end) or nil
    local active = valid(sw) and safe(function() return sw:GetActiveWidget() end) or nil
    log("switcher active page %s: %s | switcher %s%s", tostring(idx), fmtValue(active), wvis(sw), slotInfo(sw))
    -- the overlay that holds the pages (and the Skills page of SkillTree, if open)
    local ov = valid(sw) and safe(function() return sw:GetParent() end) or nil
    if valid(ov) then log("pages overlay <%s> %s%s", className(ov), geometry(ov), slotInfo(ov)) end
    if wvis(sw) ~= "Collapsed" and valid(active) then
        log("---- game page on screen: %s", shortName(active))
        layoutTree(active, 0, "", { n = 0 })
    end
    for _, c in ipairs(valid(ov) and wchildren(ov) or {}) do
        if addr(c) ~= addr(sw) and wvis(c) ~= "Collapsed" then
            log("---- other page in the overlay (SkillTree): %s", shortName(c))
            layoutTree(c, 0, "", { n = 0 })
        end
    end
    log("================ LAYOUT DUMP END ================")
end

---------------------------------------------------------------------------
-- Alt+F2 summary / Alt+F3 marker
---------------------------------------------------------------------------
local function summary()
    local rows = {}
    for name, n in pairs(hooks.counts) do rows[#rows + 1] = { name = name, n = n } end
    table.sort(rows, function(x, y) return x.n > y.n end)
    log("-------- CALL SUMMARY (%d functions) --------", #rows)
    for _, r in ipairs(rows) do log("  %10d  %s", r.n, r.name) end
    table.sort(classOrder)
    log("  widget classes seen by the monitor (%d): %s", #classOrder,
        #classOrder > 0 and table.concat(classOrder, ", ") or "-")
    log("---------------------------------------------")
end

local markerN = 0
local function marker()
    markerN = markerN + 1
    log("######## MARKER %d ########", markerN)
end

---------------------------------------------------------------------------
-- Keys
---------------------------------------------------------------------------
local function bind(keyName, fn, label)
    local k = Key and Key[keyName]
    if not k then log("Unknown key '%s' for %s", tostring(keyName), label) return end
    local cb = function()
        ExecuteInGameThread(function()
            local ok, err = pcall(fn)
            if not ok then log("ERROR %s: %s", label, tostring(err)) end
        end)
    end
    local mod = cfg.modifier and ModifierKey and ModifierKey[cfg.modifier]
    local ok, err
    if mod then ok, err = pcall(RegisterKeyBind, k, { mod }, cb)
    else ok, err = pcall(RegisterKeyBind, k, cb) end
    if not ok then log("Could not bind %s: %s", label, tostring(err)) end
end

local prefix = cfg.modifier and (cfg.modifier .. "+") or ""
log("%s v%s loaded (READ-ONLY). Log: %s", MOD, VERSION, LOG_PATH)
log("Keys: %s%s UI scan | %s%s stats | %s%s monitor | %s%s hooks | %s%s nav | %s%s anim | %s%s marker | %s%s summary",
    prefix, cfg.keys.ui, prefix, cfg.keys.stats, prefix, cfg.keys.monitor, prefix, cfg.keys.hooks,
    prefix, cfg.keys.nav, prefix, cfg.keys.anim or "F1", prefix, cfg.keys.marker, prefix, cfg.keys.summary)
log("v0.5: %s%s layout dump of the page on screen", prefix, cfg.keys.layout or "F12")

bind(cfg.keys.ui, scanUI, "UI scan")
bind(cfg.keys.stats, scanStats, "stats scan")
bind(cfg.keys.monitor, toggleMonitor, "monitor")
bind(cfg.keys.hooks, toggleHooks, "hooks")
bind(cfg.keys.nav, navDump, "nav dump")
bind(cfg.keys.anim or "F1", toggleAnim, "anim spy")
bind(cfg.keys.layout or "F12", layoutDump, "layout dump")
bind(cfg.keys.marker, marker, "marker")
bind(cfg.keys.summary, summary, "summary")
