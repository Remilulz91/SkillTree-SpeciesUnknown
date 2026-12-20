-- SkillTree / progress.lua - points, purchases, respec and the skills.txt save (v0.3).
--
-- Points: 1 per successful mission, MAX_POINTS at most. The mission end is the game state's
-- FinishGame(Multi)(ShouldFade, AccomplishedType, MonsterType) (SkillTreeDiag v0.2): a success
-- has AccomplishedType = 0; a death / game over does not call it at all. It is a multicast: only
-- the host counts it, once per game state (a mission).
--
-- Purchases: in the lobby only (the player's pawn is BP_Character_Lobby_C there, BP_Character_C
-- in a mission), by the host only (local controller HasAuthority, like AlliedDefense 1.4.1's
-- Board: in another player's lobby the tree is read-only). A skill costs 1 point + U.Credits
-- (PRICES by rank). The money is taken through the game's own AddAndSave_MoneyMonunt(-price) on
-- the game instance and the wallet is read back (progressSaveInstance.moneyAmount): if it did
-- not go down by the price, the purchase is refused - a skill is never given for free.
--
-- Respec (lobby, host): every skill is given back as points, the U.Credits are not refunded.
--
-- Saved in skills.txt next to the mod (never in the game's save): removing the mod leaves the
-- save untouched (spent U.Credits are not refunded).

if not cfg.enabled then return end

PROGRESS_PATH = modDir() .. "\\skills.txt"
PROG = { hooked = false, counted = {}, gsPath = nil }

TEXT.bought    = { "Paid: %s U.Credits.", "Payé : %s U.Crédits." }
TEXT.noMoney   = { "Not enough U.Credits: %s missing.", "Pas assez de U.Crédits : il en manque %s." }
TEXT.payFailed = { "The U.Credits could not be taken: nothing bought (see SkillTree.log).",
                   "Les U.Crédits n'ont pas pu être retirés : rien n'a été acheté (voir SkillTree.log)." }
TEXT.notLobby  = { "Skills are unlocked in the lobby, aboard the ship.",
                   "Les compétences se débloquent au lobby, à bord du vaisseau." }
TEXT.notHost   = { "Another player's game: the host's tree applies. Yours is kept for the games you host.",
                   "Partie d'un autre joueur : c'est l'arbre de l'hôte qui s'applique. Le vôtre est conservé pour vos parties." }
TEXT.respec    = { "Reset points", "Redistribuer" }
TEXT.respecAsk = { "Click again to reset: every skill is given back as points, the U.Credits are not refunded.",
                   "Cliquez à nouveau pour redistribuer : chaque compétence redevient un point, les U.Crédits ne sont pas rendus." }
TEXT.respecDone = { "Points reset: %d point(s) to spend again.", "Points redistribués : %d point(s) à dépenser à nouveau." }
TEXT.respecNone = { "Nothing to reset.", "Rien à redistribuer." }

---------------------------------------------------------------------------
-- skills.txt
---------------------------------------------------------------------------
function loadProgress()
    SK.earned, SK.owned = 0, {}
    if cfg.resetSkills then
        saveProgress()
        log("PROGRESS: reset (resetSkills = true in config.lua)")
        return
    end
    local f = io.open(PROGRESS_PATH, "r")
    if f then
        for line in f:lines() do
            local k, v = line:match("^%s*([%w_]+)%s*=%s*(.-)%s*$")
            if k == "earned" then SK.earned = math.max(0, math.min(MAX_POINTS, tonumber(v) or 0))
            elseif k == "owned" then
                for key in v:gmatch("[%w_]+") do if SKILL_BY_KEY[key] then SK.owned[key] = true end end
            end
        end
        f:close()
    end
    -- a broken file can never give more skills than points
    local _, used = pointsLeft()
    if used > totalPoints() then
        log("PROGRESS: %d skills for %d points in skills.txt: skills reset", used, SK.earned)
        SK.owned = {}
        saveProgress()
    end
    local _, u2 = pointsLeft()
    log("PROGRESS: %d point(s) earned, %d skill(s) unlocked%s", SK.earned, u2,
        (cfg.testPoints or 0) > 0 and string.format(" (+%d test points, config.lua)", cfg.testPoints) or "")
end

function saveProgress()
    local f = io.open(PROGRESS_PATH, "w")
    if not f then logOnce("nosave", "PROGRESS: could not write %s", PROGRESS_PATH) return false end
    local owned = {}
    for _, b in ipairs(BRANCHES) do
        for _, s in ipairs(b.skills) do if SK.owned[s.key] then owned[#owned + 1] = s.key end end
    end
    f:write("-- SkillTree progress (points earned on successful missions, skills unlocked).\n")
    f:write("-- Written by the mod: edit only to test. Removing this file starts the tree again.\n")
    f:write("earned=", tostring(SK.earned), "\n")
    f:write("owned=", table.concat(owned, ","), "\n")
    f:close()
    return true
end

---------------------------------------------------------------------------
-- Context: host? lobby? wallet
---------------------------------------------------------------------------
function ownerOf(page)
    local pc = safe(function() return page:GetOwningPlayer() end)
    return valid(pc) and pc or localController()
end

function isHost(page)
    local pc = ownerOf(page)
    return valid(pc) and safe(function() return pc:HasAuthority() end) ~= false
end

function inLobby(page)
    local pc = ownerOf(page)
    local pawn = valid(pc) and safe(function() return pc:K2_GetPawn() end) or nil
    if not valid(pawn) then return false end
    local c = safe(function() return pawn:GetClass() end)
    local guard = 0
    while valid(c) and guard < 10 do
        if shortName(c) == "BP_Character_Lobby_C" then return true end
        local cur = c
        c = safe(function() return cur:GetSuperStruct() end)
        guard = guard + 1
    end
    return false
end

function gameInstance(page)
    local gs = safe(function() return StaticFindObject("/Script/Engine.Default__GameplayStatics") end)
    local gi = valid(gs) and safe(function() return gs:GetGameInstance(page) end) or nil
    if valid(gi) then return gi end
    gi = safe(function() return FindFirstOf("BP_MyGameInstance_C") end)
    return valid(gi) and gi or nil
end

function walletOf(page)
    local gi = gameInstance(page)
    local save = valid(gi) and readProp(gi, "progressSaveInstance") or nil
    local m = valid(save) and readProp(save, "moneyAmount") or nil
    return type(m) == "number" and m or nil, gi
end

-- the menu's wallet text ("2526779 $"), updated if the game did not do it
function refreshWalletText(page, before, after)
    local menu = menuOf(page)
    local w = menu and readProp(menu, "WBP_WalletOverlay") or nil
    local t = valid(w) and readProp(w, "money_value") or nil
    local cur = valid(t) and textOf(t) or nil
    if cur and before and after and cur:find(tostring(before), 1, true) then
        setText(t, (cur:gsub(tostring(before), tostring(after), 1)))
    end
end

-- takes `price` U.Credits; true only when the wallet really went down by it
function payCredits(page, price)
    local before, gi = walletOf(page)
    if not before or not valid(gi) then log("BUY: wallet not found") return false end
    if before < price then return false, before end
    pcall(function() gi:AddAndSave_MoneyMonunt(-price) end)
    local after = walletOf(page)
    if after == before - price then
        refreshWalletText(page, before, after)
        log("BUY: %d U.Credits taken (%d -> %d)", price, before, after)
        return true, before
    end
    log("BUY: AddAndSave_MoneyMonunt(-%d) left the wallet at %s (was %d): purchase refused", price, tostring(after), before)
    return false, before
end

---------------------------------------------------------------------------
-- Points: successful mission
---------------------------------------------------------------------------
---------------------------------------------------------------------------
-- End-of-mission dump (v0.3.2, missionDump): the values of the game's own Blueprint classes
-- (game state, game mode), at the end and 3 s later, to find what tells a failed capture apart
---------------------------------------------------------------------------
local function fmtDump(v)
    local t = type(v)
    if t == "number" then return (v == math.floor(v)) and string.format("%d", v) or string.format("%.3f", v) end
    if t ~= "userdata" then return tostring(v) end
    local n = safe(function() return v:GetArrayNum() end)
    if type(n) == "number" then return "TArray[" .. n .. "]" end
    if safe(function() return v.GetFullName ~= nil end) then
        return valid(v) and (shortName(v) .. " <" .. className(v) .. ">") or "None"
    end
    local s = safe(function() return v:ToString() end)
    return type(s) == "string" and ('"' .. s .. '"') or "?"
end

-- name -> text of every property of the object's Blueprint classes (stops at /Script/ classes)
local function snapshot(o)
    local out, order = {}, {}
    local cls = safe(function() return o:GetClass() end)
    local guard = 0
    while valid(cls) and guard < 8 do
        guard = guard + 1
        local fn = fullName(cls) or ""
        if fn:find("/Script/", 1, true) then break end
        safe(function()
            cls:ForEachProperty(function(p)
                local name = shortName(p)
                if not name:find("^CallFunc_") and not name:find("^K2Node_") and not name:find("^Temp_") then
                    out[name] = fmtDump(readProp(o, name))
                    order[#order + 1] = name
                end
            end)
        end)
        cls = safe(function() return cls:GetSuperStruct() end)
    end
    return out, order
end

-- v0.3.3: enum names and struct members (Contract, End Data), to read what the contract asked
local function fieldClass(p) return safe(function() return p:GetClass():GetFName():ToString() end) or "?" end

local function enumName(p, v)
    if type(v) ~= "number" then return nil end
    local en = safe(function() return p:GetEnum() end)
    if not valid(en) then return nil end
    local name = safe(function() return en:GetNameByValue(v):ToString() end)
    if type(name) ~= "string" or name == "" then
        safe(function()
            en:ForEachName(function(n, val)
                if val == v then name = safe(function() return n:ToString() end) or tostring(n) return true end
            end)
        end)
    end
    if type(name) ~= "string" or name == "" then return nil end
    return (shortName(en) or "?") .. "::" .. name
end

-- every value of an enum, once per enum: "EObjective: 0=Kill 1=... 2=Capture"
local enumsListed = {}
local function listEnum(p)
    local en = safe(function() return p:GetEnum() end)
    if not valid(en) then return end
    local key = shortName(en) or "?"
    if enumsListed[key] then return end
    enumsListed[key] = true
    local out = {}
    safe(function()
        en:ForEachName(function(n, val)
            out[#out + 1] = tostring(val) .. "=" .. (safe(function() return n:ToString() end) or tostring(n))
        end)
    end)
    log("DUMP enum %s: %s", key, #out > 0 and table.concat(out, " ") or "values unreadable")
end

local function valueText(p, v)
    listEnum(p)
    local t = fmtDump(v)
    local en = enumName(p, v)
    return en and (t .. " (" .. en .. ")") or t
end

-- members of a struct value, "Parent.Member = value", one nested level
local function dumpStruct(prefix, p, v, depth)
    local st = safe(function() return p:GetStruct() end)
    if not valid(st) or v == nil then log("DUMP   %s: members unreadable", prefix) return end
    local n = 0
    safe(function()
        st:ForEachProperty(function(m)
            local mname = shortName(m)
            local mv = safe(function() return v[mname] end)
            n = n + 1
            if fieldClass(m) == "StructProperty" and depth < 2 then
                dumpStruct(prefix .. "." .. mname, m, mv, depth + 1)
            else
                log("DUMP   %s.%s = %s", prefix, mname, valueText(m, mv))
            end
        end)
    end)
    if n == 0 then log("DUMP   %s: no member found", prefix) end
end

-- the BP properties of the object's class (enum names, struct members)
local function dumpDetails(o, names)
    local cls = safe(function() return o:GetClass() end)
    local guard = 0
    while valid(cls) and guard < 8 do
        guard = guard + 1
        if (fullName(cls) or ""):find("/Script/", 1, true) then break end
        safe(function()
            cls:ForEachProperty(function(p)
                local name = shortName(p)
                local fc = fieldClass(p)
                if names[name] or fc == "ByteProperty" or fc == "EnumProperty" then
                    local v = readProp(o, name)
                    if fc == "StructProperty" then dumpStruct(name, p, v, 1)
                    else log("DUMP   %s = %s [%s]", name, valueText(p, v), fc) end
                end
            end)
        end)
        cls = safe(function() return cls:GetSuperStruct() end)
    end
end

-- enum names of the FinishGame parameters
local function argNames(gs, a, monster)
    local cls = safe(function() return gs:GetClass() end)
    local path = valid(cls) and (fullName(cls) or ""):gsub("^%S+%s+", "") or nil
    local fn = path and safe(function() return StaticFindObject(path .. ":FinishGame(Multi)") end) or nil
    if not valid(fn) then return "" end
    local out = {}
    safe(function()
        fn:ForEachProperty(function(p)
            local name = shortName(p)
            local v = name:find("^Accomplished") and a or (name:find("^Monster") and monster or nil)
            listEnum(p)
            local en = enumName(p, v)
            if en then out[#out + 1] = name .. "=" .. en end
        end)
    end)
    return table.concat(out, " ")
end

local function dumpObject(label, o)
    if not valid(o) then log("DUMP %s: none", label) return nil end
    local vals, order = snapshot(o)
    log("DUMP %s: %s (%d values)", label, className(o), #order)
    for _, n in ipairs(order) do log("DUMP   %s = %s", n, vals[n]) end
    return { e = entry(o), vals = vals, order = order }
end

local function dumpChanges(label, snap)
    if not snap then return end
    local o = live(snap.e)
    if not o then log("DUMP %s +3s: gone", label) return end
    local vals = snapshot(o)
    local n = 0
    for _, name in ipairs(snap.order) do
        if vals[name] ~= snap.vals[name] then
            n = n + 1
            log("DUMP   +3s %s: %s -> %s", name, tostring(snap.vals[name]), tostring(vals[name]))
        end
    end
    log("DUMP %s +3s: %d value(s) changed", label, n)
end

local function missionDump(gs, args)
    log("DUMP FinishGame args: %s", args)
    local gsl = safe(function() return StaticFindObject("/Script/Engine.Default__GameplayStatics") end)
    local gm = valid(gsl) and safe(function() return gsl:GetGameMode(gs) end) or nil
    log("DUMP FinishGame enums: %s", argNames(gs, ARGS_A, ARGS_M))
    log("DUMP game state details (enums, contract, end data):")
    local ok, err = pcall(dumpDetails, gs, { ["Contract"] = true, ["End Data"] = true })
    if not ok then log("DUMP details failed: %s", tostring(err)) end
    local s1 = dumpObject("game state", gs)
    local s2 = dumpObject("game mode", gm)
    ExecuteWithDelay(3000, function()
        ExecuteInGameThread(function()
            dumpChanges("game state", s1)
            dumpChanges("game mode", s2)
        end)
    end)
end

-- v0.3.4: the contract asks for one objective (Contract.ContractType) and the game ends with what
-- was done (AccomplishedType): 0 = specimen killed, 2 = specimen captured... The mission is a
-- success when both are the same (measured: kill contract 0/0, capture 2/2, capture killed 2/0).
local CONTRACT_TYPE_MEMBER = "ContractType_2_AD7B8E08435CF5A38556E7BA67C34760"

local function contractType(gs)
    local v = readProp(gs, "Contract")
    if v == nil then return nil end
    local member = nil
    local cls = safe(function() return gs:GetClass() end)
    local guard = 0
    while valid(cls) and not member and guard < 8 do
        guard = guard + 1
        safe(function()
            cls:ForEachProperty(function(p)
                if shortName(p) == "Contract" then
                    local st = safe(function() return p:GetStruct() end)
                    safe(function()
                        st:ForEachProperty(function(m)
                            local n = shortName(m)
                            if n:find("^ContractType_") then member = n return true end
                        end)
                    end)
                    return true
                end
            end)
        end)
        cls = safe(function() return cls:GetSuperStruct() end)
    end
    local t = safe(function() return v[member or CONTRACT_TYPE_MEMBER] end)
    return type(t) == "number" and t or nil
end

function onFinishGame(ctx, shouldFade, accomplished, monster)
    local gs = safe(function() return ctx:get() end)
    if not valid(gs) or safe(function() return gs:HasAuthority() end) == false then return end
    local a = safe(function() return accomplished:get() end)
    local key = fullName(gs) or "?"
    if PROG.counted[key] then return end
    PROG.counted[key] = true
    if cfg.missionDump then
        ARGS_A = a
        ARGS_M = safe(function() return monster:get() end)
        local args = string.format("ShouldFade=%s AccomplishedType=%s MonsterType=%s",
            fmtDump(safe(function() return shouldFade:get() end)), tostring(a),
            fmtDump(safe(function() return monster:get() end)))
        local ok, err = pcall(missionDump, gs, args)
        if not ok then log("DUMP failed: %s", tostring(err)) end
    end
    local want = contractType(gs)
    if want == nil then
        log("MISSION: contract objective unreadable (ended with %s): no point", tostring(a)) return
    end
    if a ~= want then
        log("MISSION: contract objective %s, ended with %s: failed, no point", tostring(want), tostring(a)) return
    end
    log("MISSION: contract objective %s reached", tostring(want))
    if SK.earned >= MAX_POINTS then log("MISSION: success - already %d / %d points", SK.earned, MAX_POINTS) return end
    SK.earned = SK.earned + 1
    saveProgress()
    log("MISSION: success -> +1 point (%d / %d)", SK.earned, MAX_POINTS)
end

-- the game state class is hooked the first time the menu opens (its path read from the
-- running game state: never assumed)
function hookGameState(page)
    if PROG.hooked then return end
    local gsl = safe(function() return StaticFindObject("/Script/Engine.Default__GameplayStatics") end)
    local gs = valid(gsl) and safe(function() return gsl:GetGameState(page) end) or nil
    if not valid(gs) or className(gs) ~= "BP_MyGameState_C" then return end
    local cls = safe(function() return gs:GetClass() end)
    local path = valid(cls) and (fullName(cls) or ""):gsub("^%S+%s+", "") or nil
    if not path then return end
    local ok, err = pcall(RegisterHook, path .. ":FinishGame(Multi)", onFinishGame)
    PROG.hooked = true
    log(ok and "MISSION: end-of-mission hook in (1 point per success)" or "MISSION: hook failed: %s", tostring(err))
end

---------------------------------------------------------------------------
-- Purchases and respec (clicks on the Skills page)
---------------------------------------------------------------------------
function canEdit(page)
    if not isHost(page) then return false, L(TEXT.notHost) end
    if not inLobby(page) then return false, L(TEXT.notLobby) end
    return true
end

function buySkill(page, key)
    local state = skillState(key)
    if state ~= "available" then return nil end   -- (the state line already says why)
    local ok, why = canEdit(page)
    if not ok then return why end
    local price = skillPrice(key)
    local paid, before = payCredits(page, price)
    if not paid then
        if before and before < price then return string.format(L(TEXT.noMoney), fmtCredits(price - before)) end
        return L(TEXT.payFailed)
    end
    SK.owned[key] = true
    saveProgress()
    local left = pointsLeft()
    log("BUY: %s unlocked (%d point(s) left)", key, left)
    return string.format(L(TEXT.bought), fmtCredits(price))
end

function respec(page, st)
    local ok, why = canEdit(page)
    if not ok then st.confirmRespec = false return why end
    local _, used = pointsLeft()
    if used == 0 then st.confirmRespec = false return L(TEXT.respecNone) end
    if not st.confirmRespec then st.confirmRespec = true return L(TEXT.respecAsk) end
    st.confirmRespec = false
    SK.owned = {}
    saveProgress()
    log("RESPEC: %d skill(s) given back as points", used)
    return string.format(L(TEXT.respecDone), used)
end

loadProgress()
