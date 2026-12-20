-- SkillTree / tree.lua - the tree drawn on the Skills page (v0.2: display only).
--
-- Layout, inside the page built by menu.lua (between the top separator and the info text):
--
--   Points: 0 / 8
--   CREW                                        ‖  HOST
--   Survival     Combat        Mobility         ‖  Stamina
--   [skill]      [skill]       [skill]          ‖  [skill]
--   ...                                         ‖  note: host only
--   ---------------------------------------------------------------
--   info: the selected skill (effect, who gets it, cost, state)
--
-- Every skill is a WBP_MainButton_C of the game (same look as the menu, mouse and gamepad),
-- registered with the menu's WanaCross navigation. Look of a skill: owned = filled button,
-- next to buy = normal, locked = dimmed. A click selects the skill and shows its details
-- (v0.3: a second click buys it).

if not cfg.enabled then return end

ROMAN = { "I", "II", "III", "IV" }
-- v0.2.2: bigger, closer to the game's own pages
-- v0.2.5 (measured with SkillTreeDiag v0.5 on CHALLENGES / TUTORIALS): no fixed width any more,
-- the columns share the page width like the game's pages (Fill: crew 3/4, host 1/4) so the tree
-- follows any resolution / aspect ratio; buttons 80 high like TUTORIALS', font 22 like the menu's.
TREE = {
    nodeHeight = 80, nodeFont = 22,
    respecWidth = 300, respecHeight = 56, respecFont = 18,
    columnGap = 12, groupGap = 30, rowPad = 30,
    fontPoints = 24, fontGroup = 30, fontBranch = 24, fontNote = 18, fontInfo = 22, infoHeight = 120,
    lockedOpacity = 0.4,
}
TEXT.points  = { "Points earned: %d / %d  -  %d to spend", "Points gagnés : %d / %d  -  %d à dépenser" }
TEXT.pick    = { "Select a skill to see what it does.",
                 "Sélectionnez une compétence pour voir ce qu'elle apporte." }
TEXT.cost    = { "Cost: 1 point + %s U.Credits", "Coût : 1 point + %s U.Crédits" }
TEXT.forCrew = { "Whole crew", "Tout l'équipage" }
TEXT.forHost = { "Host only", "Hôte uniquement" }
TEXT.state = {
    owned     = { "Unlocked.", "Débloquée." },
    available = { "Available: click again to unlock it.",
                  "Disponible : cliquez à nouveau pour la débloquer." },
    ["next"]  = { "No point left: points are earned by completing missions.",
                  "Plus de point : les points se gagnent en réussissant des missions." },
    locked    = { "Locked: unlock the skills above it first.",
                  "Verrouillée : débloquez d'abord les compétences au-dessus." },
}

---------------------------------------------------------------------------
-- Pieces
---------------------------------------------------------------------------
function setFontSize(tb, size)
    pcall(function()
        local f = tb.Font
        f.Size = size
        tb:SetFont(f)
    end)
end

function newText(src, outer, text, size)
    local tb = cloneText(src, outer)
    if not tb then return nil end
    setText(tb, text)
    if size then setFontSize(tb, size) end
    return tb
end

function hbox(outer) return construct("HorizontalBox", outer) end
function vbox(outer) return construct("VerticalBox", outer) end

function addTo(panel, child, slot)
    local s = safe(function() return panel:AddChild(child) end)
    applySlot(s, slot)
    return s
end

-- a skill button in a fixed-size box
function newNode(menu, chall, outer, label)
    local box = construct("SizeBox", outer)
    local b = newMenuButton(menu, chall, label)
    if not box or not b then return nil end
    pcall(function() box:SetHeightOverride(TREE.nodeHeight) end)   -- width: the column's
    pcall(function() b.FontSize = TREE.nodeFont end)
    -- v0.2.2: no blocked direction. The button's own "Right Block" (copied from CHALLENGES) is
    -- applied again to its WanaCross_Button on every (pre)construct: cleared on the button itself.
    for _, n in ipairs({ "Up Block", "Down Block", "Left Block", "Right Block" }) do
        pcall(function() b[n] = false end)
    end
    pcall(function() b:PreConstruct(false) end)
    local wb = readProp(b, "WanaCross_Button")
    for _, n in ipairs(WANA_BLOCKS) do pcall(function() wb[n] = false end) end
    setText(readProp(b, "TxtMain"), label)
    box:AddChild(b)
    return box, b
end

