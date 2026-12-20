# Version 1: technischer Stand (nur Singleplayer)

## Ausgangslage

Die vorhandene Mod war ein Singleplayer-Prototyp auf Bandits2 mit einfachen Emotionen,
Beziehungen, einer kleinen Jobliste, Erinnerungen, Aufgaben und einer externen Gemini-Bridge.
Der frühere native `IsoSurvivor`-Probe bleibt historisch und gehört nicht zum Spielmod.
Lokale Game- und Bandits-Version wurden ursprünglich als 42.20.4 ermittelt; die neue
Integration verwendet nur APIs, die in der installierten Lua-Basis oder Bandits gefunden
wurden. Eine aktuelle vollständige In-game-Prüfung wurde nicht durchgeführt.

## Umgesetzt

- `Profile.lua` enthält konfigurierbare Altersgewichte (700/200/90/9/1), 24 gewichtete,
  altersabhängige Berufe, Namenslisten, 18 Fähigkeiten und zehn Werte der Persönlichkeit.
  Moral hängt vor allem von Empathie, Ehrlichkeit und Gier ab; Alter und Berufserfahrung
  wirken schwach auf den Startwert. Bereits gespeicherte
  Profile werden beim Upgrade beibehalten.
- `Identity.lua` gibt neuen NPCs eine dauerhafte UUID aus World Seed und NPC-ID. `Core.lua`
  migriert v1/v2 zu v3, prüft Datensätze und erhält bestehende Emotionen und Beziehungen.
  Ein defekter NPC-Datensatz wird in `quarantinedNPCs` erhalten und aus der aktiven Liste
  genommen. Die Weltdatei wird bei Beschädigung ebenfalls erhalten und die Simulation
  deaktiviert, statt eine neue Bevölkerung zu erzeugen.
- `Memory.lua` speichert Arbeitsgedächtnis, Quellen und Zuverlässigkeit. Eindrucksvolle
  Verluste/Versprechen bleiben dauerhaft; weniger wichtige Ereignisse verlieren zuerst
  Details. `Core.lua` führt Fakten über Gesprächspartner und markierte Orte.
- `World.lua` verwaltet 128×128-Felder, Gebietstypen, Gefahr, Unterkunft, Ressourcen,
  Nachbarn und einmalige, deterministische Spawn-Würfe. Die abstrakte Simulation verbraucht
  Nahrung/Wasser/Energie, plündert endliche Vorräte, reist zeitabhängig und verarbeitet
  seltene Treffen oder Konflikte ohne LLM. Fehler eines NPCs stoppen andere nicht.
- `Runtime.lua` materialisiert abstrakte NPCs nur auf geladenen, freien Außenfeldern
  außerhalb der sichtbaren/erkennbaren Felder des Spielers. Der Spawn wird einmal beansprucht;
  bei ungewissem Ausgang wird kein zweiter Spawn versucht. Abstrakte Verletzungen werden
  beim Erzeugen auf die Bandits-Gesundheit übertragen.
- `Adapter.lua` kapselt zentrale Bandits-Aufrufe. `Gear.lua` verteilt aus tatsächlich
  vorhandenen Base-Items Startausrüstung nach Berufsrolle und festen Chancen. `Threat.lua` bewertet eine sichtbare
  Gefahr, und `Life.lua` ergänzt Hydrierung, Energie, Selbstversorgung und Ruhe.
- NPCs speichern Beziehungen zu direkt getroffenen Personen in sechs Kanälen. Lokale
  Gruppen und eine Spielergruppe sind persistent; Gruppenführung, Fraktionsdiplomatie und
  gemeinsames Planen sind noch keine vollwertige Simulation.
- `bridge/providers.py` trennt den Gemini-Aufruf vom Bridge-Protokoll. Das Modellschema
  erlaubt für Emotionen nur benannte Ereignisse mit wörtlichem Beleg. Die Mod berechnet
  Zahlen selbst; ungültige Felder und Ziele werden verworfen. `Fallback.lua` antwortet
  mit festen Zeilen, wenn die API ausfällt, ohne Aufgaben zu erfinden.

