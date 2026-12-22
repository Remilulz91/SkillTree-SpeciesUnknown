-- SkillTree / menu.lua - the SKILLS button in the Escape menu and the skill tree page (v0.1).
--
-- v0.1.1: in a mission the game builds a new Escape menu every time it opens: the entries of
-- menus that are gone are dropped. Gamepad: first attempt (gamepadNav), our buttons registered
-- with the menu's WanaCross system with the CHALLENGES button's blocks copied, and explicit
-- Up / Down navigation between CHALLENGES, SKILLS and the next button; SkillTreeDiag v0.3
-- (Alt+F9) reads how the game's own navigation works if this is not enough.
--
-- v0.1.2 (SkillTreeDiag v0.3): WanaCross ignores the engine's navigation (ignoreNativeWidgets):
-- the menu's interaction component (menu.widgetInteractor) keeps its own list of buttons
-- (_wanaButtons, built when the menu opens) and scores them by direction; each WanaCross_Button
-- also has its own explicit neighbours (upNeighbor / downNeighbor). Our buttons were in
-- neither. Now: SetupWidget + NotifyUIChanged on the interactor after adding a button (the list
-- size is logged before / after), explicit WanaCross neighbours Challenges <-> Skills <-> next
-- button, and ForceFocus on BACK when the page opens.
--
-- Game widgets used (names read by SkillTreeDiag v0.1 / v0.2):
--   WBP_MainPauseMenuUserWidget_C  the Escape menu: WanaCross_WidgetSwitcher (its pages, inside
--                                  Overlay_1), WBP_PauseMenu_ChallengePage, RegisterDynWidget
--   WBP_PauseMenu_MainPage_C       page 0: VerticalBox of SizeBox > WBP_MainButton_C
--                                  (Resume, Settings, Crew, Tutorials, CHALLENGES, Report bug,
--                                  Return to lobby, Quit); GiveBackFocusButtonMenuPause and
--                                  UpdatePastilleChallengeVisibility run when the menu opens
--   WBP_MainButton_C               one menu button: TxtMain, "In Text", WanaCross_Button and
--                                  its click event (BndEvt ... OnButtonClickedEvent)
--
-- The button: a new WBP_MainButton_C in a SizeBox shaped like the TUTORIALS one, inserted in
-- the VerticalBox right after the CHALLENGES row. A panel has no "insert at" function in
-- Lua, so the rows after CHALLENGES are taken out and put back after ours, with their slot
-- settings (padding, size, alignment) copied into Lua tables first.
--
-- The page: a SizeBox > Border > VerticalBox (title, separator, body, separator, BACK button)
-- whose look is copied from the CHALLENGES page, added to the overlay that holds the menu's
-- pages. Opening it collapses the game's pages, BACK (or closing the menu) brings them back.
--
-- v0.2.1: like the CHALLENGES page, no BACK button but the game's footer indicators
-- (WBP_InputIndicator_C copied from the CHALLENGES page: "B BACK" / "A SELECT" on a gamepad,
-- the keys on a keyboard, clickable). The page closes on the indicator's own trigger (its
-- functions are hooked by name: ...Triggered / Clicked / Pressed) and on the gamepad B key /
-- Backspace seen by the menu's WanaCross interactor (InputAnyKeyPressed). If the indicators
-- cannot be made, the BACK button of v0.1 comes back.
--
-- v0.2.2: the page fills the screen like the game's own pages (CHALLENGES, TUTORIALS): the
-- overlay slot fills, with margins (pageMargins); title on the left like theirs.
-- v0.2.5 (SkillTreeDiag v0.5): the overlay that holds the pages already has the game's margins
-- (100 / 50 / 100 / 50) and CHALLENGES fills it whole: no margin of our own any more.
-- v0.2.3: transitions both ways like the game's: the page left fades out, the next one fades in.
-- v0.2.4 (measured by SkillTreeDiag v0.4 on CHALLENGES / TUTORIALS): the game only fades the
-- page's opacity, no movement: out 0.15 s linear, interDelay 0.05 s, in 0.15 s linear (its
-- FadeIn / FadeOut animations last 1 s but _LaunchSwitchPage plays them over 0.15 s).
--
-- Nothing is kept across frames: pages and our widgets are found again through their path.
---------------------------------------------------------------------------

