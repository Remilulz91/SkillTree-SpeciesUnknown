-- SkillTreeDiag - configuration (v0.5)
-- READ-ONLY diagnostic: nothing in the game is modified.
--
-- Goal: find what the SkillTree mod needs before writing it:
--   1. the Escape (pause) menu widget, its CHALLENGES button and the page that button opens;
--   2. the player / crew stats the host controls (health, damage, revive...) and whether
--      they are replicated (multiplayer: only the host has the mod);
--   3. the moment a mission ends (success / extraction), to grant skill points.

return {
    -- Game classes (found by AlliedDefense / LightSense)
    playerBaseClass   = "BP_ParentCharacter_C",
    gameInstanceClass = "BP_MyGameInstance_C",

    -- Keys (UE4SS Key enum) + modifier ("CONTROL", "SHIFT", "ALT" or nil).
    -- ALT: AlliedDefense uses Ctrl+F6..F11, LightSense Alt+F10/F11 only.
    modifier = "ALT",
    keys = {
        summary = "F2",  -- hook call counts + widget classes seen
        marker  = "F3",  -- numbered marker in the log (to tag your in-game actions)
        ui      = "F5",  -- dump every widget on screen (tree: buttons, texts) + menu-like widget classes
        stats   = "F6",  -- dump players, movement, player state, controller, game mode / state, game instance
        monitor = "F7",  -- widget tracker ON/OFF: logs widgets entering / leaving the screen
        hooks   = "F8",  -- function spy ON/OFF (turn it OFF before leaving a mission!)
        nav     = "F9",  -- v0.3: gamepad navigation dump (WanaCross) of the open Escape menu
        anim    = "F1",  -- v0.4: page animation spy ON/OFF (open the Escape menu first)
        layout  = "F12", -- v0.5: layout dump of the page on screen (sizes, positions, anchors, fonts)
    },

    -- UI ----------------------------------------------------------------
    -- Widget class names (lowercase Lua patterns) treated as "menu-like": listed by the UI scan
    -- even when not on screen, auto-dumped by the monitor, spied by the hooks.
    uiClassPatterns = { "pause", "menu", "escape", "esc", "ingame", "challenge", "defi", "quest",
                        "mission", "option", "setting", "achievement", "objective", "skill", "perk" },
    treeMaxDepth   = 30,   -- widget tree depth (v0.1: 12 cut the pause menu buttons at depth 13)
    treeMaxLines   = 2000, -- per dumped widget
    -- v0.2: nested user widgets whose class matches are dumped too (props + functions, once)
    classDumpPatterns = { "pausemenu_mainpage", "pausemenu_challengepage", "mainbutton", "multipagewidget",
                          "challengegradebutton", "sidequest" },
    dumpWidgetClass = true, -- UI scan / monitor: also dump the Blueprint class (props + functions)

    -- Monitor -----------------------------------------------------------
    -- v0.1 went through the 4 000 widgets of the game every 500 ms: now every 2 s, timed
    monitorIntervalMs = 2000,
    slowTickMs = 30,           -- log "SLOW monitor tick" above this duration
    autoDumpOnScreen  = true,  -- a widget that appears on screen is dumped (once per class)
    logNewClasses     = true,  -- first instance of every widget class (created, even off screen)

    -- Stats -------------------------------------------------------------
    -- Property / function names highlighted with "**" in the dumps (lowercase Lua patterns)
    highlightPatterns = {
        "health", "hp", "life", "stamina", "sprint", "speed", "walk", "run", "jump", "fall",
        "damage", "dmg", "armor", "armour", "resist", "protect", "revive", "rescue", "down", "dead",
        "death", "heal", "medic", "bleed", "oxygen", "o2", "battery", "energy", "power", "carry",
        "weight", "inventory", "slot", "reload", "ammo", "recoil", "spread", "regen", "max",
        "credit", "money", "xp", "exp", "level", "rank", "score", "mission", "challenge", "reward",
        "success", "extract", "complete", "upgrade", "save",
    },
    -- CharacterMovementComponent values logged for every player
    movementProps = { "MaxWalkSpeed", "MaxWalkSpeedCrouched", "MaxAcceleration", "JumpZVelocity",
                      "GravityScale", "MaxStepHeight", "AirControl" },
    -- Try to tag replicated properties ([NET]) through the property flags (CPF_Net).
    -- v0.1: no property tagged (flag API missing?); v0.2 also tries GetPropertyFlags.
    tagReplicated = true,
    -- v0.2: player weapons dumped (damage values): these player properties hold weapons
    weaponProps = { "Weapon", "WeaponHolster", "OldWeapon", "LastHandGunWeapon", "ToolActor" },

    -- Hooks -------------------------------------------------------------
    -- v0.2: menu-like classes NOT spied (the settings page alone filled the 120 hooks in v0.1)
    uiHookClassExclude = { "settings", "glossary", "debug", "padcontrols", "sideques", "lastplayers" },
    -- Menu-like widget functions spied (button clicks are "BndEvt__..." functions)
    uiHookPatterns = { "bndevt", "click", "press", "open", "close", "show", "hide", "select",
                       "back", "resume", "quit", "challenge", "menu", "toggle", "switch", "page" },
    -- Game mode / state / controller / player functions spied (mission flow + stats)
    gameHookPatterns = {
        "end", "extract", "success", "complete", "win", "fail", "reward", "result", "mission",
        "score", "xp", "exp", "level", "challenge", "dead", "death", "die", "revive", "respawn",
        "damage", "heal", "credit", "money", "travel", "lobby", "return",
        -- v0.2: mission end seen in the game state (FinishGame, SetEndState, SetUpEndData...)
        "finish", "endstate", "enddata", "endscore", "pretravel", "grade", "promot",
    },
    -- Never hooked: per-frame / very frequent functions
    hookExclude = {
        "^executeubergraph", "^receivetick$", "^userconstructionscript$", "tick", "^preconstruct$",
        "^construct$", "dispatch__delegatesignature$", "^get", "^bpi_footsteps", "sound$",
        "^onmouse", "^ondrag", "^onpaint", "^onfocus", "^onkey", "anim",
    },
    -- v0.3: mission end found in v0.2 -> game hooks off, the hooks spy the gamepad navigation
    hookGame = false,
    -- functions of the menu's WanaCross interaction component (gamepad pointer) and of the
    -- menu / main page that look like navigation
    navHookPatterns = { "nav", "focus", "hover", "select", "button", "move", "dir", "activate",
                        "register", "setup", "input", "cross", "widget", "target", "next", "prev" },
    navHookExclude = { "tick", "^executeubergraph", "^bpi_footsteps", "anim" },
    -- v0.4: page animation spy: the menu's page switch is spied and every page of the menu
    -- (and its first two levels of children) is sampled while a switch plays
    layoutDepth = 7,        -- v0.5: widget depth of the layout dump
    animSampleMs = 15,
    animSampleSeconds = 3,  -- sampling stops this long after the last switch
    maxHooks = 150,    -- v0.2: game hooks installed first, menu hooks after
    logHookInstall = false,   -- true: one "HOOK +" line per installed hook
    hookDedupSeconds = 2.0,   -- an identical call is shown again only after this delay
}
