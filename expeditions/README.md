# Genesis Expeditions 0.2.0

A separate, optional campaign overhaul for the Windows version of Kingdom Rush Genesis **3.00.018**. The in-game additions are in Russian. This beta includes a full campaign balance pass, two new maps and seven alternative missions. No story or encounter details below.

## Install on Windows

1. Download the [complete source archive](https://github.com/x1pee/kingdom-rush-genesis-comfort/archive/refs/tags/expeditions-v0.2.0.zip) and extract it to a writable folder. Open the `expeditions` directory. Leave the folder structure intact.
2. Launch your own copy of the game at least once, create a save slot, then close the game. Keep a backup of your saves.
3. In PowerShell, run the following command from this directory. Substitute the folder containing the game executable.

```powershell
.\install.ps1 -GameDirectory "D:\Games\Kingdom Rush Genesis"
```

Open `outputs\Expeditions` in the parent folder. **Кампания** launches the campaign. **Новый уровень 01** and **Новый уровень 02** launch the two new maps. **Дополнительные миссии** contains the other shortcuts.

The installer copies the mod and creates three separate LÖVE profiles on first use, seeded with local slot files and video settings. Later installs leave progress in those profiles intact. The original game directory, settings, save slots and standalone Comfort installation stay unchanged. These shortcuts require the game executable at the location used during setup. If you move the game, run the installer again.

## Controls

**C** opens the command panel. Choose with the mouse or the number keys. The arrow keys turn pages. **T** selects your additional unit, **R** uses its skill. Right-click a valid road to move. Hold Shift to queue more destinations. **S** cancels movement and a left click on the map clears selection. The game keeps running while the panel is open. The earlier [Comfort controls](../README.md#in-battle) remain available.

## Limits of this beta

The two new maps use slots 3 and 6 in their own profile. They use the engine's existing field size. The additional playable units and tower variants work in battle. They do not occupy new collection slots. The campaign alterations target campaign mode. The game’s own hero and tower unlocks still apply.

Tests cover native Windows gameplay at 3440 × 1440, route playback, startup, input and sampled openings. Some automated runs use accelerated simulation and extra lives. The tables in `analysis` contain spoilers. They provide model estimates of difficulty and variety. They cannot establish a win rate or guarantee that every strategy works.

## Removal

Launch the game normally to return to the original profile. To remove the mod, close the game, back up any progress you want to keep, then remove only the mod shortcuts and these three profile folders in `%APPDATA%` — `GenesisExpeditionsCampaign`, `GenesisExpeditionsFrontier` and `GenesisExpeditionsSiege`.

## Development

The package includes the prebuilt Lua file. For a fresh build, run `python -B build.py` with Python 3.10+ and the original Comfort module in the repository root. The optional checks below read local game data using the matching 64-bit LuaJIT library. Run them with a 64-bit Python interpreter.

```powershell
python -B -X utf8 levels/test_balance.py "<game directory>"
python -B -X utf8 heroes/report.py "<game directory>"
python -B -X utf8 heroes/levels.py "<game directory>"
python -B -X utf8 arsenal/test_contracts.py "<game directory>"
```

The optional Windows harness in `qa.py` uses a temporary identity, a private desktop and muted audio. Set `GENESIS_DIR` to the game directory. The input probes use 3440 × 1440, the stock keyboard layout and the Comfort profile settings. For a basic check run `python -B -X utf8 qa.py finalControls tests/controls 3 53000`. Logs and screenshots are local. Never publish saved games or profile configuration.

This independent mod requires a copy of the game. No game executable, original game archive, ripped artwork or audio is included. The two new background paintings were generated with OpenAI image tools. Roads, character animation and combat effects are drawn at runtime.