## Umgesetzt (nach Version-1-Nachzug)

- Altersverteilung dem Konzept angenähert (18–75, ohne Minderjährige).
- Selbstverteidigung gegen den Spieler: `hostileP` ohne Task-Clearing,
  damit Bandits-`ManageCombat`/`Smack` den Treffer landen kann.
- Loot: NPCs laufen an Container heran und plündern gezielt (Anfahrt + Transfer /
  native `TakeFromContainer`).
- Follow: Stop-/Resume-Hysterese, kein Endlos-Rennen; Stuck-Nudge bei Timeout.
- Dialog: kürzere Fallback- und Bridge-Antworten; Debug-Stats nur mit Debug Mode.
- Ingame-Einstellungen: **Debug Mode** und **Ignore Mode** (Rechtsklick oder
  Esc → Options → Mods).

## Noch offen für eine vollständig abgenommene Version 1

1. **Sicheres Dematerialisieren und Wiederherstellen:** Die inspizierte Bandits-Fassung
   deaktiviert ihre permanente Wiederherstellung. Es gibt keinen hier geprüften Weg,
   einen lebenden Bandit samt individuellen Inventarobjekten, Zustand und Outfit aus der
   Welt zu entfernen und nach Laden/Annäherung verlustfrei wiederherzustellen. Deshalb
   bleibt ein bereits sichtbarer NPC sichtbar beziehungsweise der Engine überlassen.
   Dieses Abnahmekriterium ist derzeit **nicht erfüllt**.
2. **Echte Kartenklassifikation:** Der Tile-Typ wird bisher stabil aus dem World Seed
   ermittelt, nicht aus einer vollständigen Stadt-/Zonenkarte. Spawn-Sicherheit prüft freie,
   nicht sichtbare Außenfelder, aber noch keine gesicherten Spielerbasen oder jede denkbare
   Unzugänglichkeit. Die tatsächliche Platzierung braucht einen In-game-Pass.
3. **Sichtbare NPC-Persistenz:** Profil und Simulation liegen in `ModData`, während Bandits
   den physischen Actor verwaltet. Inventar, Outfit und Position nach Chunk-Unload und
   Spielneustart sind deshalb noch nicht durch einen Spieltest bestätigt.
4. **Inventar/Bewaffnung:** Abstrakte Nahrung, Wasser und Medizin werden beim ersten
   Materialisieren in vorhandene Base-Items gewandelt. Neue NPCs tragen berufsabhängige
   echte Kleidung, Taschen und Schutzwesten. Pistole und Magazine werden als einsatzfähige
   Bandits-Kampfwerte gespeichert und beim Tod als Beute erzeugt, statt als zweite
   Inventarkopie. Das Verhalten nach Kampf, Chunk-Unload und Laden muss im Spiel geprüft
   werden; das gilt auch für Outfit und Haare. Zustand und Verschachtelung beliebiger
   später gefundener Gegenstände haben noch keine vollständige Abbildung.
5. **Simulationstiefe:** Gruppen und Fraktionen sind bislang nur Grunddaten und
   Mitgliedschaft. Handel, geroutete Städtereisen, Heilung von
   Blutung/Infektion und eigener Kampf sind noch vereinfacht oder nicht umgesetzt.
   Bandits übernimmt Nahkampf der sichtbaren NPCs.
6. **Abnahme im laufenden Spiel:** 72 Lua/Python-Tests decken Regeln und Adapter mit Mocks ab.
   Ein neuer Singleplayer-Teststand muss Spawn, Materialisierung, Laden/Speichern, UI,
   Gegenstände und Bandits-Wechsel prüfen. Erst danach kann diese Grundlage als stabil
   bezeichnet werden.

Die Multiplayer-Kapitel der eingereichten Spezifikation wurden wegen der ausdrücklichen
Singleplayer-Eingrenzung nicht umgesetzt.
