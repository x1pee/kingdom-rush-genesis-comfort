# Genesis Expeditions 0.7.1

Balance hotfix for the Windows version of Kingdom Rush Genesis 3.00.018. The campaign uses the game's own heroes, towers, spells, upgrades and menus. The wave adjustments, Comfort controls and lower hero panel remain. The extra strip, captain selection, companions, field towers, workshop, added spell schools and enemy specializations are absent from this build.

## Install on Windows

Extract the [complete source archive](https://github.com/x1pee/kingdom-rush-genesis-comfort/archive/refs/tags/expeditions-v0.7.1.zip). Launch your copy of the game at least once, create a save, then close the game. Back up your profile before installing. Choose the installation that matches how you launch the game.

* **Normal game shortcut** — follow the [profile instructions](../README.md#installation) with `expeditions/build/GenesisComfort.lua`. This replaces the previous custom script in the active game profile. Keep your save slots and settings.
* **Expeditions shortcuts** — open PowerShell in the extracted `expeditions` folder and run the command below with your game directory. This installer updates separate profiles only. Existing profiles keep their saves. New profiles start with copies of available slots. If you play both ways, update both installations.

```powershell
.\install.ps1 -GameDirectory "W:\Games\Kingdom Rush Genesis"
```

Open `outputs\Expeditions` in the parent folder. **Кампания** runs the campaign. The ten standalone scenarios remain available through their own shortcuts. **Выбор сложности** provides four difficulty variants. Custom maps load only in their dedicated profiles. Progress from a separate profile stays there.

## Healing and display

The green number on the right of a selected hero's HP bar is HP gained per second. It stays visible at full HP. Each of the 15 heroes has a fixed rate between 0.5 and 3.5. The same rate applies during movement, idle time and attacks. Missing fractions accumulate until a whole point can be restored. Full health and death discard the remainder. The native hero rest burst is suppressed. Healing from skills is separate.

The Windows borderless client spans the desktop with one extra pixel on each side to avoid an exact display-size match. VSync stays on. This is a workaround for intermittent black frames. Physical display behavior is unverified. For exact desktop dimensions, create an empty `ComfortExactSize.txt` in the relevant game profile and relaunch.

## Offline verification

Run from this directory using 64-bit Python and a trusted local installation.

```powershell
python -B -X utf8 build.py
python -B -X utf8 tests/hotfix.py "<game directory>"
1..4 | ForEach-Object { python -B -X utf8 levels/test_balance.py "<game directory>" --difficulty $_ }
```

The checks load the packaged Lua script with a simulated window and battle state and read the installed balance data. The wave checks validate schedules, without playing levels. Prior battle reports and source files for disabled features describe older releases. Only the modules listed in `build.py` are linked into this build.

This independent mod requires the original game. No game executable, original game archive, ripped artwork or audio is included. The two optional map backgrounds were generated with OpenAI image tools.
