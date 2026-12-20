# Singleplayer acceptance checklist

Use a new disposable world with the installed Bandits2 and HumanNPC. Disable TrueCompanions and
the old HumanNPCProbe. Installation does not modify saves or enabled-mod lists. All real-game
checks below are pending; automated unit/integration mocks are separate.

1. **Spawn/UI:** right-click → spawn survivor twice. Confirm two visible friendly random-named NPCs.
   Within four tiles, face one another and open Talk. Check English text, Profile and Memories.
   `Zomboid/console.txt` should contain `[HumanNPC] Singleplayer runtime ready` without HN errors.
2. **No API:** with bridge stopped, Follow walks, Stay here waits, Cancel stops. A free-text
   message times out after about 25 real seconds with no new orders or model stat changes.
3. **Real event:** Give bandage transfers one Base.Bandage from the main player inventory
   to the NPC. Confirm mood/relationship changes. Same-hour gifts grant no further rewards.
4. **Initiation:** use the loneliness debug trigger beside a survivor. It asks a trust question
   once when safe; it must not repeat every second. Injury can also trigger a request.
5. **Social:** bring two NPCs within three tiles with clear sight. Observe authored social
   dialogue and emotion changes without any API call. Check hourly cooldown.
6. **Gemini:** start tools/Start-Bridge.ps1, enter a supported model ID and key locally.
   Say “Thank you for helping me.” Confirm response and bounded changes. Repeating the
   exact sentence must not grant more rewards. Never paste the API key into a chat/log.
7. **Fetch chain:** place one bandage in a nearby container and Permit NPC fetch. Ask
   “Fetch the marked bandage, then stay here.” Observe queue order, walking to source,
   removal of the exact item, walking back, delivery and waiting at the original location.
8. **Invalid/race:** request an unmarked item or impossible action. Expect clarification
   or no new orders. Loot the marked item yourself before pickup: the task and its
   dependents must fail without creating any replacement.
9. **Constraints:** block the route or fill destination inventory. No transfer through
   walls/windows or between floors. Repeated stationary attempts eventually fail. Cancel
   while carrying: the item remains with the NPC, not duplicated or silently discarded.
10. **Danger:** introduce a nearby zombie. Custom work pauses during Bandits combat and
    resumes safely. Injuries affect mood. Verify the dependency's death-loot behavior.
11. **Save/load:** save/reload while idle, then while carrying an item. Check NPC ID, mood,
    relationship, task phase and exactly one physical item. Old pending replies are ignored.
12. **Chunks:** travel away/return and reload. Record whether Bandits preserves actors and
    inventory. Its inspected permanent-restore loop is disabled: this is an explicit release
    gate, not a promised feature of the prototype. Missing actors are not blindly respawned.
13. **Failure modes:** try Start-Bridge.ps1 -Offline, an invalid model ID and stopping the
    bridge mid-conversation. New orders/stats must not apply; direct controls keep working.

14. **Profile/save:** compare several age/job/family profiles, then reload. Profiles and
    long-term values must remain identical; loading must never heal a survivor.
15. **Moral:** in a disposable world, let one NPC see a player kill a hostile Bandit, then
    a neutral/friendly survivor. Only the latter damages trust. Another NPC out of sight
    must not know the event. The death must appear exactly once in Memories.
16. **Grief:** after a friendly death, have a pleasant conversation on the next day.
    Happiness can rise; long-term grief remains and pulls sadness back over time.
17. **Supplies:** wait for hunger or injure an NPC in the test world. After the request,
    drop safe food/a clean bandage from the main inventory within two tiles. Confirm pickup,
    need reduction/healing, one actual item consumed, and no repeated trust rewards.
18. **New tasks:** mark pointA and pointB; try patrol, move-then-rest, guard, ground pickup
    and cargo delivery. Test both direct controls and German natural-language requests.
    Danger must pause rest; unsupported building/crafting must be explicitly declined.

For problems retain console.txt, the exact steps and dependency versions. Request/response
files contain private dialogue, so inspect them before sharing.

## Version-3 world checks still pending in game

19. In a fresh disposable world, enter and re-enter the same region. Tile NPC counts and
    UUIDs must remain stable. Reload, repeat and check for duplicate visible actors.
20. Approach an abstract NPC's tile, including with a wall between player and candidate.
    It must appear only at a loaded, free, outdoor, unseen field. No actor may appear on a
    blocked tile, in view, inside a secured base or immediately next to the player.
21. Leave and return after time passes. Abstract NPCs should use finite tile resources,
    travel gradually and have persisted memories from encounters. Visible NPCs currently
    remain outside the abstract transition; record their chunk reload behavior separately.
22. Test occupational starting gear, food, safe water and sleep after a save/reload.
    Exact item counts and state must not duplicate. Failed materialization must not retry
    blindly after an ambiguous spawn result.
23. Stop the Bridge and send ordinary English text. Check the authored reply and that no
    new task is accepted. With the Bridge running, check semantic emotion proposals and
    that no raw numeric model score controls an NPC.
24. Spawn several new NPCs and inspect their profile and visible body. Confirm that the
    saved skin tone, hair color, baldness and gender persist after reload. Check whether
    Bandits later overwrites them. Confirm that occupational clothes are visible, actually
    worn and can be retrieved after death without duplicates.
