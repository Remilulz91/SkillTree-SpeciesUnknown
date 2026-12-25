# Skill Tree — Species: Unknown

A **crew skill tree** for *Species: Unknown*, opened from a new button in the Escape menu,
next to **CHALLENGES**. Third mod of the series, after
[Allied Defense](https://www.nexusmods.com/speciesunknown/mods/22) and
[LightSense](https://www.nexusmods.com/speciesunknown/mods/21).

> **UE4SS Lua**, no Unreal Engine tooling required.
> Author: **Remilulz_91** — © 2026 Remilulz_91, all rights reserved.

## Status

**In development — no release yet.** All 13 skills work and were tested in solo (v0.9).
Multiplayer tests (a friend without the mod in the host's game) come before v1.0.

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
- **Only the host needs the mod**: Crew skills change what the host's game decides for everyone
  (health, damage taken, weapon damage); Host skills change the host's own character and weapons.
- Kill switch in `config.lua`, saved in the mod's own file (the game's save is never touched).

## The tree

Two groups, never mixed: **Crew** bonuses apply to every player (values the host's game decides
for everyone), **Host** bonuses to the host only (values each player's own game computes).
Skills of a branch unlock in order; each costs **1 point + U.Credits** (2 000 / 4 000 / 7 000 /
10 000 by rank, inside the game's own upgrade prices). **1 point per successful mission, 8 at most**
for 13 skills: you pick a specialisation. Respec in the lobby gives the points back, not the credits.

| CREW — Survival | CREW — Combat | HOST — Mobility | HOST — Weapons | HOST — Stamina |
|---|---|---|---|---|
| Max HP +10 | Damage +5% | Speed +4% | Spread -10% | Recovery +15% |
| Damage taken -5% | Damage +5% | Speed +4% | Max ammo +15% | Use -10% |
| Max HP +10 | | | | Slide +10% |
| Damage taken -5% | | | | |

## Points, purchases, save

- **1 point per successful mission**, 8 at most: the host's game ends the mission
  (`FinishGame(Multi)`) with the contract's objective met (kill, destroy the area, capture, extract
  the data). A capture where the specimen is killed, a death or a game over gives nothing.
- **Unlocking**: in the lobby (aboard the ship), click a skill to see it, click it again to unlock
  it: 1 point + its U.Credits, taken from the game's wallet (refused if the wallet does not go down).
- **Reset points** (button next to the points): click twice; every skill becomes a point again,
  the U.Credits are not refunded.
- **Another player's game**: the tree is read-only (the host's tree applies).
- Saved in `ue4ss\Mods\SkillTree\skills.txt`, never in the game's save.
- Tests: `testPoints = N` in `config.lua` adds N points (not saved), `resetSkills = true` starts
  every launch from nothing.

## How each skill works

| Skill | Who | What the mod changes |
|---|---|---|
| Max HP +10 / +20 | Crew | Every crew member's max health (and health), set when his character is created |
| Damage taken -5% / -10% | Crew | The cut part of each hit is given back right after it (see Known limits) |
| Damage +5% / +10% | Crew | The host's copy of every weapon (the host's game applies every hit of the crew) |
| Speed +4% / +8% | Host | Walk and sprint speed (walk 187 -> 202, sprint 450 -> 486), kept on every sprint change |
| Spread -10% | Host | The spread values of the host's weapons, before each shot and on pick-up |
| Max ammo +15% | Host | Magazine and reserve of the host's weapons (pistol 30 / 60 -> 35 / 69) |
| Recovery +15% / Use -10% | Host | How fast the host's stamina comes back / runs out |
| Slide +10% | Host | The host's sliding speed (650 -> 715) |

## Known limits

- **Damage taken -5% / -10%:** the game ignores a lowered damage value, so the mod gives the
  cut part back right after the hit. A hit that kills is therefore not reduced: with 48 HP, a
  50 damage hit kills even though 47.5 would have left the player alive. Only "just lethal"
  hits are concerned; to look at again if players report it.
- **Speed (Mobility) is a Host skill:** each player's own game moves his character (the game
  rewrites the walk speed on every sprint), so the host's mod can only speed up the host. The
  branch moved from Crew to Host in 0.5.11.
