# Spell checks for Expeditions 0.5.0

Tested with the Windows build of Genesis 3.00.018. The silent checks used disposable profile copies on a private desktop.

| Probe | Evidence and limits |
| --- | --- |
| tests/spellroom.lua | Opened the game's spell room, equipped and removed cards, checked both ranks and switching schools, reset and read back choices from disk. Tested 3424 × 1424 and 1280 × 720. One test card starts with five XP to exercise both ranks. |
| tests/spells.lua | Actual campaign battle with mouse and keyboard events. Verified cancellation, rejected targets, cooldown, XP persistence, damage, healing, squad selection, group movement and guard expiry. All eight final branches were cast. To cover them in one battle the harness changes only the test loadout between cases, seeds ranks and deliberately wounds allies. |
| tests/spell_effects.py | Isolated LuaJIT run. Four base spells, both ranks in all eight branches, friendly and hostile target filtering, point-blank spear alignment, delayed effects, XP requirements, reset, slot isolation and recovery from an incomplete save. |
| tests/workshop.py | 235 isolated tower cases and captain skill tests to check the shared combat helpers. |

The first battle test found that summoned guards lacked a valid desktop portrait binding. The repeated test selected the squad by number and verified both rally destinations. The combat probe covers a section of one stage. No campaign-wide balance claim is made.

Use an installed game with a first save slot and the early campaign powers unlocked. Set `GENESIS_DIR` to its folder and run from `expeditions`.

```powershell
python -B -X utf8 tests/spell_effects.py "$env:GENESIS_DIR"
python -B -X utf8 qa.py book tests/spellroom menu 115000 3
python -B -X utf8 qa.py narrowBook tests/spellroom menu 115000 3
python -B -X utf8 qa.py battle tests/spells 5 145000 3
```
