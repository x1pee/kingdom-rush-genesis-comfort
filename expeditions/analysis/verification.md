# Expeditions 0.2.1 verification

On Windows with Genesis 3.00.018, the game recorded victories for all 24 original stages at each of the four difficulty settings. Both new maps also passed at every setting. The initial campaign strategy won 83 of 96 cases. Alternative builds and active abilities covered the remaining cases. The CSV lists the first successful result for each case in the selected batches, with attempts and wins. One interrupted attempt stopped at a notification and was excluded. A new attempt finished normally.

These are individual battles on a disposable copy of a partially progressed profile. The harness launches stages directly and accelerates simulation by updating the game at a fixed 30 Hz without drawing every frame. It issues build orders and mod commands programmatically and uses real gold, lives, cooldowns and damage. It checks engine victory, stage, difficulty, waves, stars and surviving lives. Earlier route-only diagnostics with extra lives are excluded. Results span incremental 0.2.1 builds with optional controls added during testing.

A separate check returned to the campaign map, recorded stars and unlocked the next stage at one transition on each difficulty. This is not a continuous playthrough from a fresh save. Scripted wins do not predict player win rates. Native checks also covered the two new field tower controls, placement, cancellation, purchase and shared cooldown. Static checks covered 33 scenarios and 452 waves on each difficulty.

## Repeat the checks

Set `GENESIS_DIR` to the game directory. Use a configured Comfort profile and run from the expeditions folder. The batch name selects a strategy. Focus reserves gold for upgrades and uses the special attacks. Spear changes the build mix and adds hero orders. Burst concentrates attacks. One runs only the selected tier.

```powershell
python -B tests/run_matrix.py campaignRun --timeout 650000
python -B tests/run_matrix.py retryFocusBurstSpear --timeout 650000
python -B tests/run_matrix.py bonusFocus frontier3 frontier6 siege2 siege3 siege6 siege9 siege14 siege20 siege23 --timeout 650000
python -B tests/results.py campaignRun retryFocusBurstSpear bonusFocus --write results.csv
```

A batch returns a nonzero exit code for a defeat. The report requires at least one confirmed victory for every stage and difficulty. Keep local QA artifacts out of version control.