25. For a police officer or soldier, inspect actual inventory for pistol, one or two
    filled magazines and the matching vest. Save and reload: none may duplicate. Check
    doctors/medics for clean bandages and one-time consumption during safe self-care.
26. Meet a player, another Human NPC and a neutral Bandits survivor. The Relations view
    should show separate person records, not one global trust value. Repeated one-second
    sightings should not inflate familiarity; a later encounter may increase it.
27. Build trust through actual conversation or supplies, invite a nearby NPC to the
    player group, then save and reload. Group membership must persist. Verify that a
    departing or dead member no longer remains in the membership list.


## Regression: gezielter Kampf und Debug-Modus (24.09.2026)

1. Spiel nach Installation vollständig neu starten. Rechtsklick → Human NPC: Settings:
   Debug Mode aktivieren, NPC spawnen und Gespräch öffnen.
2. Im geöffneten Gespräch Debug ausschalten: Stats und direkte Befehle verschwinden
   sofort, der Textentwurf bleibt erhalten. Im Kontextmenü bleiben Settings und Talk.
   Erneutes Aktivieren stellt Debug-Funktionen wieder her; Neustart erhält die Einstellung.
3. NPC über „delete NPC (debug)“ entfernen: nur dieser NPC verschwindet, ohne Tod,
   Leiche oder Moralstrafe. Speichern/Laden darf ihn nicht wiederherstellen.
4. Ohne Ghost Mode „I will kill you“ sagen oder NPC angreifen. Er muss dem Spieler
   nachsetzen und in Waffenreichweite schlagen; mit geladener Schusswaffe auf Distanz
   zielen/schießen. Den Spieler bewegen und eine Ecke umrunden: Verfolgung muss folgen.
5. Während eines Schlages oder Waffenwechsels darf die regelmäßige Aktualisierung
   die Aktion nicht ständig neu starten. Auch NPCs aus alten Saves mit Bandit-Programm
   sollen bei aktiver Spielerfeindschaft zurück ins HumanNPC-Kampfprogramm wechseln.

Automatisch geprüft: 97 Tests mit Lua-5.1-Spiel-Mocks, darunter konkrete Spieler-
Angriffsaktionen, Wiederaufnahme des Programms, Checkbox-Argumente, Chat-Umschaltung,
Einstellungsspeicherung und selektives Entfernen. Die Schritte im laufenden Spiel
wurden für diese Änderung noch nicht ausgeführt.


## Folgeprüfung: flüssige Bewegung und natürliche Begegnungen

- Einen bedrohten NPC über eine längere Strecke und um Ecken verfolgen lassen.
  Er darf nicht mehr in schnellen Lauf-/Stehwechseln hängen; Nahkampfangriffe müssen
  weiterhin unterbrechen können. Bei Hindernissen muss er neue Wege versuchen.
- Während eines Folgeauftrags oder begonnenen Gesprächs Ignore Mode einschalten.
  Der NPC soll eigene Aktivitäten ausführen und den Spieler weder verfolgen noch
  ansprechen. Ausschalten stellt Folgeauftrag bzw. gespeicherte Feindschaft wieder her.
- Mehrere kurze Gesprächsrunden direkt nacheinander führen. Die alte zusätzliche
  10-Sekunden-Sperre und das Standardlimit von 100 Anfragen pro Start entfallen.
- Mit frischen NPCs verschiedener Persönlichkeiten „Hallo“ austauschen und erst
  danach Namen bzw. Lage besprechen. Keine sofortige Vertrauensprüfung oder formelle
  Bestandsaufnahme erwarten. Antworten sollen die Sprache des Spielers aufgreifen.

102 automatisierte Tests bestanden; diese visuellen und sprachlichen In-game-Prüfungen
stehen weiterhin aus. Kein echter Modellaufruf wurde für die Tests ausgeführt.


## Eigenständige Erkundung und Vorratssuche

- NPC ohne Befehle in einer möblierten Wohnung beobachten: erreichbare Räume und
  Container ansteuern, Wände und Möbel umgehen, freigegebene Türen öffnen.
- Einen Vorrat hinter einer gesperrten Tür und einen frei zugänglichen Vorrat anbieten:
  der zugängliche Vorrat muss gewählt werden. Keine Inventarübertragung durch Wände.
- Weg nachträglich versperren: nach acht Sekunden ohne Fortschritt Ziel aufgeben,
  zeitweise meiden und anderswo suchen. Kürzlich besuchte Bereiche weniger bevorzugen.
- Volles NPC-Inventar: keine ständige Wiederholung desselben Lootversuchs.
- Hungrigen NPC mit Nahrung im Inventar beobachten: essen statt endlos weiterlooten.
- Bei normaler Nähe und im Ignore-Modus bleiben eigene Aktivitäten möglich. Explizite
  Aufträge und akute Gefahr haben weiterhin Vorrang.

109 Tests bestanden, einschließlich eines Kartenmodells mit Wandkanten, Möbeln,
Türen, unerreichbarer Beute, Stillstand und vollem Inventar. Die obigen Schritte
wurden noch nicht im laufenden Spiel durchgeführt.
