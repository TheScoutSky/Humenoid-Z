# Behavior System Status

Implemented against [NPC-Behavior.md](./NPC-Behavior.md). Implementation notes live next to the spec sections ("Umsetzung").

## Architecture

| Module | Role |
|--------|------|
| `HN/Behavior.lua` | Facade |
| `HN/BehaviorConfig.lua` | Thresholds, tile kind tables, sight/sound/guard/group tuning |
| `HN/Behavior/States.lua` | Idle / Careful / Danger / Fleeing; Fleeing cools down via Careful; validated memory restore |
| `HN/Behavior/Activities.lua` | Wandering … Trading + state allow-lists; Careful keeps the running activity |
| `HN/Behavior/Tasks.lua` | Main / Side / Memory tasks + `validateMemory` (§2.6.3) |
| `HN/Behavior/Danger.lua` | Danger score + response, `hideReason` (hiding only as last resort), `surrounded` |
| `HN/Behavior/Perception.lua` | Sight range factors, cone, sounds, lastKnown estimate, zombie clusters |
| `HN/Behavior/Needs.lua` | Needs (spec priority §2.9) + emotion tick + food choice |
| `HN/Behavior/Group.lua` | Shared alerts, roles, leader choice (§2.8) |
| `HN/Behavior/Real.lua` | Real-sim choose → legacy action labels (incl. `Investigate`, `Flee` vs. `Hide`); autonomy comes from `Brain` |
| `HN/Behavior/Brain.lua` | Weighted needs, day form, intentions with urgency, commitment and plan/LLM bonuses (§2.10) |
| `HN/Behavior/DayPlan.lua` | Daily goals with effort budget, progress, replanning, LLM order, player advice (§2.10.3) |
| `HN/Behavior/Places.lua` | Cognitive map: supplies, water sources, home, danger zones (§2.11) |
| `HN/Behavior/TileSim.lua` | Abstract tile simulation: fights, death, following, catch-up |
| `HN/Behavior/LootMemory.lua` | Searched containers, looted rooms / buildings (stable IDs) |
| `HN/Navigation.lua` (client) | Edge-aware multi-floor routing (stairs), A* long routes (48 tiles) around danger zones, partial routes, travel in legs, per-floor exit memory, stuck detection, bad-edge memory, bush avoidance, exploration |

## Integration

- `Nearby.choose` → `Behavior.choose` (legacy action names for Runtime/NearbyActions)
- `Threat.assess` → `Danger.assess`
- `World` uses concept tile kinds (8-neighbor), `TileSim.stepNPC` for abstract NPCs, `World.formGroup` on encounters
- Runtime: sight env (night/weather/panic), `OnWorldSound` → Perception, group alert sharing, `taskMemoryContext` (memory-task validation; `H.memoryContext` is the LLM memory list), remains of off-screen deaths, activity-based spawn squares
- `Life.selfCare` sets Eating / Drinking / Healing; guard area patrol + chase limit
- Bridge modes: `dialogue` (with `context.mind` and `plan_advice`), `thinking` (brain close calls), `plan` (daily goal order)
- UI shows `State / Activity`; debug panel also shows form, intention and day plan
- Debug Mode: context menu "Human NPC: tile simulation viewer" (`HN/TileDebug.lua` + `HumanNPCTileSim` panel) shows the tile grid (danger, NPCs, groups, dead), tile/NPC details, a session-only `TileSim.events` log, and lets you fast-forward +1h/+6h

## Open

- Wandering tile choice by season/weather/memories (§2.2.1), full building-loot pipeline (§2.2.2 steps 1–5)
- Trading, Patrolling checks (fences, barricades), NPC↔NPC conversation beyond `Core.social`
- Leader goals, group flight together, group travel as one unit in TileSim
- Real corpse on off-screen death, vehicles/buildings in perception (§2.3.4–2.3.5)

## Tests

`tests/test_behavior.py`, `tests/test_navigation.py`, `tests/test_brain.py` plus existing suite (153 OK, 3 skipped).
