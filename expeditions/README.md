# Genesis Expeditions 0.9.9

Gameplay update for Kingdom Rush Genesis 3.00.018 on Windows. The campaign keeps the original roster, Comfort controls and lower hero panel. The hero AI now shares route searches across alternative positions and spreads long searches across frames.

- Open a level IV tower. The lower-left skill has its own icon and three ranks for each of the 17 tower types. A matching rank on another standing tower of the same type costs half price, then a quarter with two or more copies.
- Ultimate skills still unlock in the upgrade tree and activate automatically at tower level IV. With Last Stand, each knight can hold two nearby ground enemies while attacking the primary target. This replaces the low-health invulnerability.
- Equip a fourth spell in the normal loadout for campaign battles. Use its icon or Alt+4. It has an independent cooldown.
- The upper-right speed button toggles between ×1 and ×2 even when Tab hides the damage board. Each battle starts at ×1.

## Fourth branches

The lower-left slot uses the native price tag, rank pips and confirmation. Each of the 17 new illustrations has a color and a disabled frame, embedded in the single script by `build.py`. The top three branches, global unlocks and hero progression stay intact.

Placement changes how these abilities play. Station soldiers near a ranger to call volleys on marked enemies. Align a sniper with a straight road to pierce the column, or cover a bend with a bouncing cannonball. Keep enemies together to complete a lightning circuit. Split them up to let the hunters finish a pounce. Eclipse interrupts regeneration and stops incoming healing on regular enemies. Mines pay for up to three marked kills per wave per mine.

## Install on Windows

