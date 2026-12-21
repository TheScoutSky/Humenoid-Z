# NPC Behavior

# 1. Tiles

Die vollständige Map ist in Vierecke unterteilt (recht große). Also wie ein großes Schachbrett.

Ein Tile stellt dabei ein größeres Gebiet da. Zum Beispiel ein Teil einer Stadt, ein Wohngebiet, ein Industriegebiet, ein Wald oder ein Teil einer Landstraße.

Jedes Tile kennt seine umliegenden Tiles. Ein Tile kann also immer wissen welche Tiles direkt oben, unten, links, rechts oder diagonal daneben liegen.

## 1.1 Tile Daten

Jedes Tile speichert folgende Daten:

- Tile-ID
- Position des Tiles auf der Map
- Benachbarte Tiles
- Typ des Gebietes
- Stadt zu der das Tile gehört
- Anzahl der Gebäude
- Anzahl der Fahrzeuge
- Ungefähre Zombie-Anzahl
- Ungefähre Loot-Menge
- NPCs die sich in dem Tile befinden
- Gruppen die sich in dem Tile befinden
- Fraktion die das Tile kontrolliert
- Gefahren-Level
- Zeitpunkt der letzten Berechnung

## 1.2 Tile Typen

Folgende Tile Typen soll es geben:

- Innenstadt
- Wohngebiet
- Industriegebiet
- Gewerbegebiet
- Farm
- Landgebiet
- Wald
- Landstraße
- Autobahn
- Sondergebiet

Der Typ des Tiles hat einfluss darauf wie wahrscheinlich dort NPCs, Zombies, Gebäude, Fahrzeuge und gewisse Loot-Arten sind.

## 1.3 Spieler-Tiles

Jeder Spieler hat ein aktuelles Tile.

Das Tile in dem sich der Spieler befindet und alle direkt benachbarten Tiles werden vollständig simuliert.

Im Multiplayer werden die Tiles von allen Spielern zusammengerechnet. Befindet sich ein NPC im selben Tile oder in einem benachbarten Tile von mindestens einem Spieler wird er real simuliert.

Dabei ist es egal ob der Spieler den NPC sehen kann oder nicht.

# 2. Reale Simulation

Wenn der NPC in dem selben Tile oder in den benachbarten Tiles ist wird er genau simuliert.

Der NPC existiert dann als normale Figur in der Welt. Er bewegt sich normal, benutzt Türen, läuft durch Gebäude, nimmt Gegenstände auf, kämpft, versteckt sich und kann mit Spielern oder NPCs reden.

Jeder NPC hat gleichzeitig einen **State** und eine **Activity**.

Der State beschreibt **wie** sich der NPC verhält.

Die Activity beschreibt **was** der NPC gerade macht.

Beispiel:

- State: Careful
- Activity: Looting

Der NPC lootet in diesem Fall weiter, bewegt sich dabei aber langsam, sneaked und versucht Gefahren aus dem Weg zu gehen.

## 2.1 States

States beschreiben den Zustand eines NPCs. Es hat einfluss wie die Tasks ausgeführt werden.

Der State kann die momentane Activity beeinflussen, pausieren oder vollständig unterbrechen.

### 2.1.1 Idle State

Im Idle State verhält sich der NPC sehr normal ohne irgendwelche Beeinflussungen.

Der NPC:

- läuft mit normaler Geschwindigkeit
- benutzt seine Waffe nur wenn er sie benötigt
- führt seine Haupt-Task normal aus
- kann eine Neben-Task ausführen
- redet normal mit anderen NPCs oder Spielern
- reagiert auf Geräusche, aber verfolgt nicht jedes Geräusch sofort
- versucht unnötige Kämpfe zu vermeiden

### 2.1.2 Careful State

In diesem State sneaked der NPC dauerhaft und versucht sich weit von Zombies / Spielern die er nicht kennt fern zu halten.

Der NPC:

- sneaked dauerhaft
- bewegt sich langsamer
- hält eine vorhandene Waffe bereit
- vermeidet offene Flächen
- bevorzugt Gebäude, Wände, Zäune und andere Deckung
- hält mehr Abstand zu unbekannten Spielern und NPCs
- beobachtet Gefahren länger bevor er weiter geht
- bricht das Looten schneller ab wenn er etwas hört
- öffnet Türen vorsichtiger
- vermeidet unnötige Geräusche
- benutzt Schusswaffen nur bei großer Gefahr

Die aktuelle Activity wird dabei nicht gelöscht. Sie wird nur vorsichtiger ausgeführt.

Umsetzung (`HN/Behavior/States`, `Activities`):

- Careful behält die laufende Activity (z.B. Wandering, Looting). Kurzlebige Reaktionen (Investigating, Hiding, Waiting, Eating …) werden nicht als „laufende Arbeit“ weitergeführt.
- Verstecken nur unter den Bedingungen aus §2.2.7 (stark verletzt, oder große Angst + mehrere Gegner + kein Fluchtweg); sonst sneaked der NPC weiter.
- Gefährliche Geräusche (Gefahr ≥ 3) oder Gruppen-Alarme halten den NPC in Careful, auch ohne sichtbaren Gegner.

### 2.1.3 Danger State

In diesem State versucht der NPC die Gefahr zu beseitigen.

Bevor er den Konflikt sucht prüft er:

- Anzahl der Gegner
- Art der Gegner
- Entfernung der Gegner
- eigene Waffe
- eigene Munition
- eigene Gesundheit
- eigene Ausdauer
- eigene Verletzungen
- vorhandene Verbündete
- mögliche Fluchtwege
- Mut
- Angst
- Aggressivität
- ob eine andere Person beschützt werden muss

Wenn der NPC die Gefahr wahrscheinlich beseitigen kann wechselt seine Activity auf Fighting.

Wenn die Gefahr zu groß ist wechselt er direkt in den Fleeing State.

Der NPC:

- nimmt seine beste passende Waffe in die Hand
- konzentriert sich auf die größte direkte Gefahr
- versucht Verbündete nicht alleine zu lassen
- benutzt vorhandene Deckung
- versucht nicht von Gegnern umzingelt zu werden
- behält einen Fluchtweg
- bricht unwichtige Neben-Tasks ab

### 2.1.4 Fleeing State

In diesem State pausiert der NPC all seine Tasks und rennt soweit weg wie möglich.

Die aktuelle Haupt-Task wird dabei als Memory-Task gespeichert. Sie wird nicht gelöscht.

Der NPC:

- rennt von der größten Gefahr weg
- sucht einen Weg mit möglichst wenigen Gegnern
- versucht Sichtkontakt zu unterbrechen
- schließt wenn möglich Türen hinter sich
- springt nur durch Fenster wenn kein sicherer Weg vorhanden ist
- lässt sehr schwere unwichtige Gegenstände fallen wenn diese die Flucht stark behindern
- kämpft nur wenn sein Weg blockiert ist
- hilft anderen nur wenn seine Beziehung, Loyalität oder Moral stark genug ist
- sucht nach der Flucht einen sicheren Ort

Wenn keine Gefahr mehr in der Nähe ist wechselt der NPC zuerst in den Careful State.

Danach kann die Memory-Task wieder als Haupt-Task eingesetzt werden.

Umsetzung: Ein Wechsel Fleeing → Idle wird immer zu Fleeing → Careful. Die Memory-Task kommt zurück, sobald der NPC in Careful ist und nichts Feindliches mehr wahrnimmt, oder beim Wechsel nach Idle – jeweils erst nach der Prüfung aus §2.6.3.

Umsetzung Anti-Flackern (`Real.choose`, `Danger.response`): Der NPC wechselt nicht ständig zwischen Kämpfen und Fliehen. Der Wechsel zu Flucht/Verstecken geht immer sofort. Zurück zu Kämpfen oder Beobachten erst nach `combatCommitSeconds` (180 Spielsekunden), solange noch ein Gegner wahrgenommen wird; ohne Gegner endet die Bindung sofort. Ein fliehender NPC flieht weiter, bis der Danger Score `fleeHysteresis` (10) unter die Flucht-Schwellen fällt. Der Zustand wird pro Tick nur noch in `Real.choose` gesetzt (nicht zusätzlich durch `Threat.assess` in der Runtime).

## 2.2 Activity

Jeder NPC hat eine **Haupt-Task** und kann dazu noch eine **Neben-Task** haben. Dabei wird die Haupt-Task immer priorisiert.

Zudem haben NPCs eine **Memory-Task**. In diese kommt immer die letzte pausierte Aufgabe die verfolgt wurde.

Eine Memory-Task speichert:

- Task-Typ
- Auftraggeber
- Ziel
- Zielposition
- Ziel-Tile
- Fortschritt
- Priorität
- benötigte Gegenstände
- Grund der Unterbrechung
- Zeitpunkt der Unterbrechung

