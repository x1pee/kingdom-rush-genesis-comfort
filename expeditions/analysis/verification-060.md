# Expeditions 0.6.0 · Windows · Genesis 3.00.018

The CSV files and workbook in this folder contain spoilers. Open them after playing.

## What was measured

- [Battle results](results-060.csv) covers 24 campaign stages, two new maps and seven separate missions on four difficulties. The final set has **132 confirmed wins across 132 scenarios**. These are separate starts with scripted orders. They do not measure human win rates, fresh-save progression or every possible loadout.
- [Four-tier comparison](matrix-060.csv) pairs each outcome with the same wave model for 0.5 and 0.6. [Balance-060.xlsx](Balance-060.xlsx) includes the four-tier table and the detailed second-difficulty wave sheet. The earlier unversioned results and workbook refer to older releases.
- [Hero comparison](duels-060.csv) measures additional attacks and healing of the actual trait module over 30 seconds. Full-kit scores are a design rubric, separate from these measurements. [Captain trials](captains-060.csv) cover one and six stationary targets for 60 seconds. Both benches measure queued damage before armour. They do not simulate entire battles.
- [Tower comparison](towers-060.csv) covers 44 family IDs and three field designs. The 17 comparable Genesis families use their stock build costs. Strength per gold describes arsenal procs only. No price or DPS was inferred for unusual map structures.
- [Native schools](schools-060.csv) exports the descriptions from the 12 stock spell extensions. School IDs follow the native menu order. There is no new slot requirement.

## Balance changes

The scouting batch cleared 32 of 33 tier-four scenarios on its first attempt. Two strategies failed on the remaining map. A loadout with trained schools and an extra spell cleared it. After fixing repeat casts that strategy cleared it again with two lives left. This is a demonstration of a viable route, not a requirement to use that loadout.

The initial batch had 22 clean finishes. On those 22 maps only, light troops up to 250 HP receive an extra 16 percentage points on tier four. The base reserve depends on the map and tier. The reserve is applied once to ordinary moving enemies in the campaign family, preserving damage already taken. Scripted transformations, reinforcements, summons and unit availability may differ from the model. One additional map lost on the last wave in the final batch. The second attempt used the schools and finished with eight lives. Both attempts are counted. The distribution of final results is below.

| Tier | Verified wins | Clean wins | Minimum lives | Change in scheduled HP vs 0.5 |
|---|---:|---:|---:|---:|
| 1 | 33 | 33 | 20 | +1.26% |
| 2 | 33 | 32 | 19 | +3.09% |
| 3 | 33 | 31 | 16 | +4.99% |
| 4 | 33 | 21 | 2 | +9.56% |

The four lowest-scoring hero kits gained more opportunities to retaliate, protect a companion or fire from behind a blocker. Three high-scoring flyers give up 0.04 percentage points of combat recovery per second. Two garrisons recover faster when holding the same target. Three expensive tower families now have arsenal strength 7/15/25/36. Unchanged families retain the existing progression.

## Verification

- Unmodified game executable, separate temporary identities and silent private Windows desktops. The battle runner checks the actual victory flag, stage, difficulty, waves, lives, stars and captain XP. Each batch loaded matching gameplay rules. Tier 1–3 and the exceptional hard map were run before a final tier-four adjustment limited to 22 other scenarios. First-pass exploratory runs are excluded from final attempt counts.
- Native spell room exercised with mouse clicks, 12 cards, both paths, switching, XP gates, resets and independent equipment. Each of the 12 native spells entered cooldown once and incremented its saved school XP on an isolated slot. Locked equipment was supplied only in disposable test profiles. Target-dependent effects can legitimately produce zero hits. The installed script was reloaded via the profile setting and exercised with three spells, cancellation and a second cast after cooldown.
- The LuaJIT harness compared 48 native ranks in 192 cases, including empty areas, kills, isolated targets and wounded allies. The four additional spells were tested both in the harness and in native combat. The private-desktop probes also covered selecting a third hero, summons, extended portrait and power dispatch with stand-ins, queued movement, combat healing, building and purchasing field upgrades. The combat harness checked 235 single-upgrade cases, 10 captain contracts and all three talent ranks for five captains.
- These checks do not certify every modifier combination, third-party mod or display driver. The rendering and monitor behaviour of the standalone Comfort script has not changed.

## Reproduction

From the Expeditions folder, set `GENESIS_DIR` to a trusted local installation. Use an existing slot 1 with the first three stock powers equipped. Run `python -B build.py`. The QA harness uses its own profile, the game's Windows executable and a private desktop. Test profiles do not write to the source slot.

```powershell
$all = @(1..24 | Where-Object { $_ -ne 13 }) + @('frontier3','frontier6','siege2','siege3','siege6','siege9','siege14','siege20','siege23')
python -B tests/run_matrix.py full06Focus @all --tier 3 --timeout 720000
python -B tests/run_matrix.py hard06FocusOne @all --tier 4 --timeout 720000
python -B tests/run_matrix.py final06SchoolsFocusBurst 13 --tier 4 --timeout 720000
python -B tests/run_matrix.py retry06SchoolsFocusBurstOne 11 --tier 4 --timeout 720000
python -B tests/results.py full06Focus hard06FocusOne final06SchoolsFocusBurst retry06SchoolsFocusBurstOne --write analysis/results-060.csv
foreach ($d in 1..4) {
    python -B levels/test_balance.py $env:GENESIS_DIR --difficulty $d --prior --export "check/prior06$d.csv"
    python -B levels/test_balance.py $env:GENESIS_DIR --difficulty $d --export "check/after06$d.csv"
    python -B qa.py "checkSchoolSet$d" tests/native_cast 5 150000 3
}
python -B tests/spell_effects.py $env:GENESIS_DIR
python -B tests/workshop.py $env:GENESIS_DIR
python -B arsenal/test_contracts.py $env:GENESIS_DIR
python -B heroes/report.py $env:GENESIS_DIR
python -B heroes/levels.py $env:GENESIS_DIR
```

Retry outcomes may vary with game RNG. To regenerate comparison tables, run `python -B balance/compare.py <game-directory> <previous-hero-module>` with the previous hero module from the expeditions-v0.5.0 tag. The optional workbook builder requires the artifact-tool spreadsheet runtime on Windows. The game has no spreadsheet or Python runtime dependency.
