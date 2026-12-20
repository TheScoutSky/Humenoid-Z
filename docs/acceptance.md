# Dedicated-server diagnostic acceptance

**Historical diagnostic only. Current scope is singleplayer; use singleplayer-acceptance.md.**

Use a disposable 42.20.4 world. The probe is not a gameplay mod and does not persist actors.
It creates a temporary native survivor only to check the visual API, then cleans it up.

## Install

1. Copy `mods/HumanNPCProbe` into the server cache's `mods` directory and into each
   client's `Zomboid/mods` directory. The default Windows cache is
   `C:\Users\thesk\Zomboid`; a server using `-cachedir` has its own cache.
   Keep the `common` and `42` subdirectories. Do not copy tools/artifacts into the mod.
2. Add `HumanNPCProbe` to the server's `Mods=` semicolon-separated list. For this isolated
   test use no Workshop dependencies. There is no Workshop ID for this local mod.
3. Start the dedicated server with its ordinary ProjectZomboidServer launcher and your
   disposable server profile. Enable the same local mod on both clients. Do not replace
   your production server configuration with a diagnostic profile.
4. Connect two distinct players. Grant one test administrator the AddItem capability
   through the server's normal role system. The second player should have an ordinary role.

## Foundation checks (not yet run in game)

Automated dedicated-server startup was run separately: the server loaded the mod and
registered its Lua handler. The checks below require actual connected players and remain
unverified. `python tools/smoke_server.py` repeats the startup check on localhost, using
ports 17661/17662 and a disposable cache under `artifacts/server-smoke` (up to 2 GB heap).
It stops its own process afterwards and never uses your normal Zomboid cache.

- [ ] Both clients and server load the mod without Lua errors.
- [ ] Administrator right-clicks the world and selects **NPC probe: test native survivor
      (no persistent spawn)**.
- [ ] Both clients display the same probe revision and failure result. Inspect each
      `console.txt` for `[HumanNPCProbe]`; inspect the server log for the actual exception.
- [ ] Expected from static inspection: native visual call fails. A constructor exception
      is also a failure, but record its exact stack separately; do not mislabel it a visual call.
- [ ] No broken visible actor or lingering world object remains after the attempt.
- [ ] Ordinary player has only **show latest server result** and can retrieve the same
      revision. An unauthorized probe request causes no construction/broadcast.
- [ ] Repeated admin requests within ten seconds cause at most one probe attempt.
- [ ] Disconnect/reconnect the ordinary player, request latest result, and see the same
      revision. This verifies diagnostic message delivery, NOT NPC replication or persistence.
- [ ] Restart server: diagnostic state resets intentionally. It is not saved NPC state.

If the native visual call unexpectedly passes, the result still reports replication as
unverified. Save logs and rerun the binary inspection; do not assume the remaining actor
requirements follow from this one call.

## Gameplay release gate — all blocked/unimplemented

Before calling any future version playable, verify with two players and two NPCs:

- [ ] Both players see the same walking human actors, including late join and reconnect.
- [ ] Server simulates actors without a controlling client; unload/reload is handled.
- [ ] Real event and Gemini conversation alter bounded emotions; saves restore them.
- [ ] Exact debug stats agree, while normal UI describes observable mood.
- [ ] Loneliness initiates dialogue with cooldown; NPC-to-NPC interaction uses no API.
- [ ] Free text produces validated ordered follow/fetch/wait tasks or clarification.
- [ ] Fetch transfers the same existing item through real inventories exactly once;
      a competing player looting it causes a clear safe failure.
- [ ] Cancellation, replacement, danger, blocked paths, and disconnects fail safely.
- [ ] Invalid JSON, unknown IDs, repeated messages, timeout/quota failure, and malicious
      model/player text cannot mutate unauthorized state or run code.
- [ ] Restart preserves emotion, relationships, inventory, and coherent task state.

The current automated suite verifies none of these gameplay release gates.