Wenn eine Gefahr vorbei ist prüft der NPC ob die Memory-Task noch möglich und sinnvoll ist. Wenn ja wird sie wieder als Haupt-Task verwendet.

### 2.2.1 Wandering

Der NPC wandert herum. Er sucht sich ein Tile als Ziel aus und wandert dorthin.

Bei der Auswahl beachtet er:

- Entfernung
- Gefahren-Level
- bekannte Zombie-Gruppen
- bekannte Städte
- bekannte sichere Orte
- vorhandene Ressourcen
- eigene Bedürfnisse
- Erinnerungen
- Fraktionsgebiete
- aktuelle Jahreszeit und Wetter

NPCs bevorzugen grundsätzlich Städte oder bewohnte Gebiete. Bei großer Gefahr, Verletzungen oder Angst können sie stattdessen Wälder oder abgelegene Gebäude wählen.

### 2.2.2 Looting

Der NPC geht in naheliegende Häuser und geht dann von Raum zu Raum und durchsucht die Behälter.

Der NPC nimmt nicht alles mit. Er bewertet Gegenstände anhand von:

- eigenem Bedarf
- Bedarf seiner Gruppe
- Gewicht
- Zustand
- Seltenheit
- Haltbarkeit
- vorhandener Menge im Inventar
- passende Munition
- bessere Waffe als die aktuelle
- aktueller Task

Bereits geplünderte Räume und Häuser werden markiert. Der NPC versucht denselben Raum / dasselbe Gebäude für mehrere Stunden nicht erneut zu looten.

Loot-Gedächtnis (`HN/Behavior/LootMemory`):

- Identität: Raum über `RoomDef:getIDString()`, Gebäude über den Ursprung der `BuildingDef` – stabil über Neuladen. Außenbereiche als 8×8-Areal.
- Behälter: nach dem Durchsuchen 24 Spielstunden gemerkt. Pro Durchsuchen nimmt der NPC das Ziel-Item plus bis zu drei weitere nützliche Items.
- Raum: gilt als geplündert (12 h), wenn kein nützlicher, nicht durchsuchter Behälter mehr erreichbar ist und der Scan aussagekräftig ist: Raum liegt ganz im Scan, der NPC steht darin oder war in der letzten Spielstunde darin.
- Etage: gilt als geplündert (12 h), sobald 80 % ihrer Räume geplündert sind.
- Gebäude: gilt als geplündert (24 h), sobald 80 % aller Räume über alle Etagen geplündert sind (ohne Raumliste: nach 4 Räumen).
- Erkundung beim Looting wertet geplünderte Räume/Etagen/Gebäude stark ab und bevorzugt unbekannte Räume, auch auf anderen Etagen.

Etagen und Ausgänge (`HN/Navigation.lua`):

- Treppen sind Kanten im Routen-Graph (Landing oben ↔ Treppenfuß unten, Vanilla-Geometrie `stairsTN`/`stairsTW`). Routen gehen über bis zu zwei Etagen.
- Pro Gebäude und Etage merkt sich der NPC einen Exit-Point, so wie er gekommen ist: Beim Betreten die Tür (Innen-Tile → Außen-Tile), beim Treppensteigen die Treppe (Landing → untere Etage).
- Verlassen erfolgt Etage für Etage: obere Etage → gemerkte Treppe nach unten, Erdgeschoss → gemerkte Tür nach draußen. Ist kein Exit bekannt oder erreichbar, sucht er die nächste Treppe nach unten bzw. das nächste Außen-Tile.
- Der NPC verlässt ein Gebäude, wenn es beim Looting als geplündert gilt, wenn Erkundung dort nichts Neues mehr findet, wenn er die Suche aufgibt oder wenn Routen auf einer oberen Etage wiederholt scheitern. Beim Verstecken / Bett-Suchen bleibt er drinnen.

Büsche und Bäume verlangsamen und kosten im Routen-Graph zusätzlich (Busch +4, Baum +5 Schritte); der NPC geht außen herum, wenn der Umweg kürzer ist.

Der NPC durchsucht ein Gebäude in folgender Reihenfolge:

1. Gebäude von außen beobachten
2. sichtbare Zombies prüfen
3. Eingang auswählen
4. Raum betreten
5. Raum sichern
6. Behälter durchsuchen
7. wichtige Gegenstände aufnehmen
8. nächsten Raum auswählen
9. Gebäude verlassen wenn es leer oder zu gefährlich ist

Wenn der NPC ein gefährliches Geräusch hört pausiert er das Looting und prüft die Gefahr.

### 2.2.3 Fighting

Der NPC kämpft gegen seine Gegner.

Er wählt sein Ziel anhand von:

- direkter Gefahr
- Entfernung
- Ziel das ihn angreift
- Ziel das einen Verbündeten angreift
- Waffe des Gegners
- Verletzungszustand des Gegners
- Möglichkeit das Ziel schnell auszuschalten

Fighting kann nur aktiv bleiben solange der NPC im Danger State ist.

Wird die Gefahr zu groß wechselt der NPC in den Fleeing State.

### 2.2.4 Conversation

Der NPC bleibt in der Nähe vom Spieler / NPC stehen, guckt ihn an und unterhält sich mit ihm.

Während des Gesprächs:

- hält der NPC einen natürlichen Abstand
- dreht er sich zum Gesprächspartner
- unterbricht er unwichtige Neben-Tasks
- beobachtet er trotzdem seine Umgebung
- kann er bei Gefahr das Gespräch sofort abbrechen
- verändert das Gespräch Gefühle, Beziehungen und Erinnerungen
- können Tasks angenommen, abgelehnt oder verhandelt werden

Bei einem Gespräch mit einem Spieler kann ein LLM verwendet werden.

Bei einem Gespräch zwischen NPCs wird kein LLM verwendet.

### 2.2.5 Guarding

Der NPC beschützt einen markierten Bereich. Er tötet Zombies die zu nahe kommen und konfrontiert andere Spieler / NPCs.

Der Guard-Bereich besitzt:

- Mittelpunkt
- Radius
- erlaubte Personen
- verbotene Personen
- erlaubte Fraktionen
- Alarm-Level

Der NPC:

- läuft innerhalb des Bereiches herum
- kontrolliert Eingänge
- untersucht Geräusche
- warnt unbekannte Personen zuerst
- greift nicht sofort jeden unbekannten Spieler an
- meldet Gefahren an andere Gruppenmitglieder
- verfolgt Gegner nur bis zu einer maximalen Entfernung
- kehrt danach in den Guard-Bereich zurück

Umsetzung (`HN/Life.lua`, `Real.choose`): Guard-Bereich = Zielposition + Radius 6 (`guardRadius`). Etwa alle 25 s geht der NPC einen Punkt auf 60 % des Radius ab, wartet dort kurz und kehrt zur Mitte zurück. Ist er weiter als Radius + 8 Tiles (`guardChase`) weg, bricht er die Verfolgung ab und kehrt zurück (außer ein Gegner steht direkt vor ihm oder ein Spieler ist feindlich). Geräusche im Guard-Bereich werden untersucht. Unbekannte Spieler werden zuerst angesprochen bzw. gewarnt.

### 2.2.6 Resting

Der NPC sucht sich einen sicheren Raum und ruht sich darin aus.

Ein Raum gilt als sicher wenn:

- keine Gegner darin sind
- keine Gegner direkt davor stehen
- eine Tür vorhanden ist
- die Tür geschlossen werden kann
- möglichst wenige offene Fenster vorhanden sind
- ein Fluchtweg vorhanden ist

Der NPC setzt sich oder bleibt ruhig stehen. Dabei regeneriert er Ausdauer und reduziert leichte Erschöpfung.

### 2.2.7 Hiding

Der NPC sucht sich einen sicheren Raum und verbleibt in diesem. Er hat immer seine Waffe in der Hand und ist bereit zum kämpfen.

Der NPC:

- schließt die Tür
- macht kein unnötiges Geräusch
- bleibt von Fenstern fern
- beobachtet mögliche Eingänge
- verlässt das Versteck nicht nur weil sein Angst-Wert gesunken ist
- wartet zusätzlich bis für eine gewisse Zeit keine Gefahr gesehen oder gehört wurde

Wenn das Versteck entdeckt wird kann er kämpfen oder erneut fliehen.

Verstecken ist die letzte Option. Normalerweise flieht der NPC (weglaufen) oder kämpft. Er versteckt sich nur, wenn:

- er stark verletzt ist, oder
- er große Angst hat, mehr als ein Gegner da ist und es keinen Fluchtweg gibt (z.B. überall Zombies im Haus)

