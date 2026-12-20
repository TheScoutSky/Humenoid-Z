# Singleplayer architecture

Current scope supersedes the multiplayer investigation. The singleplayer game owns all
gameplay state; Python proposes dialogue and finite tasks only. Multiplayer entry points
return immediately. Split screen is not supported in this prototype.

## Bandits dependency

The separately installed Bandits2 package supplies visuals, walking and combat using its
zombie-based actor layer, not native IsoSurvivor. We call its Spawner.Clan, ClanGetAll,
GetFromClan, BanditBrain.Get, GetMoveTask, ClearTasks and ForceStationary APIs, and register
an original program through ZombiePrograms. Singleplayer loads server and client Lua.
No third-party source/assets are bundled; no reusable license was found in the inspected
packages. True Companions is not used and is marked incompatible.

Own actors receive a unique negative integer brain.key below -9000000. State uses its
string form in `ModData.getOrCreate('HumanNPC_SP')`; UUIDs additionally identify NPC records.
Existing Bandits are not recruited or modified. Bandits owns physical actor serialization.
Its inspected BanditPermanent restore loop is disabled upstream; save/reload and chunk
unload/reload remain real game acceptance gates. Abstract NPC records tick in `HN/World.lua`.
Once materialized, a missing actor is not blindly recreated because it could duplicate.

## State and behavior

Start values, baseline and cooldowns are in HN/Config.lua. Baseline is copied per NPC,
so later configuration changes do not erase established individual baselines. All five
emotion scores are independent integers [-50,50]. Every game hour moves them one point
toward baseline modified by long-term grief/wellbeing; fractional time is retained. Player and NPC relationships are separate
from emotions, as is the persistent personality text. Mood labels hide numbers normally.

| Event | Changes |
|---|---|
| Observed health recovery | happiness +3, sadness -2 |
| Two game hours without nearby player | loneliness +4, sadness +2 |
| Newly perceived nearby threat | fear +4, anger +3 |
| Injury | fear +4, happiness -3 |
| Real clean-bandage gift | happiness +3, loneliness -2, relationship +1; at most hourly |
| Valid nonrepeated conversation | loneliness -2, plus validated proposals |
| Task success | happiness +2, sadness -1 |
| Task failure | sadness +2, anger +1 |
| Calm NPC encounter | loneliness -4, happiness +2, anger -1; NPC relationship +1 |
| Irritated encounter | loneliness -1, anger +2, happiness -1; NPC relationship -1 |

Sadness + loneliness above 40 delays task initiation by 1–4 real seconds, depending on endurance.
Fear above 35 refuses dangerous fetching. Immediate danger pauses custom work while Bandits
combat runs. Anger above 25 produces arguments. Trusted-player reassurance (relationship
above 15) reduces fear one extra point when the validated proposal already reduces fear.
Recent memories explain mood. Trust/supply initiation and NPC social lines are authored
and use no language-model requests. NPC interactions require proximity, sight and cooldowns.

## Task contract

Each task has type, target token, player/NPC IDs, priority 0..3 and depends_on (0 or an
earlier 1-based position). Target parameters come from the request snapshot, never arbitrary
model coordinates. Limits: six tasks/turn, twelve queued/NPC. Priorities rank only ready
tasks; prerequisites gate execution. Failure cancels dependent tasks with the chain failure.
Follow/wait stay active when terminal; when prerequisite to another task they complete on
arrival. Cancel also stops the current path and invalidates pending dialogue.

Fetch permissions identify one top-level item in a world container by coordinates,
object/container index, ID and item type. Stand adjacent to grant permission. At most
eight nearby marked items are exposed. Nested bags, vehicles, distant
containers and arbitrary player inventories are outside this first slice. Player-marked
targets are explicitly described as information communicated by the player, not unseen
NPC observations. Unknown/ambiguous targets are rejected or clarified.

The actual item object moves source → NPC → player. Capacity and exact identity are checked;
an add failure rolls back. Pickup/handover require nearby, same-floor, unobstructed reach
with wall/window checks. No teleport or type-based item recreation. Three 40-second
stationary attempts fail. Cancelled/failed deliveries leave carried items in NPC inventory;
the context menu exposes up to six newest unequipped cargo items for returning them. Upstream Bandits may consume supplies and owns
death loot behavior; these interactions require real-game verification.

## Local bridge

Inspected LuaManager APIs expose file operations but no ordinary generic HTTP client.
Python uses a single request slot in the game's cache Lua directory:
HumanNPC_Request.json and HumanNPC_Response.json. One in-flight request globally, partial
request writes retried, responses atomically replaced. Request IDs reject stale/replayed
responses. Files contain conversation context but never the API key; they are overwritten.
This is a local same-user process boundary, not authentication against other local programs.

The model receives personality/profile, moral, trust, acute and long-term emotions, needs,
capabilities, relationship, eight importance-selected memories, four
conversation pairs, health/task/perceived danger, and permitted targets. IDs are generated
per character rather than using the OS username. Each free-text turn makes one Gemini call
for both response and interpretation. Direct fallback buttons and event/social lines use
authored dialogue. No generated code, command, URL, tool call or file path is executed.

