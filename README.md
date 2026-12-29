# Kingdom Rush Genesis Comfort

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

- Select a hero with **1** or **2**. Repeated presses preserve the camera position.
- Left-click the ground to move. Right-click the ground to stop on enemy contact. Right-click an enemy to prioritize it while the game permits the attack.
- **3** through **9** select living reinforcement squads in their assigned slots. The available keys appear beside the summoning ability. Right-click to move the squad.
- Use **Q**, **W** and **E** for unlocked powers. **F** starts a wave and **I** opens wave information.
- Hover over a hero attack, skill or talent for its description and numeric effects. The panel shows cooldowns, locked skills and passive effects. The green ellipse shows engagement range. The red marker identifies a priority target.

## Removal

Close the game, remove `GenesisComfort.lua`, and restore your backed-up settings. Keep your current save slots to retain progress.