---------------------------------------------------------------------------
-- Build (once per menu; texts and states are refreshed by refreshTree)
---------------------------------------------------------------------------
-- col: the page's VerticalBox; returns true when the tree is in place
function buildTree(menu, page, col, st)
    local tree = readProp(menu, "WidgetTree")
    local cp = readProp(menu, "WBP_PauseMenu_ChallengePage")
    local chall = readProp(page, "WBP_MainButtonChallenges")
    local txtSrc = readProp(cp, "TxtReturnLobbyCompleted")
    local sepSrc = readProp(cp, "ImgSeparatorUp")
    if not valid(tree) or not valid(chall) then return false end
    st.nodes, st.headers, st.widgets = {}, {}, {}

    -- points line
    -- v0.3: points line + RESET button on its right
    local prow = hbox(tree)
    local pts = newText(txtSrc, tree, "", TREE.fontPoints)
    if prow and pts then
        addTo(col, prow, { pad = { Left = TREE.rowPad, Top = 8, Right = TREE.rowPad, Bottom = 8 }, h = ALIGN_FILL })
        addTo(prow, pts, { size = { Value = 1.0, SizeRule = 1 }, h = ALIGN_CENTER, v = ALIGN_CENTER })
        st.pointsText = entry(pts)
        local rbox = construct("SizeBox", tree)
        local rb = newMenuButton(menu, chall, L(TEXT.respec))
        if rbox and rb then
            pcall(function() rbox:SetWidthOverride(TREE.respecWidth) end)
            pcall(function() rbox:SetHeightOverride(TREE.respecHeight) end)
            pcall(function() rb.FontSize = TREE.respecFont end)
            for _, n in ipairs({ "Up Block", "Down Block", "Left Block", "Right Block" }) do pcall(function() rb[n] = false end) end
            pcall(function() rb:PreConstruct(false) end)
            setText(readProp(rb, "TxtMain"), L(TEXT.respec))
            rbox:AddChild(rb)
            addTo(prow, rbox, { h = 3, v = ALIGN_CENTER })
            st.respec = entry(rb)
            ST.ours[fullName(rb)] = { role = "respec", page = pageKey(page) }
        end
    end

    -- the two groups side by side
    local row = hbox(tree)
    if not row then return false end
    addTo(col, row, { pad = { Left = TREE.rowPad, Top = 4, Right = TREE.rowPad, Bottom = 4 },
        size = { Value = 1.0, SizeRule = 1 }, h = ALIGN_FILL, v = 1 })
    local function group(gkey)
        local g = vbox(tree)
        local label = newText(txtSrc, tree, L(GROUPS[gkey].name), TREE.fontGroup)
        if label then
            addTo(g, label, { pad = { Left = 0, Top = 0, Right = 0, Bottom = 10 }, h = ALIGN_CENTER })
            st.headers[#st.headers + 1] = { w = entry(label), text = GROUPS[gkey].name }
        end
        local cols = hbox(tree)
        addTo(g, cols, { h = ALIGN_FILL })
        return g, cols
    end
    local crew, crewCols = group("crew")
    local host, hostCols = group("host")

    local buttons = {}
    for _, b in ipairs(BRANCHES) do
        local cols = b.group == "host" and hostCols or crewCols
        local c = vbox(tree)
        local head = newText(txtSrc, tree, L(b.name), TREE.fontBranch)
        if head then
            addTo(c, head, { pad = { Left = 0, Top = 0, Right = 0, Bottom = 8 }, h = ALIGN_CENTER })
            st.headers[#st.headers + 1] = { w = entry(head), text = b.name }
        end
        for _, s in ipairs(b.skills) do
            local box, btn = newNode(menu, chall, tree, L(s.label))
            if box then
                addTo(c, box, { pad = { Left = 0, Top = 6, Right = 0, Bottom = 6 }, h = ALIGN_FILL })
                st.nodes[s.key] = entry(btn)
                ST.ours[fullName(btn)] = { role = "node", page = pageKey(page), skill = s.key }
                buttons[#buttons + 1] = readProp(btn, "WanaCross_Button")
                -- v0.2.1: no blocked direction (the menu buttons block "right": columns unreachable)
                local wb = readProp(btn, "WanaCross_Button")
                for _, n in ipairs(WANA_BLOCKS) do pcall(function() wb[n] = false end) end
            end
        end
        addTo(cols, c, { pad = { Left = TREE.columnGap, Top = 0, Right = TREE.columnGap, Bottom = 0 },
            size = { Value = 1.0, SizeRule = 1 }, h = ALIGN_FILL, v = 1 })   -- every column the same width
    end

    -- host note under its column
    local note = newText(txtSrc, tree, L(GROUPS.host.note), TREE.fontNote)
    if note then
        pcall(function() note:SetAutoWrapText(true) end)
        pcall(function() note:SetJustification(JUSTIFY_CENTER) end)
        addTo(host, note, { pad = { Left = TREE.columnGap, Top = 10, Right = TREE.columnGap, Bottom = 0 }, h = ALIGN_FILL })
        st.headers[#st.headers + 1] = { w = entry(note), text = GROUPS.host.note }
    end

    -- crew | separator | host
    -- groups share the width by their number of columns (crew 3, host 1)
    local nCrew, nHost = 0, 0
    for _, b in ipairs(BRANCHES) do if b.group == "host" then nHost = nHost + 1 else nCrew = nCrew + 1 end end
    addTo(row, crew, { pad = { Left = 0, Top = 0, Right = TREE.groupGap, Bottom = 0 },
        size = { Value = nCrew, SizeRule = 1 }, h = ALIGN_FILL, v = 1 })
    local vs = construct("SizeBox", tree)
    local line = cloneImage(sepSrc, tree)
    if vs and line then
        pcall(function() vs:SetWidthOverride(2) end)
        vs:AddChild(line)
        addTo(row, vs, { v = ALIGN_FILL })
    end
    addTo(row, host, { pad = { Left = TREE.groupGap, Top = 0, Right = 0, Bottom = 0 },
        size = { Value = math.max(1, nHost), SizeRule = 1 }, h = ALIGN_FILL, v = 1 })

    -- info text: the selected skill
    local info = newText(txtSrc, tree, L(TEXT.pick), TREE.fontInfo)
    if info then
        pcall(function() info:SetAutoWrapText(true) end)
        pcall(function() info:SetJustification(JUSTIFY_CENTER) end)
        local ib = construct("SizeBox", tree)
        if ib then
            pcall(function() ib:SetHeightOverride(TREE.infoHeight) end)
            ib:AddChild(info)
            addTo(col, ib, { pad = { Left = 40, Top = 6, Right = 40, Bottom = 6 }, h = ALIGN_FILL })
        end
        st.info = entry(info)
    end

    st.treeButtons = buttons
    log("TREE: built (%d skills in %d branches)", #buttons, #BRANCHES)
    return true
end

---------------------------------------------------------------------------
-- Refresh: language, points, skill looks, info text
---------------------------------------------------------------------------
function skillInfo(key)
    local e = SKILL_BY_KEY[key]
    if not e then return L(TEXT.pick) end
    local who = e.branch.group == "host" and TEXT.forHost or TEXT.forCrew
    local state = skillState(key)
    return string.format("%s %s - %s (%s)\n%s\n%s  -  %s", L(e.branch.name), ROMAN[e.rank] or tostring(e.rank),
        L(e.skill.label), L(who), L(e.skill.text), string.format(L(TEXT.cost), fmtCredits(skillPrice(key))),
        L(TEXT.state[state]))
end

function refreshTree(st)
    if not st or not st.nodes then return end
    local left = pointsLeft()
    setText(live(st.pointsText), string.format(L(TEXT.points), totalPoints(), MAX_POINTS, left))
    local rb = live(st.respec)
    if rb then setText(readProp(rb, "TxtMain"), L(TEXT.respec)) end
    for _, h in ipairs(st.headers or {}) do setText(live(h.w), L(h.text)) end
    for key, en in pairs(st.nodes) do
        local b = live(en)
        if b then
            local e = SKILL_BY_KEY[key]
            setText(readProp(b, "TxtMain"), L(e.skill.label))
            local state = skillState(key)
            local filled = state == "owned"
            if readProp(b, "filledButton") ~= filled then
                pcall(function() b.filledButton = filled end)
                pcall(function() b:PreConstruct(false) end)
                setText(readProp(b, "TxtMain"), L(e.skill.label))
            end
            pcall(function() b:SetRenderOpacity(state == "locked" and TREE.lockedOpacity or 1.0) end)
        end
    end
    local info = st.selected and skillInfo(st.selected) or L(TEXT.pick)
    if st.msg then info = (st.selected and (info .. "\n") or "") .. st.msg end
    setText(live(st.info), info)
end

-- v0.3: first click selects (details), a click on the selected skill buys it
function selectSkill(page, key)
    local st = ST.pages[pageKey(page) or ""]
    if not st then return end
    st.confirmRespec = false
    if st.selected == key then
        st.msg = buySkill(page, key)
    else
        st.selected, st.msg = key, nil
    end
    refreshTree(st)
    dlog("TREE: %s clicked (%s)%s", key, skillState(key), st.msg and (" - " .. st.msg) or "")
end

function clickRespec(page)
    local st = ST.pages[pageKey(page) or ""]
    if not st then return end
    st.selected = nil
    st.msg = respec(page, st)
    refreshTree(st)
end