Umsetzung Auslöser (`Danger.hideReason`, `Real.choose`, `Runtime` Fluchtweg): Hiding nur bei Gesundheit ≤ `hideHealth` (0.35) oder bei Angst ≥ `hideFear` (30), mindestens `hideMinThreats` (2) Gegnern und `escape=false`. Kein Fluchtweg heißt: kein freies Feld ohne Zombie in 5–8 Tiles weg vom Gegner (5 Richtungen geprüft) oder Zombies auf 3 von 4 Seiten innerhalb `hideSurroundRange` (`Danger.surrounded`). Sonst wird aus Fleeing die Aktion `Flee` (`NearbyActions.fleeStep`: zum Fluchtfeld rennen bzw. schleichen, ohne Fluchtfeld Abstand halten per Kite). Unbewaffnet neben dem Spieler wird beobachtet statt versteckt. Thinking darf Hiding nicht wählen.

Umsetzung (`NearbyActions.findHideout` / `hideStep`, `Real.choose`): Aus den erreichbaren Feldern (`Nav.scan`, Radius `hideSearchRadius`) wird ein Innenraum gewählt. Bevorzugt werden Räume, deren Ausgänge nur Türen sind (keine offenen Durchgänge), mit wenigen Fenstern, weg vom letzten Gegner. Räume, in denen der Gegner steht, sind ausgeschlossen. Der Weg dorthin wird geschlichen (`SneakWalk`), nur bei einem alarmierten Gegner unter 4 Tiles wird gerannt. Im Raum schließt der NPC alle Türen von innen, geht von Fenstern weg und blickt zur Tür. Der Hide-Latch hält ihn im Versteck, bis `hideCalmSeconds` lang nichts wahrgenommen wurde (bei Angst > 25 doppelt so lange). Ohne je wahrgenommene Gefahr greift der Latch nicht. Wird er entdeckt (triggered), übernehmen wieder die normalen Flucht- und Kampfregeln. Unsichtbare Zombies zählen nur bis `zombieHearRange` (4 Tiles). Ein Zombie, der den Spieler jagt, alarmiert den NPC nur, wenn der NPC ihn sieht. Das Angst-Event „threatened“ feuert höchstens alle `threatenedEventHours`.

### 2.2.8 Traveling

Der NPC bewegt sich gezielt zu einem anderen Tile oder einer genauen Position.

Traveling wird für Wandering, Spieler-Tasks, Rückkehr zur Basis oder das Treffen einer Person verwendet.

Der NPC berechnet seine Route neu wenn:

- der Weg blockiert ist
- eine große Zombie-Gruppe auf dem Weg steht
- ein Gebiet zu gefährlich geworden ist
- das Ziel nicht mehr existiert
- ein wichtigerer Task entsteht

### 2.2.9 Following

Der NPC folgt einem Spieler oder einem anderen NPC.

Er versucht:

- einen normalen Abstand zu halten
- nicht direkt vor das Ziel zu laufen
- nicht dauerhaft den selben Weg zu blockieren
- bei schneller Bewegung aufzuholen
- bei Gefahr Deckung oder einen sicheren Weg zu nutzen
- dem Ziel nicht in einen offensichtlich tödlichen Bereich zu folgen

Wenn das Ziel nicht mehr gefunden wird geht Following in Waiting oder Traveling zur letzten bekannten Position über.

### 2.2.10 Waiting

Der NPC wartet an einer Position oder in einem markierten Bereich.

Er darf sich innerhalb eines kleinen Radius bewegen, sich setzen, essen, trinken oder seine Wunden versorgen.

Bei Gefahr darf er die Position verlassen. Danach versucht er zurückzukehren.

### 2.2.11 Eating / Drinking

Der NPC benutzt Nahrung oder Getränke aus seinem Inventar.

Er wählt zuerst:

- geöffnete Gegenstände
- verderbliche Nahrung
- Nahrung mit schlechtem Zustand
- passende Menge für seinen Bedarf

Seltene oder wichtige Vorräte werden nicht unnötig verbraucht.

Umsetzung (`HN/Life.lua` `selfCare`, `Needs.foodPriority`): Nur ohne direkte Gefahr, höchstens alle 15 Spielminuten. Reihenfolge: Verband bei Verletzung/Blutung → Wasser (jeder Behälter mit sauberem Wasser) → Nahrung. Bei der Nahrung gewinnt: angebrochen > verderblich (je älter, desto früher) > lang haltbar (wird geschont, außer bei kritischem Hunger). Die Portionsgröße wird am aktuellen Hunger gemessen. Die Activity wird dabei als Eating / Drinking / Healing gesetzt.

### 2.2.12 Healing

Der NPC versorgt seine Verletzungen oder die Verletzungen eines anderen NPCs.

Der NPC benötigt:

- passende medizinische Gegenstände
- genug Zeit
- einen ausreichend sicheren Ort
- genug medizinische Fähigkeit für die Behandlung

Starke Blutungen haben eine höhere Priorität als andere Verletzungen.

### 2.2.13 Sleeping

Der NPC sucht einen sicheren Schlafplatz.

Er bevorzugt:

1. Bett in einer sicheren Basis
2. Bett in einem geschlossenen Raum
3. Sofa oder Stuhl
4. Boden in einem sicheren Raum

Mindestens ein Gruppenmitglied kann Wache halten wenn die Umgebung nicht vollständig sicher ist.

### 2.2.14 Investigating

Der NPC untersucht ein Geräusch, eine offene Tür, eine Leiche, ein verlassenes Fahrzeug oder eine andere Auffälligkeit.

Er bewegt sich dabei abhängig von seinem State normal oder vorsichtig.

Wenn er eine Gefahr findet wechselt sein State zu Danger, Careful oder Fleeing.

Umsetzung (Legacy-Action `Investigate`, `HN/NearbyActions.lua`): Ausgelöst durch Geräusche mit Gefahr 3–5 ohne sichtbaren Gegner und ohne Spieler-Auftrag (Guards nur innerhalb ihres Bereichs). Der NPC sneaked per Navigation zur ungefähren Position, sieht sich 6 s um und gibt nach spätestens 60 s (`investigateSeconds`) auf. Dasselbe Geräusch wird nicht zweimal untersucht. Geräusche mit Gefahr ≥ 6 (Schüsse, Alarm, Hupe, Schreie) werden nie angesteuert: Der NPC bleibt vorsichtig stehen, Looting pausiert.

### 2.2.15 Patrolling

Der NPC läuft eine festgelegte Route oder mehrere Punkte innerhalb eines Gebietes ab.

Er prüft dabei:

- Eingänge
- Zäune
- Türen
- Zombie-Aktivität
- unbekannte Personen
- beschädigte Barrikaden

### 2.2.16 Trading

Der NPC tauscht Gegenstände mit einem Spieler oder NPC.

Der Wert eines Gegenstandes hängt ab von:

- eigenem Bedarf
- Bedarf der Gruppe
- Seltenheit
- Zustand
- Beziehung zum Handelspartner
- Gefahr im Gebiet

Trading wird bei Gefahr sofort pausiert.

### 2.2.17 Thinking

Thinking ist eine kurze Entscheidungs-Activity. Der NPC bewertet seinen Zustand und wählt die nächste Activity.

Dabei werden dem LLM nur kompakte Daten geschickt:

- aktueller State und Activity
- kritische Needs (Hunger, Durst, Energie, Schmerz)
- grobe Emotionswerte
- Inventar-Zusammenfassung (Nahrung, Wasser, Verbände, Nahkampf-/Schusswaffe vorhanden)
- bekannte Gefahr / Zombie-Gruppen-Tier
- erlaubte Options-Liste
- ob die nähere Umgebung schon geplündert wurde

Das LLM antwortet nur mit:

```json
{"activity":"<eine Option>","reason":"<kurz>"}
```

Regeln:

- Thinking wird selten ausgelöst (Cooldownzeit, Session-Budget).
- Thinking verbraucht möglichst wenig Tokens (kurze System-Prompt, kleine JSON-Antwort).
- Thinking läuft nur im Idle oder Careful State ohne Spieler-Auftrag und ohne direkte Gefahr.
- Fighting, Conversation, Following und Trading sind keine Thinking-Ergebnisse.
- Nach der Entscheidung wird die gewählte Activity als Main-Task gesetzt.
- Scheitert der LLM-Aufruf, fällt der NPC auf Wandering zurück.

Umsetzung (Rework): Das Gehirn (§2.10) entscheidet selbst. Thinking wird nur noch gefragt, wenn die beiden besten Absichten knapp beieinander liegen; `thinking.close` enthält die drei besten Absichten mit Nutzen. Die Wahl des LLM gibt der passenden Absicht eine Stunde lang einen Bonus, statt sie zu erzwingen.

Tagesplan-Anfrage (`mode='plan'`): Einmal pro Tagesplan schickt der NPC seine Kandidaten (id, Grund, Pflicht), Tagesform, Budget, Vorrat, Kern-Traits und Persönlichkeit. Das LLM antwortet nur mit `{"order":[...],"thought":"..."}`. Bridge und Lua prüfen: nur bekannte Kandidaten, keine Duplikate. Pflichtziele bleiben vorne, das Budget wird lokal durchgesetzt, weggelassene Ziele fallen heute aus. Schlägt die Anfrage fehl, gilt der lokale Plan. Ist der Spieler in der Nähe und vertraut ihm der NPC, sagt er seinen Plan.

