# Human Survivors — Singleplayer-Entwicklungsstand

**Aktuelle Zielplattform: ausschließlich Singleplayer, Project Zomboid 42.20.4.**
Die vorherige Multiplayer-Untersuchung ist historisch und blockiert diese Fassung nicht.

Der Mod verwendet die separat installierte **Bandits V2**-Engine (`Bandits2`, Workshop
3268487204) für sichtbare menschliche Überlebende, Bewegung und Kampf. Eigener Lua-Code
verwaltet Emotionen, Beziehungen, Gespräche, Aufgaben und echte Gegenstandstransfers.
Es wurde kein Quellcode und kein Asset eines anderen Mods übernommen.

## Jetzt ausprobieren

1. Der lokale Mod liegt unter `mods/HumanNPC`. Installation bzw. Aktualisierung:

   ```powershell
   powershell -ExecutionPolicy Bypass -File .\tools\Install-SinglePlayer.ps1
   ```

2. Project Zomboid starten. Für eine **neue Singleplayer-Testwelt** `Bandits` und
   `Human Survivors - Singleplayer Prototype` aktivieren. **True Companions deaktivieren**,
   weil beide Erweiterungen eigene Begleiterprogramme verwenden. Der alte
   `HumanNPCProbe` wird nicht benötigt. Die übrigen Mods zum ersten Test weglassen.
3. In einer neuen Testwelt **rechtsklicken** → **Human NPC: Settings**.
   Dort Debug Mode / Ignore Mode setzen. Alternativ Esc → Options → Mods →
   Human Survivors. Mit Debug Mode: NPCs frei spawnen, einzeln löschen, Stats und Direktbefehle.
   Ohne Debug Mode stehen nur Gespräche per Textchat zur Verfügung. Änderungen
   gelten sofort, auch für ein bereits geöffnetes Gesprächsfenster.
   Ignore Mode: NPCs behandeln dich als unsichtbar.
4. **Follow**, **Stay here**, **Cancel task** und **Give bandage** funktionieren ohne Gemini.
   Das große Texteingabefeld ist der normale Gesprächsweg. **Profile** zeigt Hintergrund,
   Fähigkeiten und akute Emotionen; **Memories** zeigt wichtige Erinnerungen.
5. Für echte Freitextgespräche den Bridge-Prozess in einem PowerShell-Fenster starten:

   ```powershell
   powershell -ExecutionPolicy Bypass -File .\tools\Start-Bridge.ps1
   ```

   Der Starter übernimmt `GEMINI_API_KEY` und `GEMINI_MODEL` aus `.env` im Projektordner.
   Dort den API-Key und die Modell-ID eintragen; `.env.example` ist die leere Vorlage.
   Reihenfolge: vorhandene Prozess-Umgebungsvariablen → `.env` → Abfrage fehlender Angaben.
   Der Key wird bei der Abfrage verdeckt gelesen und nicht automatisch gespeichert.
   Die lokale `.env` ist von Git ausgeschlossen. Das Fenster offen lassen; mit Strg+C beenden.
6. Zum Holen eines Gegenstands neben einen Weltcontainer stellen, rechtsklicken und
   **Permit NPC fetch: [Gegenstand]** wählen. Danach beispielsweise schreiben:
   **“Fetch the marked bandage, then stay here.”** Gleiche Gegenstände werden durch die
   angezeigte Item-ID unterschieden; bei Unklarheit soll der NPC nachfragen.

Vom NPC begonnene Gespräche (Begrüßung, Vertrauensfrage, Wachposten, Versorgungsbitte)
werden über die LLM-Bridge formuliert. Fehlt die Bridge oder schlägt die Anfrage fehl,
wird kein vorgefertigter Gesprächseinstieg gesprochen. Ein Fehlerhinweis erscheint im
Status. Nach Updates auch die Bridge neu starten.

Folgen mit Plündern nutzt einen dauerhaften Folgeauftrag mit Nebenaktivität:
Neue Beute wird innerhalb von 3 Feldern zum Spieler gesucht, ab mehr als 6 Feldern
wird der Abstecher abgebrochen. Volles Inventar und unerreichbare Beute beenden den
Folgeauftrag nicht. Das Modell kann diese Kombination mit `side_activity="loot"`
vorschlagen; einfaches „Follow me, we are going to loot“ funktioniert auch lokal.
Kampf unterbricht Nebenaktivitäten. Die Kampfsteuerung verfolgt das aktuelle Ziel,
nutzt Waffenreichweite und native Bandits-Aktionen; Spielerabwehr bleibt im
HumanNPC-Programm. Ghost-Modus des Spielers wird weiterhin respektiert.