Extract the [complete source archive](https://github.com/x1pee/kingdom-rush-genesis-comfort/archive/refs/tags/expeditions-v0.9.9.zip). Launch your copy of the game at least once, create a save, then close the game. Back up your profile before installing. Choose the installation that matches how you launch the game.

* **Normal game shortcut** — follow the [profile instructions](../README.md#installation) with `expeditions/build/GenesisComfort.lua`. This replaces the previous custom script in the active game profile. Keep your save slots and settings.
* **Expeditions shortcuts** — open PowerShell in the extracted `expeditions` folder and run the command below with your game directory. This installer updates separate profiles only. Existing profiles keep their saves. New profiles start with copies of available slots. If you play both ways, update both installations.

```powershell
.\install.ps1 -GameDirectory "W:\Games\Kingdom Rush Genesis"
```

Open `outputs\Expeditions` in the parent folder. **Кампания** runs the campaign. The ten standalone scenarios remain available through their own shortcuts. **Выбор сложности** provides four difficulty variants. Custom maps load only in their dedicated profiles. Progress from a separate profile stays there.

## Battle initiative

Heroes can move to another lane and intercept near a visible exit. One available grounded hero may take damage to stop a leak when a soldier cannot hold it. Heroes consider missile pressure, use short movement bursts on legal routes (6–10% for ranged heroes and 12–16% for melee, for at most 0.38 seconds) and preserve native skill windups. An identified single basic attack can trim two frames after a melee impact or three after a projectile appears. Animation trimming alone does not affect the attack cooldown. Simple melee swings that have started can hit a retreating unit still within reach. Ordinary ground orders and automatic dodges follow the road. Each accepted command gives that hero 3.5 simulation seconds of manual priority, renewed on the next order. Target focus expires automatically. Accepted routes can finish. **S** cancels the order without changing the timer. The Russian key names Ы and И are accepted.

The team planner draws on [OpenHyperAI base defense](https://github.com/forest0xia/dota2bot-OpenHyperAI/blob/main/bots/FunLib/aba_defend.lua) and [retreat scoring](https://github.com/forest0xia/dota2bot-OpenHyperAI/blob/main/bots/mode_retreat_generic.lua). All movement and scoring logic here is local to Genesis.

## Veterancy

Inspired by [Forged Alliance Forever](https://www.faforever.com/scfa-vs-faf), heroes earn credit for actual damage even if someone else finishes the target. An applied point is worth one XP before melee credit. Finishing a target adds up to 36 XP, capped by both the final hit and 5.5% of maximum HP rounded up. Incoming damage earns 20% credit up to a quarter of damage dealt. A melee hero blocking the attacker earns 40% up to half of damage dealt. Walking earns nothing. XP bonuses never enter the damage meter.

| Hero | Base movement | XP per damage |
|---|---:|---:|
| Gerald | 55 → 75 | 1.55 |
| Rhodes | 40 → 64 | 1.65 |
| Connor | 70 → 84 | 1.35 |
| Malik | 60 → 75 | 1.45 |
| Oni | 70 → 88 | 1.25 |
| Ignus | 70 → 85 | 1.25 |
| Princess | 60 → 76 | 1.30 |

The rank V budget uses scheduled HP through 80% of the waves, difficulty, party size and each hero's fixed level-four attack profile. Permanent upgrades can help reach higher ranks without raising their price. Missing schedule data falls back to wave-scaled costs. A start of at least 5000 gold skips wave gates and costs 36% of normal XP.

The health bar shows five gold and five blue segments. In a fifteen-wave battle the earliest promotions fall on waves 1, 3, 6, 9, 12, 13, 13, 14, 14 and 15. Credit carries forward until the wave gate opens. Rank VI improves eligible skill recovery and situational healing. VII adds reach, VIII improves basic attack timing, IX boosts endurance and X amplifies the full set. Ranks VIII and X need about 1.70 and 2.39 times the rank V budget. Each new battle starts fresh.

At the same permanent level, rank X grants 45–55% more maximum health than rank V before outside buffs. The extra five ranks add at most 5% walking speed for melee heroes and none for ranged heroes. Bolin walks at 52 and prefers his rifle against single targets. Malik waits through his shield cast and needs at least 35% health for an early return after disengaging, except on last-line defense. His old permanent damage penalty is gone.

Melee heroes intercept moving enemies and can shift the line after landing a hit when two unblocked runners slip past. Gerald holds through lethal pressure only with his learned, available death save or when guarding the last exit. The game controls the actual revival and cooldown. Manual orders retain priority.

## Local battle journal

Genesis-AI.log and Genesis-AI.previous.log are bounded to 768 KiB each under the active game identity. No upload or account data. See [the Russian verification checklist](CHECKLIST-RU.md) for field meanings and limitations. The journal and all changes start on the next launch.

## Recovery

The upper-right table opens at battle start, including zero scores. Tab toggles visibility. It ranks up to five selectable towers and heroes by cumulative damage this battle. Click a row to select its owner or the heading to fold the list. The info bar shows cumulative damage and average DPS across the entire battle’s active attack time. The first hit counts one attack cycle. Subsequent impacts add the elapsed time capped at one attack cycle. Simultaneous hits share time. Unknown attack periods use a one-second estimate. The owner gets credit for traced summons, soldiers, projectiles and effects. Unattributed damage stays unassigned. Upgrading a tower keeps the total. Selling it clears its place on the board.

Quick retries reset the battle counters and restore the damage handlers. Ground units check open routes and melee positions. Connor can keep fighting during his attack cooldown and protect his counter instead of walking out of contact after each attack.

The gold number on the health bar shows HP gained from ranks. The green number on the selected unit's health bar is current passive HP per second. The lower panel shows attack cadence and both resistance percentages. Hover for additional statistics. On tier-four towers a repeat purchase of the same skill and rank costs half price with one other trained tower of that type, or a quarter with at least two. All 15 roster heroes use individual level curves with separate growth for reserve HP and recovery. Connor recovers most during low-health exchanges, Rhodes after disengaging, while Malik benefits from holding the line and Bolin relies on distance. [Balance references and calculations in Russian](REFERENCES-RU.md). Allies including soldiers, summons and reinforcements recover during combat. Five simulation seconds after the last hit, each wounded hero gets an individual base recovery multiplier from 1.5 to 7.5. Other allies get five times their normal base rate. A hit resets the timer. Movement and attacks alone never reset the timer. Full health and death discard stored fractions. Healing spells stay separate.

Each of the 15 heroes gains a situational passive. Some react to close hits, switching ranges, hitting several targets, blocking or being fired upon. Learned skills strengthen the relevant passive. Reinforcement training increases recovery through level, health and armor. Knights' Resilience replaces the percentage burst with +2/4/6 HP per second, rising to +3/6/9 while blocking. Temporary and perk bonuses are added separately from the rest bonus.

Level 3 and 4 knight barracks improve recovery for wounded soldiers who are holding a target. Elven barracks at those levels improve recovery after disengaging. Enemy and boss rates depend on the unit's role. They stay fixed across difficulty tiers and never gain the allied rest bonus.

## Tower skills

Hero windups shorten at each rank, reaching 33–44% less time at X depending on the hero. The simulation also advances matching non-looping skill animations. The same controller covers 25 secondary tower slots, with 10%, 15% and 20% shorter preparation at skill levels one through three. Only existing per-attack timing fields and identifiable animations are eligible. Passive effects, ordinary shots, projectile flight and ongoing damage intervals keep their original timing.

The upgrade wheel displays the base recharge time for the rank being previewed in Russian and English. Targets, shared attack locks and animations can delay a cast. Timers get shorter on 17 branches. Examples include the archer stun, poison volley and tar barrel, each at 15, 14 and 13 seconds. Strong control, instant kills and passive effects keep their original trigger rules. Tests compare all 151 rank descriptions with the stock menu's power IDs.

Five native tower update routines are also tested with simulated entities on all three ranks. These checks cover applying a purchased rank and reading its attack timer, without rendering a battle.

## Enemy healing

Troll regeneration and other native traits have a separate reserve. The warrior recovers 7.5 HP/s, the champion 10 and the crusher 26.4. The icecaster recovers 1 HP/s. Native pulses are replaced to avoid double healing. The reserve starts at the larger of 90% max HP and 18 seconds of trait healing. Taking damage replenishes up to 20% of the actual loss. Healers cannot refill it.

Standard healing sources share a recipient limit. Standard enemy healing can total 35%, 40%, 45% or 50% of maximum HP across the four difficulty tiers. For bosses the limits are 16%, 18%, 20% and 22%. A second, smaller pool refills over eight seconds. An outside heal pauses passive recovery for three seconds. Vulnerable combatants are checked before the engine applies damage, and direct healing between ticks is accounted for using actual damage. Scripted invulnerability and changes to maximum HP are excluded from the direct heal calculation.

## Window

The Windows borderless client spans the desktop with one extra pixel on each side to avoid an exact display-size match. VSync stays on. This is a workaround for intermittent black frames. Physical display behavior is unverified. For exact desktop dimensions, create an empty `ComfortExactSize.txt` in the relevant game profile and relaunch.

## Offline verification

Run from this directory using 64-bit Python and a trusted local installation.

```powershell
python -B -X utf8 build.py
python -B -X utf8 tests/hotfix.py "<game directory>"
python -B -X utf8 tests/combat.py "<game directory>"
python -B -X utf8 tests/budgets.py "<game directory>"
python -B -X utf8 tests/roster_balance.py "<game directory>"
python -B -X utf8 tests/extensions.py "<game directory>"
python -B -X utf8 tests/crests.py "<game directory>"
python -B -X utf8 tests/navigation.py "<game directory>"
1..4 | ForEach-Object { python -B -X utf8 levels/test_balance.py "<game directory>" --difficulty $_ }
```

The checks load the packaged Lua script with a simulated window and battle state and read the installed balance data. The navigation check loads the installed grid and pathfinder for 24 campaign maps. Each of the 15 hero profiles starts at eight predetermined land positions per map. A case passes when an injured hero gets a legal, distance-increasing retreat destination. These 2,880 route checks do not measure survival in live battles. The duel check models one slow pursuer on open ground for 20 seconds per hero and counts completed attacks. It does not simulate an entire wave or predict win rates. The wave checks validate schedules without playing levels. Prior battle reports and source files for disabled features describe older releases. Only the modules listed in `build.py` are linked into this build.

This independent mod requires the original game. No game executable, original game archive, ripped artwork or audio is included. The two optional map backgrounds were generated with OpenAI image tools.