Gespräch: `context.mind` enthält Tagesform, aktuelle Absicht, Gedanken, Tagesplan und ob der NPC einen Rat annehmen würde (`takesAdvice`). Gibt der Spieler einen Rat („Such erst Wasser“), antwortet das LLM mit `plan_advice` (Ziel und wörtliches Zitat). Ohne passendes Zitat wird der Rat verworfen; ob der NPC ihn befolgt, entscheiden Vertrauen, Anpassungsfähigkeit und Loyalität.

## 2.3 Sichtfeld

Ein NPC hat ein dreieckförmiges Sichtfeld vor sich. Ebenfalls nimmt er Geräusche bis zu einem gewissen Radius wahr.

Er soll Zombies (auch Gruppen als ganzes), Spieler, NPCs, Gebäude, Fahrzeuge und Hindernisse wahrnehmen können.

Die Sichtweite wird beeinflusst durch:

- Blickrichtung
- Entfernung
- Tageszeit
- Licht
- Wetter
- Gebäude
- Wände
- Bäume
- Fahrzeuge
- Schleichen des Ziels
- Bewegung des Ziels
- Wahrnehmungsfähigkeit des NPCs
- Panik und Verletzungen

Der NPC sieht nicht automatisch alles im Sichtfeld. Je weiter ein Ziel entfernt oder verdeckt ist desto schwerer wird es erkannt.

Umsetzung (`HN/Behavior/Perception`, `Runtime.updateNPC`):

- Sichtweite 18 Tiles, Kegel ±70° um die Blickrichtung; alles in Armlänge (≤ 1,5) wird immer bemerkt.
- Faktoren: Nacht (21–5 Uhr) ×0,55, Nebel ×0,7 bzw. Regen ×0,85, schleichendes Ziel ×0,6, bewegtes Ziel ×1,15, Panik ≥ 50 ×0,8, starke Verletzung ×0,9, Deckung ×0,6, Scouting-Skill ±.
- Ein Gegner zählt, wenn die Engine Sichtlinie meldet und er innerhalb dieser Sichtweite ist, oder wenn er näher als 8 Tiles ist (gehört).

### 2.3.1 Zombie im Sichtfeld

Sollte sich ein Zombie im Sichtfeld befinden bewertet der NPC zuerst die Entfernung und ob der Zombie ihn bemerkt hat.

Wenn der Zombie weit entfernt ist und den NPC nicht bemerkt hat:

- wird die aktuelle Activity fortgesetzt
- der Zombie wird gespeichert
- der NPC hält mehr Abstand
- bei mehreren Zombies kann er in den Careful State wechseln

Wenn der Zombie nah ist oder den NPC bemerkt hat:

- wird die aktuelle Gefahr berechnet
- der NPC wechselt zu Danger oder Fleeing
- die aktuelle Activity wird pausiert

### 2.3.2 Zombie-Gruppe im Sichtfeld

Mehrere Zombies die nahe zusammen stehen werden zusätzlich als Gruppe erkannt.

Die Gruppe speichert:

- ungefähre Anzahl
- Mittelpunkt
- Bewegungsrichtung
- Entfernung
- ob einzelne Zombies getriggert sind
- geschätztes Gefahren-Level

Der NPC muss nicht jeden Zombie einzeln dauerhaft berechnen um zu entscheiden ob er die Gruppe umgehen sollte.

### 2.3.3 Spieler / NPC im Sichtfeld

Wenn ein Spieler oder NPC gesehen wird prüft der NPC:

- ist die Person bekannt
- persönliche Beziehung
- Fraktion
- sichtbare Waffe
- Waffe in der Hand
- momentanes Verhalten
- Entfernung
- Anzahl der Begleiter
- letzte bekannte feindliche Handlung

Eine unbekannte Person wird nicht automatisch als Feind behandelt.

Mögliche Reaktionen:

- ignorieren
- beobachten
- Abstand halten
- begrüßen
- ansprechen
- warnen
- Waffe bereit halten
- fliehen
- angreifen

### 2.3.4 Gebäude im Sichtfeld

Der NPC erkennt Gebäude und kann sie grob bewerten.

Er erkennt:

- Eingänge
- Fenster
- offene oder zerstörte Türen
- sichtbare Zombies
- Licht
- Geräusche
- mögliche Loot-Art anhand des Gebäudes
- ob das Gebäude bereits durchsucht wurde
- ob das Gebäude zu einer Basis gehört

### 2.3.5 Fahrzeuge im Sichtfeld

Der NPC erkennt Fahrzeuge und speichert deren Position.

Wenn möglich erkennt er:

- Fahrzeugtyp
- sichtbaren Zustand
- offene Türen
- laufenden Motor
- Personen im Fahrzeug
- ungefähren Stauraum
- ob das Fahrzeug zu einer bekannten Gruppe gehört

### 2.3.6 Hindernisse

Der NPC nimmt Hindernisse bei der Wegfindung wahr.

Dazu zählen:

- Wände
- Zäune
- geschlossene Türen
- verschlossene Türen
- Fenster
- Fahrzeuge
- Möbel
- Feuer
- große Zombie-Gruppen

Wenn ein Weg mehrfach nicht funktioniert wird er für eine gewisse Zeit als blockiert gespeichert.

### 2.3.7 Geräusche

Geräusche werden in einem Radius wahrgenommen.

Jedes Geräusch hat:

- Position
- Lautstärke
- Art
- Zeitpunkt
- vermutete Gefahr

Beispiele:

- Schritte
- Rennen
- Schüsse
- Schreie
- eingeschlagene Fenster
- Türen
- Fahrzeugmotoren
- Hupen
- Zombie-Geräusche

Der NPC kennt durch ein Geräusch nicht automatisch die genaue Ursache. Er kennt zuerst nur die Richtung, ungefähre Entfernung und Lautstärke.

Umsetzung: `Events.OnWorldSound` → `Perception.hearSound`. Die Art wird grob aus dem Radius geschätzt (Zombie, Schritte, Lärm, Fenster, Schuss, Alarm). Gespeichert werden nur Richtung, auf 4 Tiles gerundete Entfernung, Lautstärke und vermutete Gefahr (0–10). Der NPC merkt sich höchstens 8 Geräusche für 120 s; relevant ist jeweils das gefährlichste.

### 2.3.8 Letzte bekannte Position

Wenn ein Ziel das Sichtfeld verlässt speichert der NPC die letzte bekannte Position.

Je mehr Zeit vergeht desto ungenauer wird die Position.

Der NPC kann:

- die Position untersuchen
- den Weg des Ziels abschätzen
- die Suche abbrechen
- zum ursprünglichen Task zurückkehren

Umsetzung: `Perception.estimate` liefert die geschätzte Position (bei bekannter Bewegungsrichtung bis zu 20 s fortgeschrieben) und einen Unsicherheitsradius von 1 + 0,12 Tiles pro Sekunde. Einträge verfallen nach 90 s.

## 2.4 State Machine

**Standard**: Idle State

| Current State | New State | Trigger |
| ------------- | --------- | ------- |
| Idle | Careful | Wenn Zombies in unmittelbarer Nähe sind (20m), es viele Zombies im Umfeld gibt oder ein angefeindeter Spieler / NPC in der Nähe ist. |
| Careful | Idle | Wenn weder Zombies noch feindliche Spieler / NPCs im Umfeld sind und für eine gewisse Zeit keine Gefahr wahrgenommen wurde. |
| ANY | Danger | Wenn der NPC, ein Verbündeter oder eine beschützte Person von einem Zombie oder feindlichen Spieler / NPC getargetet oder angegriffen wird und die Gefahr bekämpft werden kann. |
| ANY | Fleeing | Wenn der NPC verletzt ist und Gegner zu nahe sind, es zu viele Gegner gibt, keine passende Waffe vorhanden ist oder die berechnete Gefahr zu groß ist. |
| Danger | Fleeing | Wenn weitere Gegner erscheinen, Munition leer ist, die Ausdauer zu niedrig ist, der NPC stark verletzt wird oder Verbündete fliehen. |
| Danger | Careful | Wenn die Gefahr nicht mehr direkt angreift, aber noch in der Umgebung sein kann. |
| Danger | Idle | Wenn die Gefahr vollständig vorbei ist und keine weitere Gefahr wahrgenommen wurde. |
| Fleeing | Careful | Wenn keine Feinde mehr in der Nähe sind und der Sichtkontakt unterbrochen wurde. |
| Careful | Danger | Wenn eine Gefahr den NPC entdeckt oder ein sicherer Kampf notwendig wird. |
| Careful | Fleeing | Wenn die Gefahr zu groß ist oder der NPC entdeckt wurde und nicht kämpfen kann. |

