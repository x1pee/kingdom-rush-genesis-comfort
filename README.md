# Kingdom Rush Genesis Comfort 1.0.0

A Lua mod for the Windows version of Kingdom Rush 6 Genesis. Tested with v3.00.018 at 3440 × 1440. It uses the game's own Lua extension point, UI textures and localized balance data.

## Installation

1. Close the game and back up your profile in `%APPDATA%\kingdom_rush_genesis`.
2. Copy `GenesisComfort.lua` into that folder.
3. Edit `settings.lua` and add or replace these entries inside the existing settings table. Keep one entry per key. If a custom script is already installed, back it up first. The game loads one custom script at startup.

```lua
["custom_script"] = "GenesisComfort";
["adv_no_letterbox"] = true;
["fullscreen"] = false;
["borderless"] = true;
["vsync"] = true;
["fps"] = 200;
["key_hero_1"] = "1";
["key_hero_2"] = "2";
["key_pow_1"] = "q";
["key_pow_2"] = "w";
["key_pow_3"] = "e";
["key_wave"] = "f";
["key_wave_info"] = "i";
```

Launch normally. The mod fits a borderless window to your display, enables VSync and saves a 200 FPS target. Actual frame rate depends on your display and system.

## In battle

- Press **1** or **2** to select a hero without moving the camera. Tap the same key again to deselect. Holding a key does not toggle the selection repeatedly.
- Left-click the ground to move. Right-click the ground to stop on enemy contact. Right-click an enemy to prioritize it while the game permits the attack.
- To plot a route, give a hero a regular move order, then **Shift + left-click** each additional ground destination. Add up to 12 points. The gold diamond marks the current leg, green diamonds mark the next stops. The route continues when you deselect the hero. An accepted new move or attack order replaces the route.
- **3** through **9** toggle selection of living reinforcement squads. Their numbers appear beside the summoning ability. Right-click to move the squad. Shift routes apply to heroes only.
- Use **Q**, **W** and **E** for unlocked powers. **F** starts a wave and **I** opens wave information.
- Hover over an attack, skill or talent in the hero panel for its description and numeric effects. The panel uses the game's own skill frames, portrait, stat widgets and localized text. It shows cooldowns, locked skills and passive effects. The green ellipse shows engagement range. The red marker identifies a priority target.
- Power tooltips show base effects and the live cooldown countdown. The FPS readout measures rendered frames in battle.

## Removal

Close the game, remove `GenesisComfort.lua`, and restore your backed-up settings. Keep your current save slots to retain progress.