POST goes only to Google's fixed generateContent HTTPS endpoint using x-goog-api-key and
structured JSON. Redirects are refused. GEMINI_API_KEY is read from the process environment;
GEMINI_MODEL or config.example.json sets the model (no hardcoded model ID). `providers.py`
contains the Gemini implementation behind the bridge provider interface. Start-Bridge.ps1
reads GEMINI_API_KEY/GEMINI_MODEL from the project-root .env when missing from the process
environment, then prompts for any remaining missing values. The file is optional and git-ignored;
.env.example supplies a blank template. Values are read literally, never evaluated as shell code.
The starter restores the shell environment afterwards. Only safe error codes,
model ID and configuration-presence flags are logged; no prompts, keys, URLs or API bodies.
An OS lock prevents two updated bridges sharing one cache. Stop older bridges before restarting.
Official references: [generateContent](https://ai.google.dev/api/generate-content)
and [structured output](https://ai.google.dev/gemini-api/docs/structured-output).

Defaults: HTTP timeout 15 seconds (maximum 20), game timeout 25 seconds, six requests/minute,
ten seconds/NPC, 100 API attempts/bridge run, 64 KiB request/response limit. The run limit
resets on restart and is not an account billing quota. There are no automatic API retries.
Failure produces an authored template response; existing tasks and direct controls remain.

The current model schema proposes semantic emotional events, never numeric emotion deltas.
Each event needs an exact quote from the current player text; the Lua rule system computes
bounded changes using personality. Relationship proposals remain bounded to ±2 with quote
evidence. Lua retains read compatibility with prior numeric response fixtures. The last
thirty normalized player lines prevent repeat rewards. Both Python and Lua validate
response structure; Lua resolves live objects again before any task is accepted.

## Expanded survivor simulation (migrated into state version 3)

Profiles use age weights 700/200/90/9/1 for 16–25/26–35/36–45/46–50/55–75.
Twenty-four age-eligible former roles define 18 skills and a short family-dependent
background. Ages 16–18 are pupils; ages 19–24 roll student/apprentice/other at 30/50/20.
Moral is mainly personality with small age and former-job adjustments. Profiles persist. Existing
v1 survivors retain emotions/relationships and receive a profile without being healed.
Strength sets initial max health, combat changes
Bandits accuracy, medical improves bandage recovery, endurance reduces hunger growth and
hesitation. Technical/scouting/social skills currently provide character context only.

Trust [-50,50] starts at -10..0 and is separate from relationship. Valid, nonrepeated dialogue
can shift both by at most two; actual supplies grant trust +3 and relationship +1 once hourly.
Below -25, fetch/patrol errands are refused. Calm NPCs approach within 2.5 tiles to ask about
safety, conflict and promises; three-hour initiation cooldown, each question at most daily.
Supply requests can interrupt normal work. Requests expire after three game hours; only
nearby dropped items previously observed in the speaker's main inventory are auto-collected.
Safe food reduces hunger; clean bandages heal actual injured actors and are consumed once.
Ground pickup checks exact ID/type, reach and capacity, with rollback if removal fails.

Observed deaths use the disposition recorded before a player hit can provoke hostility.
Only living NPCs within 20 tiles with line of sight receive an event. A player is blamed
only when the engine identifies them as the attacker. Hostile kills carry no grief or
relationship penalty. Neutral/friendly losses add grief 6/12 plus positive NPC bond / 5;
player penalties are 6/10 + floor(moral / 5). Deaths are deduplicated. This is eyewitness
knowledge, not omniscient crime detection or a justice system.

Long-term grief [0,50] and wellbeing [-50,50] recover one point every 72 game hours.
Acute sadness tends toward baseline + grief; happiness toward baseline + wellbeing / 2.
An enjoyable day can create short joy while the loss remains. Memory holds at most 64
entries. Importance 1–10 retains exact text for importance * 24 hours, then only a summary;
expiry is importance squared * 24 hours. Important losses outlast routine conversation.
The model receives eight memories selected for importance, age and speaker relevance.

Additional task types are move, guard, patrol, pickup, deliver and rest. Locations pointA/B
are explicitly marked at the player's feet. Patrol uses the two known points and completes
one circuit when a prerequisite; terminal patrol/guard remain active. Rest requires one
safe game hour, pausing during danger. Pickup keeps an observed ground item; deliver hands
back identified cargo. Maximum 32 exposed targets. Both validators share a tested whitelist.
Unsupported actions must be declined; model text cannot implement new engine capabilities.

## Version 3 world state

`HN/World.lua` stores a seed, 128×128 simulation tiles, deterministic one-time population
rolls, resources and abstract NPCs. Sparse five-minute game-time ticks aggregate elapsed
needs; looting decreases finite tile resources. Abstract travel and encounters run without
the LLM. A newly abstract NPC can be materialized only at a loaded free outdoor tile that
the player cannot currently see or potentially see. Spawn requests are claimed once.
Visible NPCs are not dematerialized because the installed Bandits persistence code has no
verified item-preserving removal/restore path. See `version1-status.md` for release gates.

## Verification limits

Lua 5.1 executes actual core/adapter code with mocked engine objects; Python tests use real
file handling with mocked HTTP generation. These do not prove rendering, Kahlua, pathfinding,
Bandits actor persistence or gameplay. No new singleplayer game has been launched and no
live Gemini call was made for this expansion. Use the acceptance checklist before relying
on this prototype in a long-running world.