### 2.4.1 State Priorität

Wenn mehrere State-Wechsel gleichzeitig möglich sind gilt folgende Priorität:

1. Fleeing
2. Danger
3. Careful
4. Idle

Fleeing hat die höchste Priorität weil das Überleben wichtiger als jeder Task ist.

### 2.4.2 Gefahr Berechnung

Für jede Gefahr wird ein Danger Score berechnet.

Der Score wird erhöht durch:

- viele Gegner
- Gegner in direkter Nähe
- bewaffnete Gegner
- Schusswaffen beim Gegner
- niedrige eigene Gesundheit
- niedrige Ausdauer
- starke Verletzungen
- wenig Munition
- keine Fluchtmöglichkeit
- hohe Angst

Der Score wird verringert durch:

- viele Verbündete
- gute Waffen
- viel Munition
- hohe Kampffähigkeiten
- Deckung
- sicheren Fluchtweg
- hohen Mut
- Aufgabe eine wichtige Person zu beschützen

Das Ergebnis entscheidet zwischen Idle, Careful, Danger und Fleeing.

## 2.5 Activity Machine

**Standard**: Wandering

| Current Activity | New Activity | Trigger |
| ---------------- | ------------ | ------- |
| Wandering | Thinking | Wenn der NPC länger idle/unsicher ist und kein Spieler-Auftrag aktiv ist (selten, budgetiert). |
| Thinking | ANY allowed | Wenn das LLM eine erlaubte Activity gewählt hat. |
| Wandering | Looting | Wenn ein geeignetes Gebäude gefunden wurde und Nahrung, Wasser, Medizin, Waffen oder andere benötigte Gegenstände fehlen. |
| Wandering | Traveling | Wenn ein bestimmtes Ziel-Tile oder eine bestimmte Position ausgewählt wurde. |
| Wandering | Conversation | Wenn der NPC eine bekannte oder interessante Person ansprechen will. |
| ANY | Fighting | Wenn der State auf Danger wechselt und der NPC kämpfen soll. |
| ANY | Hiding | Wenn der NPC stark verletzt ist oder große Angst hat, mehrere Gegner da sind und kein Fluchtweg existiert (§2.2.7). |
| ANY | Resting | Wenn die Ausdauer niedrig ist und keine direkte Gefahr besteht. |
| ANY | Eating / Drinking | Wenn Hunger oder Durst kritisch ist und keine direkte Gefahr besteht. |
| ANY | Healing | Wenn eine wichtige Verletzung versorgt werden muss und die Umgebung sicher genug ist. |
| ANY | Sleeping | Wenn der NPC stark müde ist und einen sicheren Schlafplatz findet. |
| ANY | Following | Wenn ein angenommener Follow-Task aktiv wird. |
| ANY | Waiting | Wenn ein angenommener Wait-Task aktiv wird. |
| ANY | Guarding | Wenn ein angenommener Guard-Task aktiv wird. |
| ANY | Trading | Wenn ein Handel begonnen wird. |
| ANY | Investigating | Wenn ein relevantes unbekanntes Geräusch oder Ereignis untersucht werden soll. |
| ANY | Patrolling | Wenn der NPC einen Patrouillen-Task besitzt. |
| Fighting | Memory-Task | Wenn die Gefahr vorbei ist und die alte Task noch gültig ist. |
| Hiding | Memory-Task | Wenn das Gebiet wieder sicher ist und die alte Task noch gültig ist. |
| Resting | Memory-Task | Wenn genug Ausdauer vorhanden ist. |
| Eating / Drinking | Memory-Task | Wenn das Bedürfnis erfüllt wurde. |
| Healing | Memory-Task | Wenn die Behandlung abgeschlossen wurde. |
| ANY | Wandering | Wenn keine Haupt-Task, Neben-Task oder gültige Memory-Task vorhanden ist. |

## 2.6 Tasks

Jede Task speichert:

- Task-ID
- Task-Typ
- Haupt-Task oder Neben-Task
- Auftraggeber
- Zielperson
- Zielposition
- Ziel-Tile
- Priorität
- Status
- Fortschritt
- Startzeit
- Timeout
- Abbruchgrund

Mögliche Status:

- Queued
- Active
- Paused
- Completed
- Failed
- Rejected
- Cancelled

### 2.6.1 Haupt-Task

Die Haupt-Task ist das wichtigste momentane Ziel des NPCs.

Sie wird nur durch Überlebensverhalten, direkte Gefahr oder eine Task mit höherer Priorität pausiert.

### 2.6.2 Neben-Task

Eine Neben-Task darf nur ausgeführt werden wenn sie die Haupt-Task nicht stark verzögert.

Beispiele:

- auf dem Weg eine Wasserflasche aufnehmen
- eine bekannte Person kurz ansprechen
- eine Tür schließen
- einen kleinen Umweg zu einem Container machen

### 2.6.3 Memory-Task

Die Memory-Task enthält die letzte pausierte Haupt-Task.

Wenn der NPC wieder sicher ist prüft er:

- existiert das Ziel noch
- ist das Ziel erreichbar
- wurde die Task bereits durch jemand anderen abgeschlossen
- ist der Auftraggeber noch gültig
- ist die Task noch wichtig
- hat der NPC genug Ressourcen

Danach wird die Task fortgesetzt, abgelehnt oder als fehlgeschlagen beendet.

Umsetzung (`Tasks.validateMemory`, Callbacks aus `H.taskMemoryContext` in `Runtime.lua`):

- Timeout überschritten → Failed; selbst gewählte Tasks (self / hint / thinking) älter als 2 h → Cancelled.
- Zugehörige Legacy-Queue-Task nicht mehr vorhanden → Completed.
- Ziel-Item existiert nicht mehr → Failed. Auftraggeber (Spieler) weg oder Ignore Mode aktiv → Cancelled.
- Benötigte Gegenstände fehlen → Rejected.
- Verworfene Memory-Tasks landen in `behavior.lastDroppedMemory`.

## 2.7 Kampfverhalten

### 2.7.1 Einzelner Zombie

Wenn der Zombie den NPC nicht bemerkt hat kann der NPC:

- ausweichen
- vorbeischleichen
- den Zombie beobachten
- ihn leise von hinten angreifen

Wenn der Zombie den NPC bemerkt hat kann der NPC:

- Abstand herstellen
- eine Nahkampfwaffe benutzen
- den Zombie wegstoßen
- fliehen
- bei großer Gefahr eine Schusswaffe benutzen

### 2.7.2 Zombie-Gruppe

Bei einer kleinen Gruppe kann der NPC versuchen einzelne Zombies anzulocken.

Bei einer mittleren Gruppe versucht er:

- Abstand zu halten
- nicht umzingelt zu werden
- Engstellen zu benutzen
- einen Fluchtweg offen zu halten

Bei einer großen Gruppe wechselt er normalerweise in Fleeing.

### 2.7.3 Spieler / NPC

Vor einem Kampf versucht der NPC abhängig von Persönlichkeit und Beziehung:

- zu warnen
- Abstand zu fordern
- zu drohen
- zu verhandeln
- zu fliehen

Ein Angriff passiert wenn:

- die andere Person zuerst angreift
- eine bekannte feindliche Person erkannt wird
- eine beschützte Person angegriffen wird
- ein feindliches Gebiet verteidigt wird
- Raub oder ein geplanter Hinterhalt ausgeführt wird

### 2.7.4 Nahkampf

Der NPC:

- hält einen passenden Abstand
- greift nicht dauerhaft ohne Ausdauer an
- stößt Gegner bei zu kleiner Entfernung weg
- wechselt Ziele wenn ein anderer Gegner gefährlicher wird
- versucht nicht zwischen mehreren Gegnern stehen zu bleiben

### 2.7.5 Fernkampf

Der NPC benutzt eine Fernkampfwaffe nur im Worst-Case:

- passende Munition vorhanden ist
- die Waffe geladen ist oder geladen werden kann
- das Ziel in sinnvoller Entfernung ist
- die Gefahr durch den Lärm akzeptiert wird
- keine Verbündeten direkt in der Schusslinie stehen
- und zusätzlich mindestens eines gilt: sehr niedrige Gesundheit, große Zombie-Gruppe, kein Fluchtweg bei mehreren Gegnern, oder bewaffneter feindlicher Spieler

Kämpfe werden so weit wie möglich vermieden. Unbemerkte Zombies werden beobachtet oder umgangen. Mehrere Zombies führen eher zu Abstandhalten (Kite) oder Flucht als zu einem frontal Angriff.

Der NPC sucht wenn möglich Deckung und lädt nicht mitten in direkter Nahkampf-Reichweite nach.

## 2.8 Gruppenverhalten

NPCs in einer Gruppe teilen wichtige Wahrnehmungen miteinander.

Beispiele:

