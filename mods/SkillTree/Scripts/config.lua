-- SkillTree - configuration
-- Edit then restart the game. Every value has a default in core.lua.

return {
    enabled = true,          -- false: the mod does nothing (no button, no page)

    -- Language of the mod's texts: "auto" (follows the game: read from its own CHALLENGES
    -- button), "en" or "fr"
    language = "auto",

    -- Gamepad: register our buttons with the menu's navigation (v0.1.1, first attempt)
    gamepadNav = true,

    -- Logs (SkillTree.log next to the mod). debugLogs: details + timings ("PERF" lines)
    debugLogs = false,
}