Ohne Bridge/Key bzw. bei Fehlern beantwortet der NPC Spielereingaben mit einem kurzen festen Text. Neue
Freitextaufgaben werden dann nicht übernommen; bestehende Aufgaben und direkte Knöpfe
bleiben verfügbar. Es gibt keine simulierten Gemini-Antworten.

Verbindung unabhängig vom Spiel prüfen: `powershell -ExecutionPolicy Bypass -File .\tools\Start-Bridge.ps1 -Check`.
Das sendet genau eine kurze Testnachricht an Gemini und verändert keine Spielanfragen.
HTTP-Fehler zeigen jetzt die konkrete Nummer; 503 bedeutet vorübergehend nicht verfügbar.

## Aktuelle Korrekturen: Bewegung, Ignore und Gespräche

- Verfolgung führt laufende Pfade nach, statt sie bei jeder Zielbewegung abzubrechen.
  Bewegungsaufträge bleiben bei Fortschritt aktiv; festgefahrene Pfade laufen weiterhin ab.
  Die normale Zombie-Steuerung wird entsprechend Bandits im Singleplayer unterdrückt.
- Ignore Mode beendet Annäherungen und offene Gespräche, pausiert Folgeaufträge und
  Spielerfeindschaft und lässt eigene Aktivitäten weiterlaufen. Aufträge und Erinnerungen
  bleiben erhalten. Zum Reden Ignore Mode ausschalten. Ruhige NPCs unternehmen nun
  regelmäßig kurze Erkundungen, statt zunächst vier Spielstunden untätig zu bleiben.
- Bridge-Standard: 30 Anfragen/Minute, keine zusätzliche NPC-Sperre, kein Gesamtlimit
  pro Prozess. `max_requests_per_run: 0` bedeutet unbegrenzt; positive Werte bleiben als
  optionales Budget wirksam. `npc_cooldown_seconds` ist optional. Lokale Minutenlimits
  zeigen die verbleibende Wartezeit; Anbieterlimits (HTTP 429) gelten weiterhin.
- Gespräche unterscheiden Erstkontakt, Kennenlernen und vertraute Begegnungen. Begrüßungen
  starten keine automatische Vertrauensbefragung. Charakterzüge und die Sprache des
  Spielers prägen die Antworten; dringende Verletzungen können Smalltalk unterbrechen.

Nach diesem Update **Spiel und Bridge neu starten**. Automatisierte Tests verwenden
Spiel-/API-Mocks; Bewegungsbild und Dialogqualität wurden noch nicht live abgenommen.

## Eigenständiger Alltag ohne Befehle

NPCs suchen vorsorglich Nahrung, Wasser, Verbände und brauchbare Waffen. Erschöpfung
führt weiterhin zur Ruheplatzsuche; Essen, Trinken und eigene Wundversorgung haben
jetzt auch während der Vorratssuche Vorrang. Die bloße Nähe zum Spieler hält ihre
Eigenständigkeit nicht mehr dauerhaft an.

Die lokale Navigation (`HN/Navigation.lua`) plant kostenbasiert über freie Felder und
prüft jede Kante einzeln: Wände, Fenster, Türen und niedrige Zäune werden an der
richtigen Kante (Nord/West) erkannt, hohe Zäune nicht beklettert. Unverschlossene Türen
dürfen im Pfad liegen und werden unterwegs geöffnet. Fortschritt heißt Annäherung an den
aktuellen Wegpunkt; Pendeln oder an Wänden Entlangrutschen gilt nach vier Sekunden als
festgesteckt. Die blockierende Kante wird drei Minuten gemieden und bis zu zweimal neu
geroutet, danach weicht der NPC auf freien Boden aus und meidet das Ziel eine Minute.
Treppen sind Teil des Routen-Graphs; pro Gebäude und Etage merkt sich der NPC den Exit
(Treppe bzw. Tür), über den er gekommen ist, und verlässt Häuser Etage für Etage auf diesem
Weg. Büsche und Bäume kosten Zusatzschritte und werden umgangen, wenn es sich lohnt.
Besuchte 3×3-Bereiche werden fünf Minuten niedriger bewertet. Volles Inventar beendet
die Auswahl des betreffenden Gegenstands; erfolgreiche Transfers behalten die Identität
des echten Items bei.

Grenzen: Routen bis 48 Felder (A*, über bis zu zwei Etagen, mit Bogen um gemerkte
Gefahrenzonen), keine Stadtplanung. Bandits führt die Bewegungen weiterhin aus.
153 Mock-Tests bestanden; eine In-game-Abnahme steht aus.

## Implementierter Stand