MENU = {
    pagePath = "/Game/Blueprints/Screens/Terminals/Menus/WBP_PauseMenu_MainPage.WBP_PauseMenu_MainPage_C",
    btnPath = "/Game/Blueprints/Screens/Title/WBP_MainButton.WBP_MainButton_C",
    btnClick = "BndEvt__WBP_MainButton_WanaCross_Button_K2Node_ComponentBoundEvent_2_OnButtonClickedEvent__DelegateSignature",
    openEvent = "GiveBackFocusButtonMenuPause",          -- menu opened / back on the main page
    refreshEvent = "UpdatePastilleChallengeVisibility",   -- menu opened, CHALLENGES clicked
}
TEXT = {
    button = { "Skills", "Compétences" },
    title  = { "Skills", "Compétences" },
    body   = { "The crew's skill tree is coming soon.\nThis page will hold it.",   -- (fallback)
               "L'arbre de compétences de l'équipage arrive bientôt.\nIl s'affichera sur cette page." },
    back   = { "Back", "Retour" },
}
-- ESlateVisibility / alignment values
VIS_VISIBLE, VIS_COLLAPSED, VIS_SELF_HIT_INVISIBLE = 0, 1, 4
ALIGN_FILL, ALIGN_CENTER = 0, 2
NAV_UP, NAV_DOWN = 2, 3   -- EUINavigation
WANA_BLOCKS = { "upBlock", "downBlock", "leftBlock", "rightBlock" }
JUSTIFY_CENTER = 1   -- ETextJustify::Center

ST = {
    hooks = { open = false, refresh = false, click = false },
    hooksDone = false,
    ours = {},    -- our buttons: full name -> { role = "open" | "back", page = page path }
    pages = {},   -- page path -> { btn = entry, panel = entry, back = entry, swVis = number }
}

if not cfg.enabled then
    log("SkillTree v%s disabled (config.lua: enabled = false)", VERSION)
    return
end

---------------------------------------------------------------------------
-- Small widget helpers
---------------------------------------------------------------------------
function umgClass(name) return safe(function() return StaticFindObject("/Script/UMG." .. name) end) end

function construct(name, outer)
    local cls = umgClass(name)
    if not valid(cls) then return nil end
    local w = safe(function() return StaticConstructObject(cls, outer) end)
    return valid(w) and w or nil
end

function copyProps(src, dst, names)
    for _, n in ipairs(names) do
        pcall(function() local v = src[n]; if v ~= nil then dst[n] = v end end)
    end
end

TEXT_LOOK = { "Font", "ColorAndOpacity", "Justification", "ShadowOffset", "ShadowColorAndOpacity",
              "TextTransformPolicy", "AutoWrapText", "LineHeightPercentage" }
IMAGE_LOOK = { "Brush", "ColorAndOpacity", "RenderOpacity" }
BORDER_LOOK = { "Background", "BrushColor", "Padding", "ContentColorAndOpacity", "DesiredSizeScale" }
BUTTON_LOOK = { "In Padding", "Justification", "filledButton", "FontSize",
                "Up Block", "Down Block", "Left Block", "Right Block" }

-- slot settings read into a Lua table (the slot dies when its widget leaves the panel)
function readSlot(w)
    local s = readProp(w, "Slot")
    if not valid(s) then return nil end
    local t = {}
    local p = readProp(s, "Padding")
    if p then t.pad = { Left = p.Left, Top = p.Top, Right = p.Right, Bottom = p.Bottom } end
    local z = readProp(s, "Size")
    if z then t.size = { Value = safe(function() return z.Value end), SizeRule = safe(function() return z.SizeRule end) } end
    t.h = readProp(s, "HorizontalAlignment")
    t.v = readProp(s, "VerticalAlignment")
    return t
end

function applySlot(slot, t)
    if not valid(slot) or not t then return end
    if t.pad then pcall(function() slot:SetPadding(t.pad) end) end
    if t.size and t.size.Value ~= nil then pcall(function() slot:SetSize(t.size) end) end
    if t.h ~= nil then pcall(function() slot:SetHorizontalAlignment(t.h) end) end
    if t.v ~= nil then pcall(function() slot:SetVerticalAlignment(t.v) end) end
end

function cloneText(src, outer)
    local tb = construct("TextBlock", outer)
    if tb and valid(src) then copyProps(src, tb, TEXT_LOOK) end
    return tb
end

function cloneImage(src, outer)
    local img = construct("Image", outer)
    if img and valid(src) then copyProps(src, img, IMAGE_LOOK) end
    return img
end

-- a SizeBox with the same size overrides as `model`
function sizeBoxLike(model, outer)
    local box = construct("SizeBox", outer)
    if not box or not valid(model) then return box end
    for _, n in ipairs({ "WidthOverride", "HeightOverride", "MinDesiredWidth", "MinDesiredHeight",
                         "MaxDesiredWidth", "MaxDesiredHeight" }) do
        if readProp(model, "bOverride_" .. n) == true then
            local v = readProp(model, n)
            if type(v) == "number" then pcall(function() box["Set" .. n](box, v) end) end
        end
    end
    return box
