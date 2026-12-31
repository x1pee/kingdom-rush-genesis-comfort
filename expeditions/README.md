# Genesis Expeditions 0.7.0

A separate, optional campaign overhaul for the Windows version of Kingdom Rush Genesis **3.00.018**. The in-game additions are in Russian. This beta includes a full campaign balance pass, three new maps and seven alternative missions. No story or encounter details below.

## Install on Windows

1. Download the [complete source archive](https://github.com/x1pee/kingdom-rush-genesis-comfort/archive/refs/tags/expeditions-v0.7.0.zip) and extract it to a writable folder. Open the `expeditions` directory. Leave the folder structure intact.
2. Launch your own copy of the game at least once, create a save slot, then close the game. Keep a backup of your saves.
3. In PowerShell, run the following command from this directory. Substitute the folder containing the game executable.

```powershell
.\install.ps1 -GameDirectory "D:\Games\Kingdom Rush Genesis"
```

Open `outputs\Expeditions` in the parent folder. **Кампания** launches the campaign. **Новый уровень 01** through **Новый уровень 03** launch the three new maps. **Дополнительные миссии** contains the other shortcuts.

Use **Выбор сложности** for a specific difficulty on any of the ten standalone missions. The quick shortcuts use the difficulty found in the campaign profile's first slot at installation, with tier 2 as fallback. Supply `-Difficulty 1` through `-Difficulty 4` to choose another default. The campaign menu retains the in-game selector.

The installer copies the mod and creates four separate LÖVE profiles on first use, seeded with local slot files and video settings. Later installs leave progress in those profiles intact. The original game directory, settings, save slots and standalone Comfort installation stay unchanged. These shortcuts require the game executable at the location used during setup. If you move the game, run the installer again.

### Use the normal game shortcut

To play with the progress in your regular profile, close the game and back up that profile. Follow the [Comfort setup](../README.md#installation) using **expeditions/build/GenesisComfort.lua** in place of the root module. The regular shortcut then uses Expeditions in that profile. Separate map shortcuts still use their own saves.

## Controls

In battle press **C** after choosing a captain. Spend an order to recruit a controllable companion. Pick one of two mutually exclusive doctrines, then train a veteran drill. These choices last for this battle. A fallen recruit returns on the next wave. Use the normal reinforcement selection keys and right-click to move. A red badge signals a specialist enemy. Red ground markers give time to reposition troops.

The third standalone map has its own profile, with the original slot 3 used internally. Standalone maps do not unlock campaign progress. The previous video preferences remain in place. A new profile inherits the edge-to-edge preference from the regular profile.


**Заклинания** has four extra cards at the right of the second row. Select one and click **Взять в бой** to equip it alongside the three normal spells. In battle click its icon or press **D**, then left-click a suitable target. Right-click or press D again to cancel. Hover over the button for details.

**Заклинания → Школы заклинаний** opens two new paths for each of the 12 stock spells. Browse the book with its arrows. Click **К выбору** to return to stock upgrades and equipment. Original unlocks, targeting and cooldowns apply. The selected path triggers on a successful cast. The school is optional. Its progress starts with this version and lives in the two rotating `Schools-<slot>-0.txt` and `Schools-<slot>-1.txt` files per profile. No prior casts are inferred.

Successful casts earn one experience point each. Return to the spell room after two and five casts to select the first and second ranks. Each spell offers two mutually exclusive schools. Select the other school's first rank to switch. Resetting or switching preserves XP. Back up the rotating `Spellbook-<slot>-0.txt` and `Spellbook-<slot>-1.txt` files in your profile if present.

**Герои → Капитаны → Взять в отряд** equips one of five captains in an extra spot. You keep both regular heroes. Choose a specialization at level 3 and spend up to nine points across three skills. Each completed wave grants 1 XP and winning grants 2 extra XP. Every 5 XP gives a level up to 10. Resetting skills is free. If the spot is empty, C still lets you recruit for one battle.

Each profile and slot number has its own progress. Back up both rotating `Captains-<slot>-0.txt` and `Captains-<slot>-1.txt` files if present. Reusing the same slot number retains its captain progress. The mod never writes captain records into the game's own save format.

**Башни** on the map includes three field cards in row three. Click a card to preview its five improvements, then choose **Взять в бой** or **Убрать из набора**. A green check means equipped. All three are enabled by default to preserve existing loadouts. These extra choices leave the five ordinary slots available. The file `FieldDeck-<slot>.txt` follows the same per-profile and per-slot rules as captain progress.

Click an empty building plot, then choose a field card next to the standard wheel. Each design has one deployable unit. Moving one frees its previous plot. Click a deployed field tower to buy its upgrades and use its special actions. The original shortcuts remain available. Campaign mode is required for field towers.

**G** opens the workshop for the tower under the cursor or the selected tower. Click another building or press the arrow keys to switch. Spend gold with **1–5** or the mouse. All five can coexist. The four base classes draw from 28 effects, including family-specific opening choices. The three field towers each have five exclusive effects. Purchases survive a tier upgrade or relocation and expire on sale or at the end of battle. Scripted buildings need an active weapon or squad. Class perks from C are separate.

**N** places a third field tower for 160 gold. Moving it is free after 16 seconds.

**C** opens the command panel. Choose with the mouse or the number keys. The arrow keys turn pages. **T** selects your additional unit, **R** uses its skill. Right-click a valid road to move. Hold Shift to queue more destinations. **S** cancels movement and a left click on the map clears selection. The game keeps running while the panel is open. The first perk is available immediately after selecting the captain. More points arrive every two waves. A selected ally shows its combat recovery rate in green while healing and gray when inactive. The earlier [Comfort controls](../README.md#in-battle) remain available.

**B** and **V** each place a different field tower. Pick a clear spot near a build site. Left-click to confirm or right-click to cancel. Repositioning takes 12 or 14 seconds to recharge. Hold **Shift** with the corresponding key to buy its upgrade for 340 or 380 gold. Use the same combination again to trigger its special attack. **Ctrl+B** concentrates the upgraded shot on one nearby target. Both B attacks use the same charge. Hover over the buttons for details.

## Limits of this beta

The three new maps use slots 3 and 6 across two isolated profiles. They use the engine's existing field size. The captain tab uses a separate roster in the hero room. Field towers are deployed during combat. The campaign alterations target campaign mode. The game’s own hero and tower unlocks still apply.

The campaign has 18 main stages and 6 additional stages. The three new stages and seven mission variants are separate. See the [0.7.0 offline checks](analysis/verification-070.md). Earlier versions include the [0.6.0 checks](analysis/verification-060.md) and [0.6.0 balance tables with spoilers](analysis/Balance-060.xlsx). Older results include the [0.5.0 spell checks](analysis/verification-050.md), [0.4.0 checks](analysis/verification-040.md), [0.3.0 test results](analysis/verification-030.md) and [earlier campaign report](analysis/verification.md). The original Balance.xlsx workbook is historical. Results of scripted battles are not player win rates.

## Removal

Launch the game normally to return to the original profile. To remove the mod, close the game, back up any progress you want to keep, then remove only the mod shortcuts and these four profile folders in `%APPDATA%` — `GenesisExpeditionsCampaign`, `GenesisExpeditionsFrontier`, `GenesisExpeditionsSiege` and `GenesisExpeditionsFrontierPass`.

## Development

The package includes the prebuilt Lua file. For a fresh build, run `python -B build.py` with Python 3.10+ and the original Comfort module in the repository root. The optional checks below read local game data using the matching 64-bit LuaJIT library. Run them with a 64-bit Python interpreter.

```powershell
1..4 | ForEach-Object { python -B -X utf8 levels/test_balance.py "<game directory>" --difficulty $_ }
python -B -X utf8 heroes/report.py "<game directory>"
python -B -X utf8 heroes/levels.py "<game directory>"
python -B -X utf8 arsenal/test_contracts.py "<game directory>"
python -B -X utf8 tests/workshop.py "<game directory>"
```

The optional Windows harness in `qa.py` uses a temporary identity, a private desktop and muted audio. Set `GENESIS_DIR` to the game directory. The input probes use 3440 × 1440, the stock keyboard layout and the Comfort profile settings. The workshop test uses simulated combatants to trigger every purchase individually across 44 building identifiers and three field towers. Run `python -B -X utf8 qa.py room tests/room menu 110000 3` for the hero room with slot 1 in use. Run `python -B -X utf8 qa.py academy tests/academy 5 120000 3` for auto-deployment, gold spending, field healing, tier retention and wave XP. These two checks seed test XP and the second also supplies test gold. The separate campaign probe checks victory XP without those fixtures. Logs and screenshots are local. Never publish saved games or profile configuration.

This independent mod requires a copy of the game. No game executable, original game archive, ripped artwork or audio is included. The two new background paintings were generated with OpenAI image tools. Roads, character animation and combat effects are drawn at runtime.
Version 0.7.0 uses Comfort 1.1.2 video behavior. The previous technical report covers Expeditions 0.2.1.


### Control and recovery checks in 0.2.3

The muted Windows test uses the game's own third hero and summoned squad. It checks retargeting from powers, the captain selection, active skill, perk purchase and actual healing after controlled damage on a disposable slot. It also checks dispatch with stand-in controls for five portraits and twelve powers. Third-party mods with a different interface or a separate script loader require individual testing.

Run `python -B -X utf8 qa.py guest tests/guest 5 90000 3` with a local profile that has unlocked the three powers. The previous 132 battle outcomes apply to 0.2.1.