- Zufälliger ehemaliger Beruf aus 24 Profilen, Alter und Familienstand mit passender
  Hintergrundgeschichte. Stärke beeinflusst Lebenspunkte, Kampferfahrung die Zielgenauigkeit,
  Medizin die Bandagenwirkung und Ausdauer Hunger/Anlaufverzögerung. Technik, Soziales und
  Ortskenntnis dienen zunächst als Charakterkontext; sie schalten kein Crafting frei.
- Moral (0–100), Vertrauen und Sympathie getrennt. Beobachtete Tötungen feindlicher NPCs
  geben keinen Moralabzug; neutrale/freundliche Opfer schädigen Vertrauen und Beziehung,
  bei hoher Moral besonders stark. Ohne beobachteten Spieler als Täter wird ihm nichts angelastet.
- Langfristiges Wohlbefinden und Trauer beeinflussen den emotionalen Grundzustand.
  Kurzzeitige Freude beseitigt die Trauer nicht. Erinnerungen verlieren abhängig von ihrer
  Wichtigkeit zuerst Details und später den gesamten Eintrag.
- Eigenständiges Annähern und konkrete Vertrauensfragen bei geringem Vertrauen; Forderungen
  nach Essen oder sauberen Bandagen. Nach der Bitte einen Gegenstand aus dem **Hauptinventar**
  in unmittelbarer Nähe droppen. Der NPC hebt ihn auf und verwendet ihn bei Bedarf.
- Sechs begrenzte, ganzzahlige Emotionen einschließlich Sicherheitsgefühl; individuelle Baselines und allmählicher
  Abbau über Spielzeit; getrennte Spieler- und NPC-Beziehungen.
- Reaktionen auf Verletzung, Bedrohung, Gesellschaft, längere Abwesenheit, übergebene
  Bandagen sowie Aufgabenabschluss/-fehler. Keine Punkte für wiederholte Gesprächszeilen.
- Vertrauens-/Versorgungsansprache und regelbasierte NPC-Unterhaltungen mit Cooldowns.
- Freitextfenster, strukturierte Gemini-Vorschläge mit semantischen Ereignissen, lokale
  Validierung und feste Antworten bei API-Ausfällen.