end

-- a new menu button styled like `model` (a WBP_MainButton_C of the game)
function newMenuButton(owner, model, label)
    local cls = safe(function() return StaticFindObject(MENU.btnPath) end)
    local wbl = safe(function() return StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary") end)
    -- the menu's own player (no object search), else the local controller
    local pc = safe(function() return owner:GetOwningPlayer() end)
    if not valid(pc) then pc = localController() end
    if not valid(cls) or not valid(wbl) or not valid(pc) then return nil end
    local b = safe(function() return wbl:Create(owner, cls, pc) end)
    if not valid(b) then return nil end
    if valid(model) then copyProps(model, b, BUTTON_LOOK) end
    pcall(function() b["In Text"] = FText(label) end)
    pcall(function() b:PreConstruct(false) end)   -- applies In Text / font size like the game's buttons
    setText(readProp(b, "TxtMain"), label)
    return b
end

-- v0.2.3: page transitions like the game's: the page we leave fades out (animOutSeconds), then
-- the next one fades in with a short slide (animInSeconds). Time-based (os.clock) steps of a
-- short loop that stops by itself; widgets found again on every step. A newer transition of the
-- same page (gen) cancels the older one. onDone runs in the game thread.
function tween(st, en, from, to, seconds, slide, onDone)
    local w = live(en)
    if not w then if onDone then onDone() end return end
    local gen = st.animGen
    pcall(function() w:SetRenderOpacity(from) end)
    if slide then pcall(function() w:SetRenderTranslation({ X = 0.0, Y = slide }) end) end
    local t0 = os.clock()
    local finished = false
    -- v0.5.9: game thread timer (every), same 15 ms steps
    every(15, function()
        if finished or st.animGen ~= gen then return true end
        do
            local x = live(en)
            local t = seconds > 0 and math.min(1.0, (os.clock() - t0) / seconds) or 1.0
            local e = t   -- v0.2.4: linear, like the game's page fades
            if x then
                pcall(function() x:SetRenderOpacity(from + (to - from) * e) end)
                if slide then pcall(function() x:SetRenderTranslation({ X = 0.0, Y = slide * (1 - e) }) end) end
            end
            if t >= 1.0 and not finished then
                finished = true
                if onDone then local ok, err = pcall(onDone) if not ok then logErr("transition", err) end end
            end
        end
        return finished
    end, "transition")
end

-- v0.2.6: the U.Credits wallet (WBP_WalletOverlay, top right) on the Skills page: shown by
-- default (skills cost U.Credits), hidden like the game's other pages with showWallet = false.
-- Its own visibility is saved before hiding it and given back when the page closes.
function setWallet(menu, st, visible)
    local w = readProp(menu, "WBP_WalletOverlay")
    if not valid(w) then return end
    if visible then
        if st.walletVis ~= nil then pcall(function() w:SetVisibility(st.walletVis) end) st.walletVis = nil end
    else
        local v = safe(function() return w:GetVisibility() end)
        if type(v) == "number" and v ~= VIS_COLLAPSED then st.walletVis = v end
        pcall(function() w:SetVisibility(VIS_COLLAPSED) end)
    end
end

function setOpacity(en, v)
    local w = live(en)
    if w then
        pcall(function() w:SetRenderOpacity(v) end)
        pcall(function() w:SetRenderTranslation({ X = 0.0, Y = 0.0 }) end)
    end
end

-- the Escape menu that holds this main page (page -> its WidgetTree -> the menu)
function menuOf(page)
    local tree = safe(function() return page:GetOuter() end)
    local m = valid(tree) and safe(function() return tree:GetOuter() end) or nil
    if valid(m) and valid(readProp(m, "WanaCross_WidgetSwitcher")) then return m end
    return nil
end

function pageKey(page) local e = entry(page) return e and e.path or nil end

---------------------------------------------------------------------------
-- The SKILLS button
---------------------------------------------------------------------------
function ensureButton(page)
    local key = pageKey(page)
    if not key then return end
    local chall = readProp(page, "WBP_MainButtonChallenges")
    detectLanguage(valid(chall) and textOf(readProp(chall, "TxtMain")) or nil)
    local st = ST.pages[key]
    if st and live(st.btn) then
        setText(readProp(live(st.btn), "TxtMain"), L(TEXT.button))
        return
    end
    -- places, read from the page (never assumed)
    local gloss = readProp(page, "WBP_MainButtonGlossary")
    if not valid(chall) or not valid(gloss) then logOnce("nobtn", "MENU: CHALLENGES / TUTORIALS buttons not found: no Skills button") return end
    local modelBox = safe(function() return gloss:GetParent() end)
    local vb = valid(modelBox) and safe(function() return modelBox:GetParent() end) or nil
    if not valid(vb) or className(vb) ~= "VerticalBox" then
        logOnce("novb", "MENU: button list not found (%s): no Skills button", valid(vb) and className(vb) or "none")
        return
    end
    local row, guard = chall, 0
    while valid(row) and guard < 6 do
        local p = safe(function() return row:GetParent() end)
        if valid(p) and addr(p) == addr(vb) then break end
        row, guard = p, guard + 1
    end
    local idx = valid(row) and safe(function() return vb:GetChildIndex(row) end) or nil
    if type(idx) ~= "number" or idx < 0 then logOnce("noidx", "MENU: CHALLENGES row not found in the list") return end

    -- our row: SizeBox like TUTORIALS' > new button styled like CHALLENGES
    local modelSlot = readSlot(modelBox)
    local box = sizeBoxLike(modelBox, readProp(page, "WidgetTree"))
    local btn = newMenuButton(page, chall, L(TEXT.button))
    if not box or not btn then logOnce("nocreate", "MENU: could not create the Skills button") return end
    box:AddChild(btn)

    -- rows after CHALLENGES: out, ours in, them back (same order, same slot settings)
    local tail = {}
    local kids = children(vb)
    for i = idx + 2, #kids do tail[#tail + 1] = { w = kids[i], slot = readSlot(kids[i]) } end
    for _, t in ipairs(tail) do pcall(function() vb:RemoveChild(t.w) end) end
    applySlot(safe(function() return vb:AddChild(box) end), modelSlot)
    for _, t in ipairs(tail) do applySlot(safe(function() return vb:AddChild(t.w) end), t.slot) end

    -- gamepad navigation (WanaCross), like the Board entries of AlliedDefense
    local menu = menuOf(page)
    if menu then pcall(function() menu:RegisterDynWidget(btn.WanaCross_Button) end) end

    if cfg.gamepadNav then pcall(setupNavigation, menu, chall, btn, tail) end

    prune()
    ST.ours[fullName(btn)] = { role = "open", page = key }
    ST.pages[key] = { btn = entry(btn) }
    log("MENU: Skills button added under Challenges (%d rows moved down) in %s", #tail,
        shortName(menu or page))
    dlog("MENU: page %s", key)
end

-- v0.1.1: menus that are gone (a new one in every mission) leave nothing behind
function prune()
    local n = 0
    for k, st in pairs(ST.pages) do
        if not live(st.btn) then
            ST.pages[k] = nil
            n = n + 1
            for name, o in pairs(ST.ours) do if o.page == k then ST.ours[name] = nil end end
        end
    end
    if n > 0 then dlog("MENU: %d old menu(s) forgotten", n) end
end

-- first menu button found in a row (a SizeBox or a box holding a WBP_MainButton_C)
function rowButton(row, depth)
    depth = depth or 0
    if not valid(row) or depth > 3 then return nil end
    if className(row) == "WBP_MainButton_C" then return row end
    for _, c in ipairs(children(row)) do
        local b = rowButton(c, depth + 1)
        if b then return b end
    end
    return nil
end

-- v0.1.2: register widgets with the menu's WanaCross interaction component
function wanaCount(inter)
    local arr = readProp(inter, "_wanaButtons")
    return arr and safe(function() return arr:GetArrayNum() end) or -1
end

function wanaRegister(menu, widgets, why)
    local inter = readProp(menu, "widgetInteractor")
    if not valid(inter) then logOnce("nointer", "MENU: no WanaCross interactor on the menu: gamepad not wired") return end
    local before = wanaCount(inter)
    for _, w in ipairs(widgets) do
        if valid(w) then pcall(function() inter:SetupWidget(w) end) end
    end
    pcall(function() inter:NotifyUIChanged() end)
    local after = wanaCount(inter)
    log("MENU: gamepad list %s: %d -> %d buttons", why, before, after)
end

-- v0.1.1 gamepad: WanaCross blocks like CHALLENGES + explicit Up / Down links
-- v0.1.2: the links are WanaCross' own neighbours (the engine's navigation is ignored)
function setupNavigation(menu, chall, btn, tail)
    local mine = readProp(btn, "WanaCross_Button")
    local theirs = readProp(chall, "WanaCross_Button")
    if not valid(mine) then return end
    if valid(theirs) then copyProps(theirs, mine, WANA_BLOCKS) end
    local below = nil
    for _, t in ipairs(tail) do
        if safe(function() return t.w:GetVisibility() end) ~= VIS_COLLAPSED then
            below = rowButton(t.w)
            if below then break end
        end
    end
    local belowBtn = valid(below) and readProp(below, "WanaCross_Button") or nil
    if valid(theirs) then
        pcall(function() mine.upNeighbor = theirs end)
        pcall(function() theirs.downNeighbor = mine end)
    end
    if valid(belowBtn) then
        pcall(function() mine.downNeighbor = belowBtn end)
        pcall(function() belowBtn.upNeighbor = mine end)
    end
    wanaRegister(menu, { mine }, "after the Skills button")
    dlog("MENU: gamepad links Challenges <-> Skills <-> %s", valid(below) and textOf(readProp(below, "TxtMain")) or "none")
