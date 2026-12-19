# Skill Tree — Species: Unknown

A **crew skill tree** for *Species: Unknown*, opened from a new button in the Escape menu,
next to **CHALLENGES**. Third mod of the series, after
[Allied Defense](https://www.nexusmods.com/speciesunknown/mods/22) and
[LightSense](https://www.nexusmods.com/speciesunknown/mods/21).

> **UE4SS Lua**, no Unreal Engine tooling required.
> Author: **Remilulz_91** — © 2026 Remilulz_91, all rights reserved.

## Status

**In development — no release yet.** Current step: v0.1, the **Skills** button in the Escape menu
(under *Challenges*) and an empty page. Diagnostic: `mods/SkillTreeDiag` (read-only, v0.3).

The mod's texts follow the game's language: French when the game is in French, English otherwise
(read from the game's own *Challenges* button every time the menu opens; `language` in
`config.lua` to force `"en"` or `"fr"`).

## Design goals

*Species: Unknown* is an FPS, not a roguelike: the tree must specialise the crew, not make it
overpowered.

- **One tree for the crew**, chosen by the host (only the host needs the mod in multiplayer).
- **Small bonuses** (+5 to +15 % per skill), never a new ability that changes how the game plays.
- **Fewer points than skills**: you pick a specialisation, you never unlock everything.
- **Points earned per successful mission** (extraction), not per kill.
- **Edited in the lobby / ship only**; read-only during a mission. Free respec in the lobby.
- **Host-side effects only** in v1 (what the server decides: health, damage...).
- Kill switch in `config.lua`, saved in the mod's own file (the game's save is never touched).

## Project layout

```
mods/SkillTree/        the mod
mods/SkillTreeDiag/    read-only diagnostic (moved to archive/ once the mod works)
tools/                 install.bat (copy), install-dev.bat (link), uninstall.bat, find-mods.bat
media/                 Nexus Mods pictures
```

## Diagnostic (SkillTreeDiag)

Install with `tools\install-dev.bat`, launch the game. The log is written next to the mod:
`ue4ss\Mods\SkillTreeDiag\SkillTreeDiag_<date>.log` (the project folder with install-dev).

| Keys | Action |
|---|---|
| Alt+F5 | UI scan: every widget on screen (tree) + menu-like widget classes |
| Alt+F6 | Stats scan: players, movement, player state, controller, game mode / state, game instance |
| Alt+F7 | Monitor ON/OFF: widgets entering / leaving the screen (auto dump once per class) |
| Alt+F8 | Hooks ON/OFF: gamepad navigation of the open menu (v0.3; `hookGame = true` for the mission flow) |
| Alt+F9 | Navigation dump of the open Escape menu (WanaCross, Challenges vs Skills button) |
| Alt+F3 | Marker in the log |
| Alt+F2 | Summary (hook calls, widget classes seen) |

## Changelog

_No release yet._ Development versions:

- **0.1.2** — gamepad: the menu's navigation (WanaCross) keeps its own button list and its own
  neighbours and ignores the engine's navigation. Our buttons are now registered with it
  (SetupWidget + NotifyUIChanged on the menu's interaction component), linked as WanaCross
  neighbours (Challenges ↔ Skills ↔ next button), and Back gets the focus when the page opens.
- **0.1.1** — in a mission the game builds a new Escape menu every time it opens: the mod now
  forgets the menus that are gone. Gamepad, first attempt: our buttons copy the Challenges
  button's navigation blocks and get explicit Up / Down links (Challenges ↔ Skills ↔ next button).

- **0.1.0** — Skills button in the Escape menu, right under Challenges (a new instance of the
  game's own menu button, same look, mouse and gamepad), opening an empty page whose frame,
  title and separators are copied from the Challenges page; Back brings the menu back, and
  reopening the menu always shows the menu. Event-driven: nothing runs while the menu is closed
  (hooks on the menu opening and on button clicks, no scan of the game's widgets).

## Copyright and license

© 2026 **Remilulz_91** ([@Remilulz91](https://github.com/Remilulz91)). **All rights reserved.**

This project (code, configuration, documentation and release files) is the property of its author.
No open-source license is granted. You may download the releases and use the mod for your own games,
but you may **not**, without the author's prior written permission:

- copy, modify, redistribute or re-upload this project or any part of it (on Nexus, GitHub,
  Thunderstore, Discord or anywhere else), including in modpacks;
- claim it as your own, remove or change the author credit, or publish a "fork" / derivative mod;
- sell it or use it for any commercial purpose.

**Want to help?** Contributions, bug reports and ideas are welcome: contact the author first
(GitHub issue or [@Remilulz91](https://github.com/Remilulz91)). Any accepted contribution becomes
part of this project and is published only through this repository.
