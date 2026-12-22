-- SkillTree v0.5.11 - Species: Unknown (UE4SS Lua)
-- Author: Remilulz_91
--
-- A crew skill tree opened from a new SKILLS button in the Escape menu, under CHALLENGES.
--
-- v0.3: points (1 per successful mission, 8 at most), purchases in the lobby (1 point +
--       U.Credits), respec, skills.txt save; the host's tree only. No effect in the game yet.
-- v0.2: the tree drawn on the page (crew branches | host branch).
-- v0.1 (step 2 of the roadmap): the button and an empty page.
--   - The button is a new instance of the game's own menu button (WBP_MainButton_C), placed
--     right under CHALLENGES in the pause menu's main page (WBP_PauseMenu_MainPage_C).
--   - The page is built from pieces copied from the game's CHALLENGES page (frame, title,
--     separators) and shown in place of the menu's pages; BACK brings the menu back.
--   - Event-driven (lessons of LightSense 1.0.5 / AlliedDefense 1.4.4): nothing runs while
--     the menu is closed. Work happens only when the pause menu opens (hook) or when one of
--     our buttons is clicked (hook). No FindAllOf, no loop over the game's ~4 000 widgets.
--     The only loop installs the two hooks (a StaticFindObject every 3 s) and stops once done.
--
-- The code is split into several files, loaded in this order into one shared environment
-- (same layout as AlliedDefense): a name set at the top of a file is visible to the files
-- loaded after it, and nothing leaks into other mods.
local VERSION = "0.5.11"
local MOD = "SkillTree"

local FILES = { "core", "skills", "menu", "progress", "tree", "effects" }
local Env = setmetatable({ VERSION = VERSION, MOD = MOD }, { __index = _G })
SKILL_TREE_ENV = Env   -- (each UE4SS mod has its own Lua state: only for tests / debugging)

local function scriptsDir()
    local src = (debug.getinfo(1, "S") or {}).source or ""
    local dirs = { src:gsub("^@", ""):match("^(.*[/\\])") or "", "", "ue4ss/Mods/SkillTree/Scripts/" }
    for _, d in ipairs(dirs) do
        local f = io.open(d .. "core.lua", "r")
        if f then f:close() return d end
    end
    return dirs[1]
end

local dir = scriptsDir()
for _, name in ipairs(FILES) do
    local chunk, err = loadfile(dir .. name .. ".lua", "t", Env)
    if not chunk then
        print("[" .. MOD .. "] " .. name .. ".lua failed to load: " .. tostring(err) .. "\n")
        return
    end
    local ok, errRun = pcall(chunk)
    if not ok then
        print("[" .. MOD .. "] " .. name .. ".lua failed: " .. tostring(errRun) .. "\n")
        if Env.log then pcall(Env.log, "%s.lua failed: %s", name, tostring(errRun)) end
        return
    end
end
