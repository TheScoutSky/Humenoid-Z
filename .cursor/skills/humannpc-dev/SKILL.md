---
name: humannpc-dev
description: Project map, rules and finish workflow for the Human Survivors / HumanNPC Project Zomboid B42 mod (Lua mod, Bandits2 actors, Python tests, Gemini LLM bridge). Use for any code, behavior, UI, debug, test or doc change in this workspace, and whenever work on the mod is finished so the tests run and the mod is installed into the game.
---

# HumanNPC development

Project Zomboid B42 singleplayer mod (target PZ 42.20.4). Visible NPCs, movement and combat run through **Bandits2** (Workshop 3268487204, IsoZombie actors with a brain). This mod owns behavior, emotions, tasks, loot and the LLM bridge.

## Rules

- No code or assets copied from other mods.
- Behavior changes → keep `docs/behavior-system/NPC-Behavior.md` (canonical spec, short "Umsetzung" notes) and `docs/behavior-system/README.md` (status, open items, test count) in sync.
- No new Markdown docs unless asked; update existing ones.
- The workspace is not a git repo. Never commit unless explicitly asked; no destructive git commands.
- Read the code before guessing. Answer concisely (user writes German; answer in German).
- Shell commands need `required_permissions: ["all"]` (sandbox blocks them otherwise).

## Where things are

Mod root: `mods/HumanNPC/42/media/lua/`

**shared/HN/** (pure logic, testable with lupa):
- `Core.lua`: NPC data, needs/emotions decay, relations (`Core.relation`, `Core.meet`)
- `Behavior.lua`: facade over `Behavior/*`; `BehaviorConfig.lua`: all tuning numbers
- `Behavior/States.lua`: Idle/Careful/Danger/Fleeing + activity choice; `Activities.lua`, `Tasks.lua` (main/side/memory tasks), `Needs.lua`, `Danger.lua`, `Perception.lua` (sight, sounds, groups), `Group.lua` (roles, shared alerts), `Real.lua` (real-sim → legacy action labels), `TileSim.lua` (abstract tile sim + `TileSim.events` log), `LootMemory.lua`, `Thinking.lua` (budgeted LLM thinking, compact JSON, only on brain close calls), `Brain.lua` (weighted needs, day form, intentions; drives autonomy via `Real.decide`), `DayPlan.lua` (daily goals, effort budget, LLM order, player advice), `Places.lua` (cognitive map: supplies, water, home, danger zones)
- `World.lua`: 128-tile grid, ids `"x:y"`, `World.step`, encounters, `formGroup`
- `TileDebug.lua`: view model for the debug tile viewer
- `Nearby.lua`, `Threat.lua`: legacy wrappers → Behavior/Danger
- `Memory.lua`, `Profile.lua`, `Identity.lua`, `TaskRegistry.lua`, `Config.lua`, `Json.lua`

**client/HN/** (engine glue):
- `Runtime.lua`: main loop, spawn/materialize, sight env, world sound, `simulateWorld`
- `NearbyActions.lua`: executes actions (Neutralize, Kite, Hide, Observe, Investigate, Looting, …)
- `Life.lua`: self-care (eat/drink/bandage), guard behavior
- `Navigation.lua`: routing, stairs, unstick, fence climb, A* long routes (`Nav.route`, `Nav.travel`) around danger zones
- `Adapter.lua`: Bandits2 bridge; `Gear.lua`; `Fallback.lua`
- `UI.lua`: conversation panel, settings, debug context menu, tile simulation viewer
- `Settings.lua` (`Settings.debug()`), `Log.lua` (`Log.emit` accepts only: spawn, state, task, tile, materialization, persistence, dialogue, llm, error)

**Other:**
- `bridge/service.py`, `providers.py`: Gemini LLM bridge (`tools/Start-Bridge.ps1`); modes `dialogue` (+ `context.mind`, `plan_advice`), `thinking`, `plan`. `PLAN_GOALS` must equal `DayPlan.GOALS`
- `tests/`: Python unittest + lupa (Lua 5.1). Fixtures: `test_singleplayer.py` (`CoreTests`, `AdapterTests`), `test_life.LifeAdapterTests`, UI widget stubs in `test_debug_settings.py` (no `drawRect`/`UIFont`, so stub them in the test)
- `tools/Install-SinglePlayer.ps1`: copies the mod into the game
- Game log: `%USERPROFILE%/Zomboid/console.txt` (search for `[HumanNPC]` and Lua errors)

## Behavior goals to preserve

Loot memory prevents re-looting. Avoid fights; firearms only in the worst case (`firearmAllowed`). Don't get stuck (`Nav.unstick`, fence climb). Thinking is rare and budgeted. Zombie groups are clusters, and large groups mean flight. Following can include a loot side activity. Respect Ghost Mode. Engine APIs that may not exist must be `pcall`-guarded.

## Finish workflow (always at the end of a change)

1. Run the tests (PowerShell, from the workspace root):

```powershell
$env:PYTHONPATH="D:\Projekte\Zomboid NPCs;D:\Projekte\Zomboid NPCs\tests"; python -m unittest discover -s tests -p "test_*.py" 2>&1 | Select-String -Pattern "^(FAIL|ERROR|Ran|OK|FAILED)|LuaError|\.lua:\d+"
```

   Fix failures before continuing. Add or adjust tests for new logic.

2. Install the mod into the game. The game loads a **copy** in `%USERPROFILE%/Zomboid/mods/HumanNPC`, not the project folder:

```powershell
& ".\tools\Install-SinglePlayer.ps1"
```

   The script backs up the old copy to `Zomboid/HumanNPC-mod-backups`. Run it only after the tests pass.

3. Update the README test count and status, plus spec notes if behavior changed.
4. Tell the user to fully restart Project Zomboid, since Lua is only reloaded at startup. Debug-only features need Debug Mode enabled via right-click → "Human NPC: Settings".