- Zombie-Gruppe entdeckt
- feindlicher Spieler gesehen
- sicheres Gebäude gefunden
- Nahrung gefunden
- Gruppenmitglied verletzt
- Fluchtweg gefunden

Die Gruppe kann einfache Rollen vergeben:

- Leader
- Guard
- Looter
- Medic
- Scout

Der Leader bestimmt das gemeinsame Ziel. Einzelne NPCs können Befehle trotzdem ablehnen wenn ihre Beziehung, Angst, Moral oder Gesundheit dagegen spricht.

Bei einer Flucht versucht die Gruppe zusammen zu bleiben. Stark panische NPCs können sich trotzdem von der Gruppe trennen.

Umsetzung (`HN/Behavior/Group`):

- Real-Sim: Gruppenmitglieder innerhalb von 25 Tiles erhalten Alarme für mittlere/große Zombie-Gruppen, feindliche Personen und eigene schwere Verletzung (Gesundheit < 40 %). Alarme verfallen nach 90 s. Ein Bedrohungs-Alarm hält den Empfänger in Careful.
- Rollen: Leader nach Führung, Kampf, Sozialem, Mut und Erfahrung (Angst senkt). Danach Medic (Medizin), Guard (Kampf), Scout (Scouting), Looter (Rest).

Noch offen: gemeinsames Gruppenziel durch den Leader, Befehle ablehnen, gemeinsame Flucht in der Real-Sim.

## 2.9 Bedürfnisse

Bedürfnisse können eine Activity auslösen oder eine Task pausieren.

Priorität:

1. starke Blutung
2. direkte Gefahr
3. kritischer Durst
4. kritische Gesundheit
5. kritische Müdigkeit
6. kritischer Hunger
7. niedrige Ausdauer
8. normale Bedürfnisse

Der NPC ignoriert leichte Bedürfnisse während einer wichtigen Task. Kritische Bedürfnisse können jede normale Task unterbrechen.

Umsetzung (`Needs.urgent`): Blutung ≥ 70 → Healing, Durst ≥ 85 → Drinking, Schmerz/Verletzung ≥ 80 → Healing, Müdigkeit ≥ 92 → Sleeping, Hunger ≥ 90 → Eating, Erschöpfung ≥ 80 → Resting. Ohne passenden Vorrat wird daraus Looting (bzw. Resting bei Verletzung). Kritische Bedürfnisse unterbrechen selbst gewählte Tasks; Spieler-Aufträge behalten Vorrang. Die Legacy-Werte (`food`, `hydration`, `energy`, `endurance`) werden mitgelesen.

Umsetzung (Rework): Das Gehirn (§2.10) gewichtet dieselben Bedürfnisse fortlaufend. Seine Absichten werden von `Needs.urgent` nicht überschrieben; `Needs.urgent` bleibt für Spieler-Aufträge und Thinking zuständig.

## 2.10 Gehirn: Gewichtete Bedürfnisse, Tagesform und Tagesplan

Ohne Spieler-Auftrag und ohne Gefahr entscheidet der NPC selbst, was er als Nächstes tut. Er wägt seine Bedürfnisse gegeneinander ab, statt einer festen Reihenfolge zu folgen.

### 2.10.1 Absichten

| Absicht | Activity | Typischer Auslöser |
|---|---|---|
| Nahrung beschaffen | Looting (Fokus Nahrung) | Hunger, kleiner Vorrat |
| Wasser beschaffen | Looting (Fokus Wasser) | Durst, kleiner Vorrat |
| Verbände beschaffen | Looting (Fokus Medizin) | Verletzung, keine Verbände |
| Waffe beschaffen | Looting (Fokus Waffe) | unbewaffnet |
| Ausruhen | Resting | Schmerz, Erschöpfung, schlechte Tagesform |
| Schlafen | Sleeping | Nacht und Müdigkeit |
| Erkunden | Wandering | nichts Dringendes |
| Gesellschaft | Socializing | Einsamkeit, vertraute Person in der Nähe |
| Durchatmen | Relaxing | Stress, Trauer |

Jede Absicht bekommt einen Nutzen von 0 bis 1, die Absicht mit dem höchsten Nutzen gewinnt. Dringende Absichten (verhungern, verdursten, starke Blutung, starke Schmerzen, Einschlafen im Stehen) bekommen +1 und schlagen jede optionale Absicht.

### 2.10.2 Tagesform

Die Tagesform (0..1) fasst zusammen, wie es dem NPC geht. Verletzung, Schmerz, Müdigkeit, Erschöpfung, Trauer, Angst und Stress senken sie, Freude hebt sie leicht.

- gut ≥ 0.75, okay ≥ 0.55, schlecht ≥ 0.35, sehr schlecht darunter
- Optionale Absichten (Vorräte aufstocken, Erkunden, Gesellschaft) werden mit der Tagesform gewichtet: An einem schlechten Tag macht der NPC weniger.
- Dringende Bedürfnisse ignorieren die Tagesform: „Mir geht's nicht gut, aber ich habe übelst Hunger, also gehe ich trotzdem los.“

Beispiele:

- Hunger und kein Essen → Nahrung beschaffen ist dringend und gewinnt.
- Satt, aber Essen nur für einen halben Tag → Vorrat aufstocken, nicht dringend.
- Schmerzen und traurig, aber genug Vorräte → heute ausruhen, wenig vornehmen.
- Nacht und müde → schlafen.

### 2.10.3 Tagesplan

Jeden Morgen (ab 5 Uhr) nimmt sich der NPC Ziele für den Tag vor: Nahrung, Wasser, Verbände, Waffe, Ausruhen, Erkunden, Gesellschaft.

- Die Tagesform bestimmt das Budget (gut 6, okay 4, schlecht 2, sehr schlecht 1 Punkt). Jedes Ziel kostet Punkte.
- Überlebensziele (fast kein Essen oder Wasser, Verletzung ohne Verband) sind Pflicht und gelten trotz Budget.
- Das erste offene Ziel ist der aktuelle Fokus und bekommt einen Bonus.
- Ziele sind erledigt, wenn der Vorrat wieder reicht oder der NPC genug ausgeruht, erkundet oder geredet hat. Supply-Ziele scheitern nach drei Stunden erfolgloser Suche.
- Verschlechtert sich die Tagesform stark oder kommt ein Pflichtziel dazu, plant der NPC neu (höchstens zweimal am Tag).
- Ein Rat des Spielers im Gespräch rückt das Ziel direkt hinter die Pflichtziele, wenn der NPC dem Spieler genug vertraut.

### 2.10.4 Stabilität

- Die laufende Absicht bekommt zwei Stunden lang einen kleinen Bonus, damit der NPC nicht ständig wechselt.
- Nach einer gescheiterten Suche sucht er eine Weile nicht weiter, außer bei dringendem Bedarf.
- Bei kleinem Vorrat isst und trinkt er später (Rationieren), bei vollem Vorrat zu Essenszeiten.
- Disziplinierte oder gierige NPCs wollen einen größeren Vorrat (2 bis 4 Tage).

Umsetzung: `HN/Behavior/Brain.lua` (`condition`, `score`, `decide`, `eatThreshold`, `drinkThreshold`) und `HN/Behavior/DayPlan.lua` (Kandidaten, Budget, Fortschritt, LLM-Reihenfolge, Rat). `Real.decide` setzt die gewählte Absicht als selbst gewählte Main-Task (`issuer='self'`, `task.intention`). Spieler-Aufträge haben Vorrang, ein beendeter Auftrag gibt den Main-Slot frei. Eine dringende Absicht beim Folgen lässt den NPC nebenbei plündern (wie `side_activity="loot"`). Wichtige Gedanken spricht der NPC aus, wenn der Spieler in der Nähe ist. Das Debug-Panel zeigt Tagesform, Absicht und Tagesplan.

## 2.11 Ortsgedächtnis und Wegfindung

Der NPC merkt sich Orte, die er gesehen hat:

- Vorräte, die er gerade nicht mitnehmen konnte (Nahrung, Wasser, Medizin, Waffe), 72 Stunden
- Wasserquellen und Schlafplätze (Bett in einem geschlossenen Raum wird sein Zuhause), 240 Stunden
- Gefahrenzonen (mittlere und große Zombie-Gruppen), 2 Stunden

Findet er in der Nähe nichts, geht er zuerst zu einem passenden gemerkten Ort, bevor er planlos sucht. Ist dort nichts mehr, vergisst er den Ort. Zum Schlafen kehrt er nach Hause zurück.

Wegfindung:

- Nahe Ziele: Kostenflutung im Umkreis von 12 Feldern (wie bisher).
- Weite Ziele (bis 48 Felder, über Etagen): A*-Suche.
- Gefahrenzonen kosten extra. Routen und Erkunden machen einen Bogen darum.
- Ist das Ziel nicht erreichbar, läuft der NPC bis zum nächsten erreichbaren Punkt (Teilroute), wenn ihn das mindestens 3 Felder näher bringt.
- Lange Wege laufen in Etappen (höchstens 6). Bringt eine Etappe keinen Fortschritt, gibt er das Ziel für einige Minuten auf.