end

---------------------------------------------------------------------------
-- The page
---------------------------------------------------------------------------
function buildPanel(page, menu, st)
    local tree = readProp(menu, "WidgetTree")
    local cp = readProp(menu, "WBP_PauseMenu_ChallengePage")
    local src = valid(cp) and readProp(cp, "Border") or nil
    local ov = safe(function() return menu.WanaCross_WidgetSwitcher:GetParent() end)
    if not valid(tree) or not valid(ov) then logOnce("nopanel", "MENU: menu layout not found: no Skills page") return nil end

    local root = construct("SizeBox", tree)
    local frame = construct("Border", tree)
    local col = construct("VerticalBox", tree)
    if not root or not frame or not col then return nil end
    if valid(src) then copyProps(src, frame, BORDER_LOOK) end
    root:AddChild(frame)
    frame:AddChild(col)

    -- title (+ its row's padding), separators (+ their padding), body, BACK
    local titleSrc = valid(src) and findByName(src, "Title") or nil
    local title = cloneText(titleSrc, tree)
    local up = cloneImage(readProp(cp, "ImgSeparatorUp"), tree)
    local body = cloneText(readProp(cp, "TxtReturnLobbyCompleted"), tree)
    local down = cloneImage(readProp(cp, "ImgSeparatorDown"), tree)
    local chall = readProp(page, "WBP_MainButtonChallenges")

    if title then
        setText(title, L(TEXT.title))
        local titleRow = valid(titleSrc) and safe(function() return titleSrc:GetParent() end) or nil
        local ts = readSlot(titleRow) or {}
        ts.h = 1   -- left, like the game's page titles
        applySlot(col:AddChild(title), ts)
    end
    if up then applySlot(col:AddChild(up), readSlot(readProp(cp, "ImgSeparatorUp"))) end
    -- v0.2: the tree in place of the waiting text (the text stays if the tree cannot be built)
    local okT, hasTree = pcall(buildTree, menu, page, col, st)
    if not okT then logErr("tree", hasTree) hasTree = false end
    if hasTree then body = nil end
    if body then
        setText(body, L(TEXT.body))
        pcall(function() body:SetAutoWrapText(true) end)
        pcall(function() body:SetJustification(JUSTIFY_CENTER) end)
        applySlot(col:AddChild(body), { pad = { Left = 40, Top = 40, Right = 40, Bottom = 40 },
            size = { Value = 1.0, SizeRule = 1 }, h = ALIGN_CENTER, v = ALIGN_CENTER })   -- fills the middle
    end
    if down then applySlot(col:AddChild(down), readSlot(readProp(cp, "ImgSeparatorDown"))) end
    -- v0.2.1: the CHALLENGES page's footer (B BACK / A SELECT), else a BACK button
    local okF, footer = pcall(buildFooter, menu, page, cp, col, st)
    if not okF then logErr("footer", footer) footer = nil end
    local back = nil
    if not footer then back = newMenuButton(menu, chall, L(TEXT.back)) end
    if back then
        applySlot(col:AddChild(back), { pad = { Left = 0, Top = 12, Right = 0, Bottom = 12 }, h = ALIGN_CENTER })
        pcall(function() menu:RegisterDynWidget(back.WanaCross_Button) end)
        if valid(chall) then copyProps(readProp(chall, "WanaCross_Button"), readProp(back, "WanaCross_Button"), WANA_BLOCKS) end
        ST.ours[fullName(back)] = { role = "back", page = pageKey(page) }
    end

    -- v0.2.2: full page with margins, like the game's pages
    local m = cfg.pageMargins
    applySlot(safe(function() return ov:AddChild(root) end),
        { pad = { Left = m[1], Top = m[2], Right = m[3], Bottom = m[4] }, h = ALIGN_FILL, v = ALIGN_FILL })
    root:SetVisibility(VIS_COLLAPSED)
    st.panel = entry(root)
    if back then st.back = entry(back) end
    st.title, st.body = title and entry(title) or nil, body and entry(body) or nil
    log("MENU: Skills page built (full page, margins %d/%d/%d/%d, look copied from the Challenges page%s)",
        m[1], m[2], m[3], m[4],
        valid(src) and "" or " - NOT FOUND, plain look")
    return root
end

function openPanel(page)
    local key = pageKey(page)
    local st = key and ST.pages[key]
    local menu = menuOf(page)
    if not st or not menu then return end
    local panel = live(st.panel)
    if not panel then panel = buildPanel(page, menu, st) end
    if not panel then return end
    setText(live(st.title), L(TEXT.title))
    setText(live(st.body), L(TEXT.body))
    pcall(refreshTree, st)
    local back = live(st.back)
    if back then setText(readProp(back, "TxtMain"), L(TEXT.back)) end
    local sw = menu.WanaCross_WidgetSwitcher
    local v = safe(function() return sw:GetVisibility() end)
    if type(v) == "number" and v ~= VIS_COLLAPSED then st.swVis = v end
    st.open = true
    st.sw = entry(sw)
    st.menu = entry(menu)
    st.animGen = (st.animGen or 0) + 1
    -- v0.2.3: the menu fades out, then our page fades in
    local function show()
        local s2, p2 = live(st.sw), live(st.panel)
        if s2 then s2:SetVisibility(VIS_COLLAPSED) end
        setWallet(menu, st, cfg.showWallet)
        setOpacity(st.sw, 1.0)
        if p2 then p2:SetVisibility(VIS_SELF_HIT_INVISIBLE) end
        if cfg.pageAnimation then
            setOpacity(st.panel, 0.0)
            tween(st, st.panel, 0.0, 0.0, cfg.animDelaySeconds, nil, function()
                tween(st, st.panel, 0.0, 1.0, cfg.animInSeconds, nil, nil)
            end)
        end
    end
    if cfg.pageAnimation then tween(st, st.sw, 1.0, 0.0, cfg.animOutSeconds, nil, show) else show() end
    if cfg.gamepadNav then
        local list = { back and readProp(back, "WanaCross_Button") or nil }
        for _, en in ipairs(st.indicators or {}) do
            local ind = live(en)
            if ind then
                list[#list + 1] = ind
                local a = readProp(ind, "WanaCross_Action")
                if valid(a) then list[#list + 1] = a end
            end
        end
        for _, en in pairs(st.nodes or {}) do
            local b = live(en)
            if b then list[#list + 1] = readProp(b, "WanaCross_Button") end
        end
        local rb = live(st.respec)
        if rb then list[#list + 1] = readProp(rb, "WanaCross_Button") end
        wanaRegister(menu, list, "on the Skills page")
        -- focus: the first skill (the gamepad starts in the tree), else BACK
        local inter = readProp(menu, "widgetInteractor")
        local first = live(st.nodes and st.nodes[BRANCHES[1].skills[1].key])
        local target = first and readProp(first, "WanaCross_Button") or (back and readProp(back, "WanaCross_Button"))
        if valid(target) then pcall(function() inter:ForceFocus(target, 0) end) end
    end
    log("MENU: Skills page opened")
end

function closePanel(page, why)
    local key = pageKey(page)
    local st = key and ST.pages[key]
    if not st or not st.open then return end
    st.open = false
    st.animGen = (st.animGen or 0) + 1
    local menu = menuOf(page)
    local function back()
        local p2 = live(st.panel)
        if p2 then p2:SetVisibility(VIS_COLLAPSED) end
        setOpacity(st.panel, 1.0)
        if menu then pcall(function() menu.WanaCross_WidgetSwitcher:SetVisibility(st.swVis or VIS_SELF_HIT_INVISIBLE) end) end
        if menu then setWallet(menu, st, true) end
        if menu and cfg.gamepadNav then wanaRegister(menu, {}, "back on the menu") end
    end
    if why == "menu reopened" or not cfg.pageAnimation then
        back()
        setOpacity(st.sw, 1.0)
        if why ~= "menu reopened" then pcall(function() page:GiveBackFocusButtonMenuPause() end) end
    else
        -- v0.2.3: our page fades out, then the menu fades in (instead of the game's 3 s FadeIn)
        tween(st, st.panel, 1.0, 0.0, cfg.animOutSeconds, nil, function()
            back()
            setOpacity(st.sw, 0.0)
            tween(st, st.sw, 0.0, 0.0, cfg.animDelaySeconds, nil, function()
                tween(st, st.sw, 0.0, 1.0, cfg.animInSeconds, nil, nil)
            end)
            local pg = safe(function() return StaticFindObject(key) end)
            if valid(pg) then pcall(function() pg:GiveBackFocusButtonMenuPause() end) end
        end)
    end
    log("MENU: Skills page closed (%s)", why)
end

---------------------------------------------------------------------------
-- Hooks (the only entry points: nothing runs while the menu is closed)
---------------------------------------------------------------------------
function onPageEvent(ctx, closeIt)
    local e = entry(safe(function() return ctx:get() end))
    if not e then return end
    ExecuteInGameThread(function()
        local page = live(e)
        if not page then return end
        timed("menu", function()
            ensureButton(page)
            if hookGameState then pcall(hookGameState, page) end   -- progress.lua: mission end
            if closeIt then closePanel(page, "menu reopened") end
        end, 25)
    end)
end

function onButtonClick(ctx)
    local b = safe(function() return ctx:get() end)
    local o = ST.ours[fullName(b) or ""]
    if not o then return end   -- one of the game's own buttons
    ExecuteInGameThread(function()
        local page = safe(function() return StaticFindObject(o.page) end)
        if not valid(page) then return end
        timed(o.role, function()
            if o.role == "open" then openPanel(page)
            elseif o.role == "node" then selectSkill(page, o.skill)
            elseif o.role == "respec" then clickRespec(page)
            else closePanel(page, "back") end
        end, 25)
    end)
end

---------------------------------------------------------------------------
-- v0.2.1: footer like the CHALLENGES page (game's input indicators)
---------------------------------------------------------------------------
NO_COPY = { ObjectProperty = true, ClassProperty = true, SoftObjectProperty = true, SoftClassProperty = true,
            MulticastInlineDelegateProperty = true, MulticastSparseDelegateProperty = true,
            DelegateProperty = true, ArrayProperty = true, MapProperty = true, SetProperty = true,
            InterfaceProperty = true, WeakObjectProperty = true }

-- every simple / struct value of the Blueprint levels of src copied to dst (same class)
function copyBlueprintValues(src, dst)
    local c = safe(function() return src:GetClass() end)
    local guard, n = 0, 0
    while valid(c) and guard < 8 do
        local cn = shortName(c)
        if cn:sub(-2) ~= "_C" then break end
        safe(function()
            c:ForEachProperty(function(p)
                local pn = shortName(p)
                local pt = safe(function() return p:GetClass():GetFName():ToString() end) or "?"
                if not NO_COPY[pt] and pn ~= "UberGraphFrame" then
                    if pcall(function() dst[pn] = src[pn] end) then n = n + 1 end
                end
            end)
        end)
        local cur = c
        c = safe(function() return cur:GetSuperStruct() end)
        guard = guard + 1
    end
    return n
end

function newIndicator(menu, src)
    local cls = safe(function() return src:GetClass() end)
    local wbl = safe(function() return StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary") end)
    local pc = safe(function() return menu:GetOwningPlayer() end) or localController()
    if not valid(cls) or not valid(wbl) or not valid(pc) then return nil end
    local ind = safe(function() return wbl:Create(menu, cls, pc) end)
    if not valid(ind) then return nil end
    local n = copyBlueprintValues(src, ind)
    pcall(function() ind:PreConstruct(false) end)
    dlog("FOOTER: %s copied (%d values)", shortName(src), n)
    return ind
end

-- hooks on the indicator class: its own trigger / click functions (names read at run time)
function hookIndicatorClass(ind)
    if ST.hooks.indicator then return end
    local cls = safe(function() return ind:GetClass() end)
    local path = valid(cls) and (fullName(cls) or ""):gsub("^%S+%s+", "") or nil
    if not path then return end
    local names = {}
    safe(function()
        cls:ForEachFunction(function(f)
            local fn = shortName(f)
            local l = fn:lower()
            if (l:find("triggered") or l:find("clicked") or l:find("pressed"))
                and not l:find("delegatesignature") and not l:find("ubergraph") then
                if pcall(RegisterHook, path .. ":" .. fn, onButtonClick) then names[#names + 1] = fn end
            end
        end)
    end)
    ST.hooks.indicator = true
    log("FOOTER: %d indicator hook(s): %s", #names, #names > 0 and table.concat(names, ", ") or "none (B key only)")
end

-- gamepad B / Backspace while our page is open (seen by the menu's WanaCross interactor)
BACK_KEYS = { Gamepad_FaceButton_Right = true, BackSpace = true }
function hookBackKey(menu)
    if ST.hooks.key then return end
    local inter = readProp(menu, "widgetInteractor")
    local cls = valid(inter) and safe(function() return inter:GetClass() end) or nil
    local path = valid(cls) and (fullName(cls) or ""):gsub("^%S+%s+", "") or nil
    if not path then return end
    local ok, err = pcall(RegisterHook, path .. ":InputAnyKeyPressed", function(ctx, key)
        -- v0.5.10: the open page whose menu is on screen. A menu closed with Escape while our
        -- page was open stays marked open (the game makes a new menu at the next opening): v0.3.1
        -- took any open page, sometimes that old one, and then B / Backspace did nothing.
        local openKey = nil
        for k, st in pairs(ST.pages) do
            if st.open then
                local m = live(st.menu)
                if m and safe(function() return m:IsInViewport() end) == true then openKey = k break end
            end
        end
        if not openKey then return end
        local name = safe(function() return key:get().KeyName:ToString() end)
        dlog("FOOTER: key %s", tostring(name))
        if not BACK_KEYS[name or ""] then return end
        ExecuteInGameThread(function()
            local page = safe(function() return StaticFindObject(openKey) end)
            if valid(page) then timed("back key", function() closePanel(page, "back key " .. name) end, 25) end
        end)
    end)
    ST.hooks.key = ok
    log(ok and "FOOTER: back key hook in (gamepad B, Backspace)" or "FOOTER: back key hook failed: %s", tostring(err))
end

function buildFooter(menu, page, cp, col, st)
    local tree = readProp(menu, "WidgetTree")
    local srcBack = readProp(cp, "WBP_InputIndicatorBack")
    local srcSelect = readProp(cp, "WBP_InputIndicatorSelect")
    if not valid(srcBack) then logOnce("noind", "FOOTER: Challenges footer not found: BACK button instead") return nil end
    local border = construct("Border", tree)
    local hb = construct("HorizontalBox", tree)
    if not border or not hb then return nil end
    local srcBorder = readProp(cp, "BorderFooter")
    if valid(srcBorder) then copyProps(srcBorder, border, BORDER_LOOK) end
    border:AddChild(hb)
    st.indicators = {}
    local back = newIndicator(menu, srcBack)
    if not back then logOnce("noind2", "FOOTER: indicator not created: BACK button instead") return nil end
    applySlot(hb:AddChild(back), readSlot(srcBack))
    ST.ours[fullName(back)] = { role = "back", page = pageKey(page) }
    st.indicators[#st.indicators + 1] = entry(back)
    if valid(srcSelect) then
        local sel = newIndicator(menu, srcSelect)
        if sel then
            applySlot(hb:AddChild(sel), readSlot(srcSelect))
            st.indicators[#st.indicators + 1] = entry(sel)
        end
    end
    -- the footer row: right-aligned like the CHALLENGES page (EHorizontalAlignment Right = 3)
    -- v0.2.5: placed like the CHALLENGES footer (its own slot: padding 15 / 15 / 15 / 0)
    applySlot(col:AddChild(border), readSlot(srcBorder) or { pad = { Left = 15, Top = 15, Right = 15, Bottom = 0 }, h = ALIGN_FILL })
    pcall(function() border:SetHorizontalAlignment(3) end)
    hookIndicatorClass(back)
    hookBackKey(menu)
    log("FOOTER: Challenges footer copied (%d indicator(s))", #st.indicators)
    return border
end

function tryHooks()
    local pageCls = safe(function() return StaticFindObject(MENU.pagePath) end)
    if valid(pageCls) then
        if not ST.hooks.open then
            local ok, err = pcall(RegisterHook, MENU.pagePath .. ":" .. MENU.openEvent, function(ctx) onPageEvent(ctx, true) end)
            ST.hooks.open = ok
            if not ok then logOnce("hko", "MENU: hook %s failed: %s", MENU.openEvent, tostring(err)) end
        end
        if not ST.hooks.refresh then
            local ok, err = pcall(RegisterHook, MENU.pagePath .. ":" .. MENU.refreshEvent, function(ctx) onPageEvent(ctx, false) end)
            ST.hooks.refresh = ok
            if not ok then logOnce("hkr", "MENU: hook %s failed: %s", MENU.refreshEvent, tostring(err)) end
        end
    end
    if not ST.hooks.click and valid(safe(function() return StaticFindObject(MENU.btnPath) end)) then
        local ok, err = pcall(RegisterHook, MENU.btnPath .. ":" .. MENU.btnClick, onButtonClick)
        ST.hooks.click = ok
        if not ok then logOnce("hkc", "MENU: click hook failed: %s", tostring(err)) end
    end
    if ST.hooks.open and ST.hooks.click and not ST.hooksDone then
        ST.hooksDone = true
        log("MENU: hooks in (menu opening%s, button clicks)", ST.hooks.refresh and " x2" or "")
    end
end

log("SkillTree v%s loaded. Log: %s", VERSION, LOG_PATH)
log(hasGameTimers and "TIMERS: game thread"
    or "TIMERS: ExecuteInGameThreadWithDelay missing (older UE4SS): old timers (ExecuteWithDelay, LoopAsync)")
every(cfg.hookRetrySeconds * 1000, function()
    if ST.hooksDone then return true end   -- hooks in: the loop stops for good
    tryHooks()
    return false
end, "hooks")
