# Expeditions 0.3.0 checks

The game tests used Genesis 3.00.018 for Windows, muted audio and disposable profile copies. The installed Lua file and the rebuild from the repository have the same SHA-256 digest, `AD0A5ED5C0780785C57882AB19EE3C14A6994AA9C25C7B4C27678A379CBCA782`.

| Probe | Result |
| --- | --- |
| tests/room.lua | Opened the hero room from the map, equipped a captain, reloaded the saved selection and skill allocation, reset skills, dismissed the captain and kept XP. The probe seeds experience. |
| tests/academy.lua | Started with a saved captain and specialization. Opened G from a selected native tower, bought five upgrades, retained them through a tier change, placed all three field towers and verified healing, gold checks and next-wave XP. Uses test gold, XP and controlled damage. |
| tests/guest.lua | Verified an additional map hero, summons, combat regeneration, manual captain selection, active skill and perk. Five portraits and twelve powers use stand-in controls. |
| tests/campaign.lua | One 10-wave campaign stage on difficulty 3 ended in a recorded victory with 20 lives and 12 captain XP. No extra gold or XP supplied. |
| tests/workshop.py | 235 isolated LuaJIT cases across 44 building identifiers and three field towers, with five separate purchases on each. Checked all three ranks of each training skill on all five captains, slot isolation and recovery from an incomplete save. |
| arsenal/test_contracts.py | All ten specialization checks passed. |

The workshop test checks effects with simulated entities and damage queues before armor. It does not establish that every map-specific building is available on every map. The campaign results for 0.2.1 do not certify every difficulty in 0.3.0.
