# Foundation findings

**Historical multiplayer investigation. Superseded for current work by the user's
singleplayer scope and singleplayer-architecture.md. Bandits is now selected as a dependency.**

Inspection date: 2026-09-21. Workspace initially empty. No AGENTS.md or existing source
was present in the workspace. Game: `D:\SteamLibrary\steamapps\common\ProjectZomboid`.
Steam app manifest: app 108600, build ID 24909800. Bundled Java: 25.0.1.
The console version line identifies 42.20.4; the SHA-256 in foundation-report.json identifies
the precise inspected jar. No game binaries or Workshop files were modified.

## Native human actor limitation

The local compiled classes were inspected with CFR 0.152 and independently with our small
read-only class-file parser. Decompiled material is retained only in ignored local
`artifacts/inspection`, not shipped as mod source.

1. `zombie.characters.IsoSurvivor` is final, extends `IsoLivingCharacter`, and declares no
   `getVisual` override. Neither does `IsoLivingCharacter`.
2. `IsoGameCharacter.getVisual()` unconditionally throws a RuntimeException whose message
   is `subclasses must implement this`. `getItemVisuals()` also has a throwing base stub.
3. `ModelManager.Add(IsoGameCharacter)` obtains the character's visual and calls
   `getModelScript()` on it. Constructing an IsoSurvivor therefore does not establish a
   usable rendered human actor. The surviving uses in character-creation UI are not
   evidence of a working world NPC API.
4. `SurvivorFactory.CreateSurvivor()` returns a descriptor; `InstansiateInCell` constructs
   an IsoSurvivor. Neither supplies a multiplayer replication implementation.
5. No survivor-named packets exist in the inspected packet package. This absence alone
   does NOT prove that custom replication is impossible. The inspected CreatePlayerPacket
   operates on IsoPlayer and connection/player slots, not arbitrary IsoSurvivor instances.

The diagnostic attempts construction and the required visual call under pcall, cleans up
any returned actor, and broadcasts an explicitly labelled diagnostic result. It does not
pretend to repair the engine by spawning separate client objects or teleporting proxies.
Runtime construction/cleanup and client display still need the manual check.

## Installed frameworks

Read-only inspection found these installed dependencies:

| Framework | Local metadata | Relevant behavior | Decision |
|---|---|---|---|
| Bandits, Workshop 3268487204 | Bandits2, 42.20, advertises SP/MP | `client/BanditUpdate.lua:2056` defines OnBanditUpdate; line 2060 returns on isServer; line 2624 registers OnZombieUpdate | Multiplayer exists, but this actor executor does not satisfy server authority |
| True Companions, Workshop 3751199292 | requires Bandits2 | Companion overhaul on the same engine | Does not remove the executor limitation |
| NPC Bases, Workshop 3796483217 | Base-management extension with Bandits bridge | Not an independent human actor transport | Not selected |

Bandits `shared/ZombieActions/ZATakeFromContainer.lua` removes a matching item locally,
uses its controlling-client check for removeItemOnServer, then adds to the zombie inventory.
Adopting it unchanged would not implement the required authoritative server transaction.
This is not an assertion that Bandits lacks multiplayer support.

No explicit reusable source license was found in the inspected Bandits/True Companions
package metadata or license-file search. Absence of a license is not permission to copy.
No protected mod implementation or assets were copied. Using a separately installed
dependency is distinct from copying it, but does not fix the authority mismatch.

## Architecture decision and precise unblock condition

Do not build the gameplay slice on native IsoSurvivor or claim server-authoritative tasks
on top of the installed Bandits client executor. A new actor adapter is required before
the remaining milestones can truthfully pass: either an engine/framework API with the
needed behavior, or an original Java extension deployed to server and both clients.

That adapter must demonstrate two visible human actors, server-driven pathfinding and
combat, stable IDs across reconnect/save, observer-only client replication, and real
server-side container-to-actor-to-player item transfers. Java subclassing IsoSurvivor
itself is unavailable because the class is final; a replacement actor must use another
base/integration strategy. This is substantial engine integration, not an omitted Lua call.

Once that test passes, layer server-only emotional state, event history, relationships,
finite task validation/execution, and a Gemini proposal gateway over those authoritative
actor IDs. Keep all model output outside the actor API until validated.

## HTTP inspection

The inspected LuaManager GlobalObject/Exposer did not expose a generic HTTP client or
java.net socket API. It does expose file readers/writers and client/server commands.
This is evidence against assuming ordinary Lua can directly call Gemini, not proof
that every possible Java extension is unable to perform HTTP. A server-side bridge with
a bounded asynchronous transport will be needed if the ordinary Lua surface is retained.
No bridge, secret configuration, or Gemini calls have been implemented while the actor
foundation is blocked; there is no fabricated integration test result.
