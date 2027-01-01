# Genesis Expeditions 0.8.1

Balance update for Kingdom Rush Genesis 3.00.018 on Windows. The campaign uses the original roster, towers, spells, upgrades and menus. The wave adjustments, Comfort controls and lower hero panel remain. No extra menus or hotbar are required.

## Install on Windows

Extract the [complete source archive](https://github.com/x1pee/kingdom-rush-genesis-comfort/archive/refs/tags/expeditions-v0.8.1.zip). Launch your copy of the game at least once, create a save, then close the game. Back up your profile before installing. Choose the installation that matches how you launch the game.

* **Normal game shortcut** — follow the [profile instructions](../README.md#installation) with `expeditions/build/GenesisComfort.lua`. This replaces the previous custom script in the active game profile. Keep your save slots and settings.
* **Expeditions shortcuts** — open PowerShell in the extracted `expeditions` folder and run the command below with your game directory. This installer updates separate profiles only. Existing profiles keep their saves. New profiles start with copies of available slots. If you play both ways, update both installations.

```powershell
.\install.ps1 -GameDirectory "W:\Games\Kingdom Rush Genesis"
```

Open `outputs\Expeditions` in the parent folder. **Кампания** runs the campaign. The ten standalone scenarios remain available through their own shortcuts. **Выбор сложности** provides four difficulty variants. Custom maps load only in their dedicated profiles. Progress from a separate profile stays there.

## Changes in 0.8.1

Automatic approaches now stop or turn back if an isolated target gains support or the route becomes unsafe. A second attacker can trigger a retreat while a hero is blocking someone else. The controller checks the return position for lethal melee hits and discards expired attack windows. Manual orders and holds retain priority. Rest acceleration uses the last damage time, including when a hit lands late in a long frame.

## Hero movement

All 15 original heroes get local movement assistance in battle. Eight ranged profiles use the hero's attack band and reposition between shots. Seven melee profiles react after a hit and time their return against the next swing. A fighter can stay to block, counter or use an area attack. The controller checks nearby enemies, terrain and recent damage. It prioritizes recovery at low health and waits for a higher health threshold before returning.

A learned hammer can lead into a short approach against an isolated target with a way out. Ordinary hits, skill triggers, stuns and cooldowns still belong to the game. The controller positions heroes for those abilities and gives them time to cast. It does not force a hit or guarantee survival.

A manual target or Shift route has priority. **S** (Russian **Ы**) stops movement and holds that hero in manual mode until a new movement or target order. Once a regular move finishes, the destination becomes the home position. Selecting or deselecting a hero alone does not interrupt an order.

Movement references include [attack timing](https://liquipedia.net/dota2/Attack_Animation) and [ranged positioning](https://www.dotafire.com/dota-2/guide/general-positioning-guide-14891).

## Recovery

The green number on the selected hero's health bar is current passive HP per second. A hero's base rate scales with level. Allies including soldiers, summons and reinforcements recover during combat. After five simulation seconds without taking damage they gain five times the normal rate while wounded. A hit immediately returns them to their base rate. Movement and attacks alone never reset the timer. Full health and death discard stored fractions. Healing spells stay separate.

Level 3 and 4 knight barracks improve recovery for wounded soldiers who are holding a target. Elven barracks at those levels improve recovery after disengaging. Standard enemies gain 0.03 to 1.2 HP per second. Bosses gain 0.6 to 8. Neither group receives the allied rest bonus.

## Window

The Windows borderless client spans the desktop with one extra pixel on each side to avoid an exact display-size match. VSync stays on. This is a workaround for intermittent black frames. Physical display behavior is unverified. For exact desktop dimensions, create an empty `ComfortExactSize.txt` in the relevant game profile and relaunch.

## Offline verification

Run from this directory using 64-bit Python and a trusted local installation.

```powershell
python -B -X utf8 build.py
python -B -X utf8 tests/hotfix.py "<game directory>"
python -B -X utf8 tests/navigation.py "<game directory>"
1..4 | ForEach-Object { python -B -X utf8 levels/test_balance.py "<game directory>" --difficulty $_ }
```

The checks load the packaged Lua script with a simulated window and battle state and read the installed balance data. The navigation check loads the installed grid and pathfinder for 24 campaign maps. Each of the 15 hero profiles starts at eight predetermined land positions per map. A case passes when an injured hero gets a legal, distance-increasing retreat destination. These 2,880 route checks do not measure survival in live battles. The duel check models one slow pursuer on open ground for 20 seconds per hero and counts completed attacks. It does not simulate an entire wave or predict win rates. The wave checks validate schedules without playing levels. Prior battle reports and source files for disabled features describe older releases. Only the modules listed in `build.py` are linked into this build.

This independent mod requires the original game. No game executable, original game archive, ripped artwork or audio is included. The two optional map backgrounds were generated with OpenAI image tools.