- Eigenständiges Gehirn ohne LLM: gewichtete Bedürfnisse, Tagesform und ein Tagesplan mit
  Zielen und Energie-Budget („Mir geht's schlecht, aber ich habe Hunger, also gehe ich trotzdem“),
  Ortsgedächtnis für Vorräte, Wasserquellen, Zuhause und Gefahrenzonen. Das LLM ordnet den
  Tagesplan einmal pro Tag, entscheidet nur knappe Fälle und kennt im Gespräch Tagesform und
  Plan; Ratschläge des Spielers können den Plan ändern
  ([§2.10–2.11](docs/behavior-system/NPC-Behavior.md)).
- Priorisierte Aufgaben mit Abhängigkeiten, Folgen, Warten, Abholen/Zustellen eines
  vorhandenen Gegenstands, Positionswechsel, Bewachen, Patrouille, Aufheben, Übergeben,
  Ausruhen, Abbruch/Ersetzen, Gefahrpause und begrenzte Stillstandsversuche.
- Zustand in `ModData`, echte Inventarobjekte statt Kopien, englische Spieloberfläche.
- Dauerhafte UUIDs, Vorname/Nachname, zehn Persönlichkeitswerte, zusätzliche Bedürfnisse
  und Beziehungskanäle; Migration vorhandener NPCs auf Datenversion 3.
- Dauerhafte Beziehungen zu direkt getroffenen NPCs und zum Spieler mit Vertrauen,
  Sympathie, Respekt, Angst, Schuld und Vertrautheit. Die Schaltfläche **Relations** zeigt sie.
  Benachbarte neue NPCs können lokale Gruppen bilden; vertraute NPCs lassen sich über
  **Invite group** in eine gespeicherte Spielergruppe aufnehmen.
- Altersverteilung 70/20/9/0,9/0,1 Prozent. 16–18-Jährige sind Schüler;
  19–24-Jährige sind mit 30/50/20 Prozent Studenten/Auszubildende/anderweitig beschäftigt.
  Startausrüstung folgt den Chancen aus dem Konzept, mit garantierter Pistole, geladenen
  Magazinen und Schutzweste für Soldaten und Polizisten.
- Weibliche und männliche NPCs besitzen ein dauerhaftes Erscheinungsbild mit Hauttyp,
  Haarfarbe, Frisur und gegebenenfalls Bart. Berufskleidung wird als echte Kleidung
  angelegt und über Bandits sichtbar gemacht. Taschen und Schutzwesten werden getragen.
  Startwaffen laufen über Bandits' Kampfdaten, damit sie benutzt und beim Tod genau einmal
  als Beute erzeugt werden; sie liegen daher nicht zusätzlich als zweite Inventarkopie vor.
- Deterministische größere Simulations-Tiles mit einmaligem Besiedlungswurf, Vorräten,
  abstraktem Verbrauch, Reisen, Plündern und einfachen Begegnungen. Ein Bandits-Adapter
  bündelt Framework-Aufrufe. Neue abstrakte NPCs können an freien, nicht sichtbaren
  Positionen materialisiert werden.

**Verifikation:** 153 automatisierte Tests bestanden, darunter Lua-5.1-Ausführung der
Kernlogik und des Adapters mit Spiel-Mocks. Der Fetch-Test prüft Bewegungsschritte,
Aufgabenfolge und die Identität desselben übertragenen Gegenstands. Der Python-Bridge
wurde mit Offline-, Zeitüberschreitungs- und Rate-Limit-Fällen getestet.

**Noch nicht verifiziert:** die neue Weltpopulation und Materialisierung, Animationen,
echtes Pathfinding, UI, Kampfunterbrechungen und Speichern/Laden der Bandits-Akteure im
laufenden Singleplayer-Spiel.
Der Nutzer hat Spawning und teilweise funktionierende Gespräche der Vorfassung bestätigt.
Für diese Erweiterung wurde hier kein echter Gemini-Aufruf ausgeführt. Dieser Stand ist
ein installierbarer Entwicklungsprototyp, kein bestätigter
vollständiger In-game-Pass. Die frühere erfolgreiche Dedicated-Server-Probe ist **kein**
Nachweis für diese neue Singleplayer-Fassung.

## Weitere Dateien

Neue Aufgaben: Rechtsklick → **mark pointA at my feet**, an eine zweite Stelle gehen und
**pointB** markieren. Anschließend **Patrol A / B** drücken oder „Patrouilliere zwischen
pointA und pointB“ schreiben. „Gehe zu pointA und ruhe dich danach aus“ erzeugt eine Folge.
**Guard here** bewacht die Position mit normaler Bandits-Selbstverteidigung.
Der Rechtsklick beim NPC bietet Bodenitems zum Aufheben und bis zu sechs zuletzt einsortierte,
nicht ausgerüstete Inventaritems zum Übergeben. Im Chat dieselben Items beim Namen nennen.
Unmögliches wie „Baue ein Haus“ soll ausdrücklich abgelehnt werden; unbekannte Ziele werden
nachgefragt. Unter Vertrauen −25 verweigert der NPC Hol- und Patrouillenaufträge.

Die aktuelle Vorgabe ersetzt die frühere Altersverteilung: 16–25: 70 %, 26–35: 20 %,
36–45: 9 %, 46–50: 0,9 %, 55–75: 0,1 %. Bereits erzeugte Profile bleiben unverändert.
Bestehende NPC-Daten werden auf Version 3 ergänzt; Beziehungen und Emotionen bleiben erhalten.
Nach dem Update **Spiel und Bridge vollständig neu starten**.

Der neue Simulationsmodus ist eine testbare Grundlage, **noch keine vollständig abgenommene
Version 1**. Insbesondere wird ein bereits sichtbarer NPC nicht automatisch abstrahiert:
Bandits speichert seinen Zustand und das echte Inventar nicht über einen dafür geprüften
Entfernungs- und Wiederherstellungsweg. Weitere Grenzen und nächste Schritte stehen in
[Version-1-Status](docs/version1-status.md).

- [Singleplayer-Testablauf und bekannte Grenzen](docs/singleplayer-acceptance.md)
- [Version-1-Status und verbleibende Arbeiten](docs/version1-status.md)
- [Erweitertes Konzept und Bewertung](docs/konzept-bewertung.md)
- [Architektur, Emotionsregeln und Bridge-Konfiguration](docs/singleplayer-architecture.md)
- `bridge/config.example.json`: Konfiguration ohne Geheimnisse.
- `mods/HumanNPC/42/media/lua/shared/HN/Config.lua`: Startwerte und Spielregeln.
- [Historische Multiplayer-Befunde](docs/foundation.md)

Tests erneut ausführen:

```powershell
python -m pip install --target artifacts/testdeps -r requirements-test.txt
python -m unittest discover -s tests -v
```

Aktuelle und installierte Spielversion wurden am 21.09.2026 gegen den
[offiziellen Versionsendpunkt](https://projectzomboid.com/version_announce/) und das lokale
Spiel geprüft. Die API-Grundlage ist die offizielle
[Gemini generateContent-Dokumentation](https://ai.google.dev/api/generate-content).