- **Weapons branch is a Host skill:** a shot is aimed and the magazine kept on each shooter's own
  machine, so the host's mod can only change the host's weapons. A weapon the host drops gets its
  game values back when another player fires it.
- **Electric gun:** its single charge stays 1 with Max ammo +15% (2 would double the weapon); its
  reserve goes 3 -> 4.
- **Slide +10%:** the value is changed (650 -> 715), but the difference is hard to see in game.
- **Max HP, other players (to test):** their game raises their health from 100 to 120 when it
  receives the host's value, which may show the game's healing flash on their screen once,
  when they land.

## Project layout

```
mods/SkillTree/        the mod
archive/SkillTreeDiag/ read-only diagnostic used to build the mod (not installed, not released)
tools/                 install.bat (copy), install-dev.bat (link), uninstall.bat, find-mods.bat
media/                 Nexus Mods pictures
```

## Diagnostic (SkillTreeDiag)

Kept in `archive/` since v0.9.0. To use it again, copy `archive\SkillTreeDiag` into `mods\`, then
install with `tools\install-dev.bat` and launch the game. The log is written next to the mod:
`ue4ss\Mods\SkillTreeDiag\SkillTreeDiag_<date>.log` (the project folder with install-dev).

| Keys | Action |
|---|---|
| Alt+F5 | UI scan: every widget on screen (tree) + menu-like widget classes |
| Alt+F6 | Stats scan: players, movement, player state, controller, game mode / state, game instance |
| Alt+F7 | Monitor ON/OFF: widgets entering / leaving the screen (auto dump once per class) |
| Alt+F8 | Hooks ON/OFF: gamepad navigation of the open menu (v0.3; `hookGame = true` for the mission flow) |
| Alt+F9 | Navigation dump of the open Escape menu (WanaCross, Challenges vs Skills button) |
| Alt+F1 | Page animation spy ON/OFF: the menu's animations, page switches and per-frame opacity / movement (v0.4) |
| Alt+F12 | Layout dump of the page on screen: viewport, DPI scale, sizes, positions, anchors, fonts (v0.5) |
| Alt+F3 | Marker in the log |
| Alt+F2 | Summary (hook calls, widget classes seen) |

## Changelog

_No release yet._ Development versions:

- **0.9.1** — fix: Recovery +15% could be applied twice on a mission character (0.015 -> 0.01725
  -> 0.01984): the stamina records were all cleared 2 s after a character appeared, after the
  bonus. Only the new character's (or weapon's) record is dropped now, when it is created.
  TMP and revolver verified (TMP 40 / 120 -> 46 / 138, revolver 8 / 16 -> 9 / 18).
- **0.9.0** — clean-up before v1: SkillTreeDiag moved to `archive/` (no longer installed or
  released); test logs off by default (`sprintProbe` off, speed check at 30 s only with
  `debugLogs`, 5 damage taken lines instead of 20). README: status, how each skill works, known
  limits.
- **0.8.2** — Max ammo +15%: a count of 2 or more gets at least +1 once rounded (electric gun
  reserve 3 -> 4; its single charge stays 1). Every weapon verified on pick-up: laser 50 -> 57,
  flamethrower 60 -> 69, cryo 50 -> 57, rifle 30 -> 35, SMG 40 -> 46, shotgun 5 -> 6.
- **0.8.1** — Weapons branch: the host's weapons are also changed when picked up
  (GrabNewWeapon), as the laser and the flamethrower never went through Fire / CE_OnFire. Their
  ammo-like values are logged once per weapon class ("AIMPROBE").
- **0.8.0** — Stamina branch (host's own character): Recovery +15% (StaminaIncreaseSpeed),
  Use -10% (StaminaDecreaseSpeed), Slide +10% (SlidingSpeed), kept before each UpdateStamina /
  SlideMovement / BPI_Sliding_StartSliding (new raw values changed again). First changes logged
  ("STAMINA").
- **0.7.0** — tree reorganised (13 skills): Combat keeps Damage +5% / +5% (the host's game
  applies the crew's hits, proven: a moray received 14.70 from a 14 → 14.70 pistol); Spread -10%
  and Max ammo +15% moved to a new Host branch, Weapons (aimed and kept on each shooter's own
  machine). They are applied to the host's own weapons just before each shot (Fire / CE_OnFire),
  given back if another player picks the weapon up. Hit probe off by default.
- **0.6.4** — hit probe: the engine's damage functions are not used for monsters. At the first
  hit on a kind of monster, its own damage / health / hit functions are hooked and their first
  calls logged with their values.
- **0.6.3** — hit probe on the engine's damage functions (ApplyDamage, ApplyPointDamage,
  ApplyRadialDamage): the damage the game really sends for the first 8 weapon hits.
- **0.6.2** — weapon damage also raised 2 s after the host's game creates a weapon (for the
  weapons that may not go through HitActor: flamethrower, laser, electric, cryo). Hit probe logs
  every number of the target that changed (the monsters' health is not under the usual names).
- **0.6.1** — hit probe (`hitProbe`): the first 6 weapon hits log the target's health before
  and after, to prove the raised damage is the one dealt.
- **0.6.0** — Combat: Damage +5% / +10%. Hits are applied by the host's game
  (HitActor(Server) / HitActorMultiple(Server)) with its copy of the weapon's Damage, raised just
  before each hit (new raw values after an upgrade or a new weapon raised again): the whole crew
  gets it. First 3 changes per weapon class logged ("WEAPON").
- **0.5.11** — Mobility moved from the Crew group to the Host group (next to Stamina): the host's
  mod can only speed up the host. Its texts say so; the page shows 2 Crew and 2 Host columns.
- **0.5.10** — fix: B / Backspace did nothing after the menu had been closed with Escape while
  the Skills page was open (that old menu stayed marked open and could be picked instead of the
  one on screen). The back key now looks for the open page whose menu is on screen.
- **0.5.9** — timers on the game's own thread: `ExecuteWithDelay` and `LoopAsync` ran their
  callback on another thread sharing the hooks' Lua memory, which can crash the game in
  UE4SS.dll when both run at once (seen in MysteryContract v0.4.0). Delays and loops now use
  `ExecuteInGameThreadWithDelay` (a loop schedules its next step at the end, even after an
  error); older UE4SS without it keep the old timers. The log says which ("TIMERS: ...").
  Same delays and intervals as before.
- **0.5.8** — speed kept on the fly: the game rewrites the walk speed on every sprint start /
  stop (sprint 450, walk back to 187), so the raw value is raised before each TrySprint /
  StopSprint / CheckWalkSpeed (walk 202, sprint 486 at +8%). Host's own character only.
- **0.5.7** — sprint probe watches the movement speed itself (changes of 1 or more).
- **0.5.6** — fix: the game closed after landing. The 0.5.5 sprint probe queued a timer on every
  StopSprint call (the game calls it about every frame); it now reads at once and queues nothing.
- **0.5.5** — speed verified (187 -> 202, kept 30 s later): DesiredWalkSpeed is raised directly,
  SpeedMultiplier / WalkSpeedMultiplier left alone. Sprint probe logs sprint state changes only.
- **0.5.4** — speed: neither SpeedMultiplier nor WalkSpeedMultiplier moved the walk speed (187).
  Plan B raises DesiredWalkSpeed, plan C the movement's MaxWalkSpeed; sprint probe and a check
  30 s after landing in the log.
- **0.5.3** — speed: OnRep_SpeedMultiplier called again (the flash was health), and plan B
  (`speedPlanB`): WalkSpeedMultiplier raised when the walk speed has not moved 0.5 s later.
- **0.5.2** — the green flash after landing was the game's healing effect (Health raised to the
  new max): max HP is now set as soon as the character is created, without OnRep_Health
  (`healthOnRep`, off), and only in the server's game (game mode present).
- **0.5.1** — no OnRep_SpeedMultiplier call on the host (`speedOnRep`, off): a green flash
  showed after landing. Walk speed logged again 0.5 s after the change.
- **0.5.0** — Speed +4% / +8%: SpeedMultiplier of every crew member's character (the game's
  own replicated value, 1 outside its QA debug), applied by the host. Known limit noted for
  damage taken.
- **0.4.1** — Damage taken -5% / -10%: cut in the host's `CheckDamage`, the one function every
  hit goes through (zombies, specimen, explosions), with a health refund if the game ignores the
  lowered value. `traceDamage` off by default; the first 20 hits are logged ("ARMOR").
- **0.4.0** — first effects: Survival's Max HP +10 / +20 on every crew member's mission
  character, applied by the host's game only (2 s after the character appears, checked again
  5 s later). Damage taken -5% is not applied yet: `traceDamage` logs the damage path to find
  where to cut it.
- **0.3.4** — a mission counts when it ends with the contract's objective (AccomplishedType =
  Contract.ContractType): a capture where the specimen is killed gives no point. `missionDump`
  is off by default.
- **0.3.3** — the end-of-mission dump also logs enum names and the members of the contract and
  of the end data: AccomplishedType turned out to be how the mission ended (killed / captured),
  not a success flag.
- **0.3.2** — `missionDump`: at the end of a mission, the game state and game mode values are
  logged (and those that change 3 s later), to tell a failed capture from a success.
- **0.3.1** — an unlocked skill is tinted green (`ownedColor`; the game's "filled" button style
  looked the same as the others). The B / Backspace hook ignores the game's keys once the menu
  has been closed with the Skills page open.
- **0.3.0** — points, purchases, respec and save: 1 point per successful mission (host), skills
  unlocked in the lobby for 1 point + U.Credits (the game's AddAndSave_MoneyMonunt, checked on
  the wallet), Reset points button (points back, credits not refunded), read-only in another
  player's game, `skills.txt`; `testPoints` / `resetSkills` for tests. No effect in the game yet.

- **0.2.6** — `showWallet` option: the U.Credits wallet (top right) stays visible on the Skills page
  by default (skills cost U.Credits); `false` hides it like the game's other pages.
- **0.2.5** — page size copied from the game (measured with SkillTreeDiag v0.5): the Skills page
  fills the same area as Challenges (no margin of its own), the columns share the width in
  proportion (crew 3/4, host 1/4, every column the same width, no fixed width) so it follows any
  resolution and aspect ratio; skill buttons 80 high (like Tutorials), font 22 (like the menu),
  footer placed like the Challenges one.
- **0.2.4** — transitions copied from the game (measured with SkillTreeDiag v0.4 on Challenges and
  Tutorials): a pure opacity fade, no movement — out 0.15 s, pause 0.05 s, in 0.15 s, linear
  (`animOutSeconds`, `animDelaySeconds`, `animInSeconds`).
- **0.2.3** — page transitions like the game's, both ways (~0.6 s): the page you leave fades out
  (`animOutSeconds`, 0.25 s), then the next one fades in with a short slide (`animInSeconds`,
  0.35 s). The game's own FadeIn, played whole on the way back, took ~3 s: no longer used.
- **0.2.2** — the Skills page fills the screen like the game's own pages (margins `pageMargins`,
  title on the left, bigger skills and texts), fades and slides in when it opens, and the main page
  plays its own animation when it comes back. Gamepad: the columns can really be crossed now (the
  menu button's own "Right Block" was applied again on every construct: cleared on the button).
- **0.2.1** — gamepad: the skills no longer copy the menu buttons' blocked "right" direction, so
  the columns can be crossed. Like the Challenges page, no Back button any more but the game's
  footer indicators (B BACK / A SELECT on a gamepad, keys on a keyboard, clickable); gamepad B
  and Backspace close the page. The gamepad starts on the first skill.
- **0.2.0** — the tree on the Skills page: Crew (Survival, Combat, Mobility) and Host (Stamina)
  side by side with a separator, the points line, every skill as a game menu button (mouse and
  gamepad), owned / next / locked looks, and the selected skill's details (effect, who gets it,
  cost, state). Display only: points, purchases and effects come next.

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
