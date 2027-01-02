# Kingdom Rush Genesis Comfort 1.1.3

A Lua mod for the Windows version of Kingdom Rush 6 Genesis. Targets v3.00.018 on ultrawide displays. It uses the game's own Lua extension point, UI textures and localized balance data.

## Expeditions 0.9.9

[Download Expeditions 0.9.9 for Windows](https://github.com/x1pee/kingdom-rush-genesis-comfort/archive/refs/tags/expeditions-v0.9.9.zip) · [Install and play](expeditions/README.md)

Each level IV tower has a fourth three-rank branch in the lower-left slot. All 17 illustrated abilities are packed in the script. Chain lightning returns to its first target on a complete circuit, snipers can pierce a column, and soldiers can trigger a ranger volley. In campaign mode, equip a fourth spell and cast it with Alt+4. The speed button toggles ×1 and ×2. Hero navigation reuses route searches across alternative targets.

Use `expeditions/build/GenesisComfort.lua` for automatic lane defense, attack timing, battle veterancy, recovery on the native health bar and local decision logs. The original tower roster has rank-specific ability timers. Tab toggles the damage leaders. Standalone maps have their own launch shortcuts. [Offline checks](expeditions/tests/hotfix.py) cover all 15 hero templates, movement under pressure, healing and display logic. In Expeditions, commands give a hero 3.5 seconds of manual priority. **S** cancels the command without changing that timer. Innate enemy regeneration and outside healing have separate limits. The root script provides just the standalone Comfort controls and video changes.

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

Launch normally. The mod fits a borderless window to your display, enables VSync and saves a 200 FPS target. Actual frame rate depends on your display and system. On ultrawide displays the loading and main menu backgrounds expand to cover the viewport. The top and bottom of the artwork may be cropped. Controls and logos keep their original scale.

## In battle

- Use **1–9** and **0** for heroes in portrait order. Select a hero without moving the camera. Tap the same key again to deselect. Holding a key does not toggle the selection repeatedly.
- Click the battlefield with the left button to clear your selection without cancelling the current order. Right-click the ground to move directly to a point. Right-click an enemy to prioritize it with a hero.
- Press **S** (Russian **Ы**) to cancel movement, queued waypoints and pursuit. A hero prioritizes the nearest eligible enemy already in range. Reinforcements stop as a squad and resume normal combat.
- To plot a route, give a hero a regular move order, then **Shift + right-click** each additional ground destination. Add up to 12 points. The gold diamond marks the current leg, green diamonds mark the next stops. The route continues when you deselect the hero. An accepted new move or attack order replaces the route.
- Free numbers from **3** through **9** select living reinforcement squads. Heroes have priority, including late arrivals. With five heroes, the first available squad key is **6**. Their numbers appear beside the summoning ability. Right-click to move the squad. Shift routes apply to heroes only.
- Use **Q**, **W** and **E** for unlocked powers. For expanded power bars, use **Alt + 4–9, 0, minus or equals** for slots 4–12. This works with controls using the game’s standard portrait order and power button callbacks. **F** starts a wave and **I** opens wave information.
- Hover over an attack, skill or talent in the hero panel for its description and numeric effects. The panel uses the game's own skill frames, portrait, stat widgets and localized text. It shows cooldowns, locked skills and passive effects. Green marks the outer range of the basic attack. For heroes with a minimum firing distance, a gold inner ellipse marks the near limit of ranged attacks. Hover over the sword for melee reach. The red marker identifies a priority target.
- Power tooltips show base effects and the live cooldown countdown. The FPS readout measures rendered frames in battle.

## Removal

Close the game, remove `GenesisComfort.lua`, and restore your backed-up settings. Keep your current save slots to retain progress.

The 1.1.3 window extends one pixel past each horizontal edge to avoid an exact monitor-sized surface. This workaround for intermittent black frames has only been checked offline. To use exact desktop dimensions, create an empty `ComfortExactSize.txt` in the active profile and relaunch.
