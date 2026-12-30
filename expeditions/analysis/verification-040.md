# Expeditions 0.4.0 review and checks

The previous build had no field choices in the tower room. Its three field devices shared effects with ordinary tower classes. Version 0.4.0 adds three selectable cards to the existing room, access from the plot wheel and a separate set of five actions for each design. The tower room uses additional positions and a per-slot selection file. The game still owns its five standard slots.

| Check | Coverage |
| --- | --- |
| tests/roster.lua | Muted Windows run. Opened the tower room, toggled each selection by mouse, read back each change and closed details with Escape. Inspected at 3424 × 1424 and in a 1280 × 720 test window. |
| tests/plot.lua | Placed each type from a building plot, opened upgrades by clicking the tower, bought 15 upgrades and an additional skill unlock by mouse. Relocated a tower and reopened the original plot. Simulated part of a live wave with the purchased skills. |
| tests/workshop.py | 235 isolated LuaJIT cases on 44 building identifiers and three field designs. Checked unique effect IDs, prices, blocked purchases, targeting, cooldowns, delayed bursts, a kill-triggered reload, ability to work while heroes are absent and disabled card handling. |
| tests/academy.lua and arsenal/test_contracts.py | Checked ordinary tower upgrades, captain auto-deployment, next-wave XP and ten captain contracts. |

The native probes use disposable saves. The plot check supplies test gold, seeds captain XP and clears a relocation timer. These are interaction checks, not a balance run. No full campaign replay or compatibility claim for another mod that also occupies the same tower-room cells.

Set `GENESIS_DIR` to an installed Genesis 3.00.018 game directory. From the expeditions folder with an occupied first slot run the following.

```powershell
python -B -X utf8 qa.py towerRoom tests/roster menu 116000 3
python -B -X utf8 qa.py narrowRoom tests/roster menu 116000 3
python -B -X utf8 qa.py plots tests/plot 5 110000 3
python -B -X utf8 tests/workshop.py "$env:GENESIS_DIR"
```