Umsetzung: `HN/Behavior/Places.lua`, `Nav.route` und `Nav.travel` in `HN/Navigation.lua`. Orte kommen aus der Beutesuche, der Wassersuche, dem Rasten und aus den Gruppen-Beobachtungen der Runtime.

# 3. Tile Simulation

Wenn sich der NPC außerhalb des Tiles und der benachbarten Tiles aller Spieler befindet wird er nicht mehr real simuliert.

Der NPC existiert dann nur noch als Datensatz in seinem aktuellen Tile.

Er besitzt weiterhin:

- Name und UUID
- Stats
- Gefühle
- Persönlichkeit
- Beziehungen
- Gesundheit
- Inventar
- Gruppe
- Haupt-Task
- Neben-Task
- Memory-Task
- aktuelles Tile
- Ziel-Tile
- letzte Activity
- Zeitpunkt der letzten Berechnung

## 3.1 Erstellung der NPCs

Wenn eine Welt zum ersten mal mit der Mod gestartet wird, wird für jedes geeignete Tile berechnet ob dort NPCs starten.

Die Chance ist abhängig vom Tile Typ.

| Tile Typ | Chance | NPC Anzahl |
| -------- | ------ | ---------- |
| Innenstadt | Hoch | 1 - 5 |
| Wohngebiet | Mittel / Hoch | 1 - 4 |
| Industriegebiet | Mittel | 1 - 3 |
| Gewerbegebiet | Mittel | 1 - 3 |
| Farm | Niedrig | 1 - 2 |
| Landgebiet | Niedrig | 1 - 2 |
| Wald | Sehr Niedrig | 1 |
| Landstraße | Sehr Niedrig | 1 |
| Unzugängliches Tile | Keine | 0 |

Die NPCs werden nur einmal erzeugt. Bei einem Serverneustart werden die gespeicherten NPCs geladen und nicht neu ausgewürfelt.

## 3.2 Zeiteinheit

Die Tile Simulation wird einmal pro festgelegter Zeiteinheit berechnet.

Zum Beispiel:

- jede echte Minute
- alle 5 Ingame Minuten
- einmal pro Ingame Stunde

Die Zeit soll in der Server Config eingestellt werden können.

Es werden nur Tiles berechnet in denen sich NPCs oder Gruppen befinden.

## 3.3 Tile Activity

Bei jeder Zeiteinheit führt ein NPC oder eine Gruppe eine abstrakte Activity aus.

Mögliche Activities:

- Wandering
- Traveling
- Looting
- Resting
- Sleeping
- Eating / Drinking
- Healing
- Guarding
- Patrolling
- Hiding
- Conversation
- Trading
- Grouping
- Fighting
- Fleeing

Die Activity wird aus Tasks, Bedürfnissen, Gefahr, Persönlichkeit und dem aktuellen Tile ausgewählt.

## 3.4 Wandering / Traveling

Der NPC kann in ein direkt benachbartes Tile wandern.

Er bevorzugt:

- Städte
- bekannte sichere Orte
- Tiles mit vermuteten Ressourcen
- eigene Fraktionsgebiete
- Tiles in denen Freunde oder Gruppenmitglieder sind
- Ziel-Tiles seiner Tasks

Er vermeidet:

- sehr hohe Zombie-Dichte
- bekannte feindliche Fraktionen
- bereits vollständig geplünderte Tiles
- unpassierbare Gebiete

Ein Tile-Wechsel braucht Zeit. Der NPC teleportiert nicht bei jeder Berechnung sofort in ein weit entferntes Tile.

Lange Reisen werden als Route aus mehreren benachbarten Tiles gespeichert.

## 3.5 Looting

Beim Tile-Looting werden keine einzelnen Gebäude und Container simuliert.

Jedes Tile besitzt ungefähre Ressourcen:

- Wasser
- Nahrung
- Medizin
- Nahkampfwaffen
- Schusswaffen
- Munition
- Kleidung
- Werkzeuge
- Fahrzeugteile
- Sonstiges

Wie viel gefunden wird hängt ab von:

- Tile Typ
- vorhandenen Ressourcen
- Looting Fähigkeit
- Beruf
- Gruppengröße
- Zeit
- Gefahr
- gesuchten Gegenständen

Gefundene Gegenstände werden dem abstrakten Inventar hinzugefügt.

Die Ressourcen des Tiles werden danach reduziert.

Wenn der NPC wieder real simuliert wird, werden die abstrakten Gegenstände als echte Gegenstände in sein Inventar geladen.

## 3.6 Begegnungen

Wenn mehrere NPCs oder Gruppen im selben Tile sind können sie sich begegnen.

Ob sie sich wirklich begegnen hängt ab von:

- Tile Typ
- Gruppengröße
- momentaner Activity
- Geräuschen
- Geselligkeit
- ob eine Gruppe Kontakt sucht
- ob sich eine Gruppe versteckt

Mögliche Ergebnisse:

- ignorieren
- beobachten
- Gespräch
- Informationen austauschen
- handeln
- Vorräte teilen
- gemeinsam reisen
- Gruppe bilden
- einer Gruppe beitreten
- Gruppe verlassen
- bestehendes Bündnis
- Diebstahl
- Raub
- Drohung
- Flucht
- Kampf

Für normale NPC zu NPC Begegnungen wird kein LLM verwendet.

## 3.7 Gruppenbildung

NPCs können eine Gruppe bilden wenn:

- sie sich nicht feindlich sind
- sie sich gegenseitig vertrauen
- sie ähnliche Ziele haben
- beide alleine sind
- eine größere Gefahr im Gebiet ist
- einer der NPCs aktiv andere Überlebende sucht

Bei der Gruppenbildung wird ein Leader gewählt.

Die Auswahl hängt ab von:

- Führung Fähigkeit
- Respekt
- Mut
- Erfahrung
- Gruppengröße
- bisheriger Beziehung

Die Gruppe reist und handelt in der Tile Simulation normalerweise als eine Einheit.

Umsetzung (`World.formGroup`): Bei einer friedlichen Begegnung bilden zwei NPCs ohne Gruppe eine Gruppe, wenn sie sich mindestens dreimal getroffen haben und beide positive Affinität haben. Leader und Rollen vergibt `Group`. Gemeinsames Reisen als Einheit ist noch offen.

## 3.8 Tile Kampf

Ein Kampf außerhalb der Spieler-Tiles wird nicht genau animiert.

Er wird anhand folgender Werte berechnet:

- Anzahl der Gegner
- Waffen
- Munition
- Kampffähigkeiten
- Gesundheit
- Verletzungen
- Ausdauer
- Schutzkleidung
- Mut
- Angst
- Aggressivität
- Überraschung
- Tile Typ
- Fluchtwege

Der Kampf kann folgende Ergebnisse haben:

- Gegner besiegt
- NPC verletzt
- Munition verbraucht
- Waffe beschädigt
- Gegenstände verloren
- NPC flieht in ein benachbartes Tile
- NPC versteckt sich im selben Tile
- NPC wird gefangen genommen
- NPC stirbt
- Gruppe wird getrennt

Das Ergebnis wird in Erinnerungen und Beziehungen gespeichert.

Umsetzung (`TileSim.resolveFight`): Stärke = Kampf-Skill, Gesundheit, Mut, Angst (senkt), Nahkampfwaffe, Schusswaffe mit Munition, Gruppe. Dagegen steht die Tile-Gefahr (Innenstadt +8), dazu Zufall ±20.

- Vorsprung ≥ 15 → gewonnen (Tile-Gefahr −8)
- ≥ 0 → gewonnen, aber verletzt
- ≥ −15 → Flucht in ein Nachbar-Tile
- ≥ −30 → versteckt sich 2 h im Tile
- darunter → überrannt (schwer verletzt, ggf. Tod)

Schüsse verbrauchen Munition und erhöhen die Tile-Gefahr, Nahkampfwaffen können brechen. Bei großem Rückstand wird der NPC eventuell von seiner Gruppe getrennt. Wichtige Ergebnisse werden als Erinnerung gespeichert.

## 3.9 Zombie Gefahr

Jedes Tile besitzt eine ungefähre Zombie-Anzahl und ein Gefahren-Level.

NPC Activities können die Zombie-Gefahr verändern.

Beispiele:

- Schüsse erhöhen die Aufmerksamkeit
- Kampf kann Zombies töten
- laute Fahrzeuge können Zombies anziehen
- lange Ruhe kann die Gefahr wieder senken
- wandernde Zombie-Gruppen können das Tile wechseln

Die Zahl muss nicht jedem echten Zombie entsprechen. Sie stellt nur die Gefahr während der Tile Simulation da.

