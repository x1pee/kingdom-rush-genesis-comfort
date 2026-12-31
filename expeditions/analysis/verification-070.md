# Genesis Expeditions 0.7.0 · offline audit

This release was checked with the installed Windows LuaJIT library and a local game archive. No game executable, live save or graphics driver is part of the simulations. Results from older game runs remain in their versioned reports. The tables below contain spoilers.

## Balance and coverage

- [Four difficulty tiers](matrix-070.csv) contain 136 comparisons, covering 24 campaign stages, seven variants and three standalone battlefields. The parser checked 464 wave groups per tier. All 96 campaign combinations have higher modelled pressure than the unmodified schedule. Against 0.6 the rounded pressure index increased for 120 combinations and stayed level for 12. The third battlefield is new.
- The model averages the three highest required damage rates relative to an assumed starting budget and bounty income. It ignores manual scripted spawns, early-wave income, unit micro, new battle orders, specialist success and player reaction speed. Diversity scores count unit and route variety and scripted events. Neither score measures player enjoyment, win rate or guaranteed progression.
- [Tower workshop](workshop-070.csv) records the actual five slots, costs and cooldowns of 44 tower IDs and three field designs. The 15 scripted IDs require an active weapon or squad. Class defaults are now disjoint. Signature choices replace the first slot on selected families. All 235 single-purchase scenarios are exercised in Lua, with insufficient funds, disabled towers, sale or relocation checks. No claim is made for all combinations.
- [Heroes](../heroes/heroes.csv) includes 15 stock kits. The rating is a role rubric. Static attributes were checked against the installed balance and separate combat tests cover recovery and conditional reactions. Five captains have ten tested combat contracts and three ranks in each of three training skills. No numerical claim that kits are equally strong follows from this.
- Four squad roles each have a recruit order, two alternative doctrines and one veteran order. Simulations exercise all eight paths, eligibility, stale choices, death, return on the next wave, and the C menu. Six enemy specialists use existing enemy units with additional behaviour and a warning badge. Each was tested against a hit, evasion, stun and another counter. No new game sprites are distributed.
- The spell harness covers 48 stock-school ranks across 192 scenarios, four additional spells and 16 branch ranks. These are isolated effect tests. They do not measure targeting comfort in live play.

## Changes after review

Two construction sites and the starting positions on the third battlefield were moved after path clearance checks. The installer creates a separate profile for that battlefield. The native runner recognises its marker. Repositioning within a wave keeps the sum of delays unchanged across each group. Three regressions in the pressure comparison were removed. The most fragile late encounters keep their previous timings. Retiring allies no longer accumulate combat recovery.

## Reproduce from the expeditions directory

Set GENESIS_DIR to the game directory. These commands do not launch the game.

```powershell
python -B build.py
New-Item -ItemType Directory -Force -Path check | Out-Null
foreach ($d in 1,2,3,4) {
    python -B -X utf8 levels/test_balance.py $env:GENESIS_DIR --difficulty $d --export "check/tier070-$d.csv"
}
python -B -X utf8 balance/audit070.py $env:GENESIS_DIR
foreach ($file in 'tests/workshop.py','tests/banners.py','tests/spell_effects.py','heroes/report.py','arsenal/test_contracts.py') {
    python -B -X utf8 $file $env:GENESIS_DIR
}
```

Actual completion of the new version, visual placement in the native client, display stability, frame rate and subjective balance remain unverified.