## 3.10 Bedürfnisse

Auch abstrakte NPCs verbrauchen Nahrung und Wasser.

Bei jeder Zeiteinheit werden Bedürfnisse weiter berechnet.

Wenn Nahrung oder Wasser im Inventar vorhanden ist kann der NPC diese verbrauchen.

Wenn nichts vorhanden ist wird Looting oder Traveling zu einem geeigneten Tile wahrscheinlicher.

Verletzungen können sich verbessern oder verschlechtern. Starke Blutungen und schwere Verletzungen können auch außerhalb der realen Simulation zum Tod führen.

## 3.11 Tasks

Tasks werden auch in der Tile Simulation weiter verfolgt.

Beispiele:

- bei Follow reist der NPC in Richtung des Spieler-Tiles
- bei Guarding bleibt der NPC im Ziel-Tile
- bei Fetch Item lootet der NPC passende Tiles
- bei Move To reist der NPC über benachbarte Tiles zum Ziel
- bei Wait bleibt der NPC im aktuellen Tile

Wenn für eine Task genaue Bewegung innerhalb eines Gebäudes benötigt wird, wird nur der grobe Fortschritt berechnet.

## 3.12 Erinnerungen

Wichtige Tile Ereignisse erzeugen Erinnerungen.

Beispiele:

- NPC getroffen
- Gruppe gegründet
- Gruppe verlassen
- Kampf gewonnen
- Freund gestorben
- von einer Fraktion angegriffen
- wichtige Vorräte gefunden
- sich in einem Tile versteckt
- einen Auftrag abgeschlossen

## 3.13 Tod

Wenn ein NPC in der Tile Simulation stirbt wird er dauerhaft als tot gespeichert.

Dabei werden gespeichert:

- Todeszeitpunkt
- Todes-Tile
- Todesursache
- beteiligte NPCs oder Gruppen
- verlorene Gegenstände

Wenn das Tile später real simuliert wird kann an einer passenden Position eine Leiche und ein Teil des Inventars erzeugt werden.

Umsetzung: `n.death = {hour, tileID, cause, lost}`. Todesursachen: zombies, bleeding, starvation, injuries. Kommt das Todes-Tile in Spielernähe, legt `Runtime.placeRemains` einen Teil der verlorenen Vorräte an einer unsichtbaren freien Position ab (einmalig). Eine echte Leiche wird noch nicht erzeugt.

## 3.14 Zeit nachholen

Nicht jedes Tile muss dauerhaft berechnet werden.

Wenn ein Tile längere Zeit nicht berechnet wurde wird die vergangene Zeit beim nächsten relevanten Update nachgeholt.

Sehr lange Zeiträume werden zusammengefasst damit nicht tausende einzelne Berechnungen durchgeführt werden müssen.

Wichtige Ergebnisse wie Reisen, Loot, Verletzungen, Gruppenbildung und Tod bleiben trotzdem bestehen.

Umsetzung (`TileSim.stepNPC`): Vergangene Zeit wird in Blöcken von mindestens 6 h nachgeholt, höchstens 8 Blöcke pro Update (z.B. 100 h → 8 × 12,5 h). Die Uhr des NPCs läuft trotzdem exakt bis zur aktuellen Zeit.

Weitere Tile-Regeln:

- Ruhe (≥ 6 h ohne NPC-Kampf) senkt die Zombie-Gefahr langsam bis auf 60 % des Ausgangswerts.
- Following reist Richtung Spieler-Tile. Guarding, Waiting und Hiding bleiben im Tile.
- Geplünderte Tiles (< 3 Ressourcen) und feindliche Fraktionen werden gemieden. Verängstigte oder verletzte NPCs bevorzugen abgelegene Tiles.
- Blutung ≥ 50 verschlechtert die Gesundheit; Ruhe, Schlaf und Verstecken verbessern sie leicht.

# 4. Wechsel zwischen den Simulationen

## 4.1 Tile Simulation zu Realer Simulation

Wenn ein NPC in das Tile oder ein benachbartes Tile eines Spielers kommt wird er real gespawnt.

Seine Position hängt von seiner letzten Tile Activity ab.

| Tile Activity | Spawn Position |
| ------------- | -------------- |
| Traveling | Passende Straße oder Rand des Tiles |
| Looting | In oder nahe einem passenden Gebäude |
| Resting | In einem sicheren Raum |
| Sleeping | An einem Schlafplatz |
| Guarding | Im Guard-Bereich |
| Hiding | In einem geschlossenen Raum |
| Fighting | In einem passenden Gefahrenbereich |
| Wandering | An einer passenden freien Position |

Der NPC darf nicht:

- direkt neben dem Spieler spawnen
- direkt im Sichtfeld des Spielers spawnen
- in einer Wand spawnen
- in einem unerreichbaren Raum spawnen
- in einer gesicherten Spieler-Basis spawnen
- mitten in einer unpassenden Zombie-Gruppe spawnen

Sein Inventar, seine Verletzungen, Gefühle, Beziehungen, Tasks und Erinnerungen werden vollständig übernommen.

Umsetzung (`Runtime.spawnSquare`): Nach Looting, Resting, Sleeping oder Hiding bevorzugt der NPC Felder in Räumen, sonst Außenfelder. Immer gilt: 18–30 Tiles vom Spieler entfernt, frei, für den Spieler nicht sichtbar.

## 4.2 Reale Simulation zu Tile Simulation

Wenn der NPC nicht mehr im selben oder in einem benachbarten Tile irgendeines Spielers ist wird er für die Tile Simulation gespeichert.

Vorher werden gespeichert:

- genaue Position
- aktuelles Tile
- State
- Activity
- Haupt-Task
- Neben-Task
- Memory-Task
- Inventar
- Gesundheit
- Verletzungen
- Bedürfnisse
- Gefühle
- Beziehungen
- letzte Wahrnehmungen
- Gruppe

Der NPC wird nicht sofort entfernt wenn:

- ein Gespräch mit einem Spieler läuft
- ein Handel mit einem Spieler läuft
- er direkt mit einem Spieler kämpft
- eine Aktion mit einem Spieler noch abgeschlossen werden muss

Nach einer kurzen Übergangszeit wird die echte Figur entfernt und der NPC existiert als Tile-Datensatz weiter.

## 4.3 Mehrere Spieler

Ein NPC wird real simuliert sobald er im Bereich von mindestens einem Spieler ist.

Er wird erst wieder in die Tile Simulation übertragen wenn er außerhalb der Bereiche von allen Spielern ist.

Wenn zwei Spieler weit voneinander entfernt sind können dadurch mehrere verschiedene Bereiche der Welt gleichzeitig real simuliert werden.

# 5. Fehlerfälle

## 5.1 Ziel nicht erreichbar

Wenn ein Ziel nicht erreichbar ist versucht der NPC:

1. Weg neu berechnen
2. anderen Eingang suchen
3. Hindernis umgehen
4. kurze Zeit warten
5. Task pausieren
6. Task als fehlgeschlagen markieren

## 5.2 Ziel existiert nicht mehr

Wenn eine Zielperson tot, verschwunden oder nicht mehr gültig ist wird die Task beendet oder angepasst.

## 5.3 NPC steckt fest

Wenn sich der NPC trotz Bewegung für eine gewisse Zeit nicht von seiner Position entfernt:

1. Route löschen
2. neue Route berechnen
3. nahe freie Position suchen
4. Activity neu starten
5. Fehler loggen

Der NPC darf nicht sichtbar teleportiert werden.

Umsetzung (`HN/Navigation.lua`):

- Fortschritt = Annäherung an den aktuellen Wegpunkt um mindestens 0,25 Tiles. Hin- und Herlaufen zählt nicht; während Kletter-Animationen wird nicht gewertet.
- Nach 4 s ohne Fortschritt: die Kante vom aktuellen Tile zum nächsten Pfad-Tile wird 3 min gesperrt, die Route wird ohne diese Kante neu berechnet (max. 2×).
- Danach oder nach 8 s ohne Fortschritt bzw. 75 s Gesamtdauer: Ziel 60 s gesperrt, Ausweichschritt (Zaun klettern oder freies Tile in 2–3 Schritten ohne Tür/Zaun).
- Order-Tasks (Folgen, Warten, Holen) gelten als festgesteckt, wenn der NPC sich nicht mehr als 1,2 Tiles vom Anker entfernt und dem Ziel nicht näher kommt. Beim Folgen wird dann eine eigene Regroup-Route zum Spieler geplant.

## 5.4 Keine gültige Activity

Wenn keine Task und keine passende Activity gefunden wird, wird Wandering verwendet.

## 5.5 Fehler bei Tile Wechsel

Wenn kein gültiges Ziel-Tile gefunden wird bleibt der NPC im aktuellen Tile und versucht es bei der nächsten Zeiteinheit erneut.
