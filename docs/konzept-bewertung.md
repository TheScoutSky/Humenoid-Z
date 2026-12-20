# Singleplayer-NPCs: erweitertes Konzept und Bewertung

## Einheitliches Modell

Ein NPC besitzt eine unveränderliche UUID, ein dauerhaftes Profil und einen veränderlichen
Zustand. Das Profil enthält Vor- und Nachname, Alter, früheren Beruf, Familienhintergrund,
Persönlichkeit, Fähigkeiten und geplantes Aussehen. Der Zustand enthält Körperwerte,
Emotionen, Moral, Beziehungen, Wissen, Erinnerungen, Inventar, Gruppe und momentane Aufgabe.
Zufall wird bei der Erzeugung aus dem Welt-Seed und der NPC-ID abgeleitet; ein erneutes
Laden würfelt den Charakter nicht um. Alte Profile bleiben bei der Migration erhalten.

Die Altersgewichte sind 70/20/9/0,9/0,1 Prozent für 16–25/26–35/36–45/46–50/55–75.
Damit sind die Alter 51–54 nicht erreichbar; das folgt derzeit wörtlich der Vorgabe.
16–18-Jährige sind Schüler. Bei 19–24-Jährigen wählen 30 Prozent Studium,
50 Prozent Ausbildung und 20 Prozent einen anderen altersgerechten Beruf. Berufe beeinflussen
Fähigkeiten und Startausrüstung; Persönlichkeit bleibt der wichtigste Faktor für Moral.

Akute Gefühle liegen von −50 bis 50: Freude, Trauer, Einsamkeit, Wut, Angst und
Sicherheitsgefühl. Langfristiges Wohlbefinden und Trauer verschieben ihre Ruhewerte.
Moral bleibt bewusst eine eigene 0–100-Skala für die Bewertung beobachteter Taten.
Körperwerte liegen bei 0–100. Im bestehenden Code bedeutet **Hunger 0 = satt, 100 =
ausgehungert**; Hydrierung/Energie 100 bedeutet dagegen gut versorgt. Die Oberfläche muss
die Richtung anzeigen, damit Regeln wie „Hunger ≤ 60“ nicht das Gegenteil bewirken.
Fähigkeiten liegen bei 0–10. Bandits verwaltet die sichtbare Gesundheit; die Mod ergänzt
Bedürfnisse und einfache Versorgung.

Jede direkt getroffene Person bekommt einen eigenen Datensatz mit Vertrauen, Sympathie,
Respekt, Angst, Schuld und Vertrautheit sowie Zeitpunkt der Begegnung. Für andere NPCs
existiert zusätzlich ein beobachteter Personen-Fakt. Gespräche und Treffen ändern diese
Werte nur aufgrund realer Interaktion. Erinnerungen tragen Quelle, Zuverlässigkeit und
Wichtigkeit. Die Spielergruppe und lokale NPC-Gruppen werden separat gespeichert; eine
Gruppenzugehörigkeit ist kein Ersatz für persönliche Beziehungen.

## Entscheidungslogik

Die sinnvolle Reihenfolge ist: unmittelbare Gefahr und Verletzung, Wasser/Nahrung/Schlaf,
laufende konkrete Aufgabe, soziale Gelegenheit, Erkundung. Der Code nutzt diese Priorität
bereits teilweise: Gefahr unterbricht Aufgaben, sichere Selbstversorgung nutzt echte Items,
und definierte Aufgaben werden gegen vorhandene Ziele geprüft. Abstrakte NPCs verbrauchen
endliche Tile-Vorräte, treffen einander und reisen vereinfacht. Die LLM-Bridge formuliert
Dialog und schlägt nur bekannte Aufgaben und belegte soziale Ereignisse vor. Sie entscheidet
weder über reale Treffer noch erzeugt sie Gegenstände oder unsichtbare Ereignisse.

Für die nächste Ausbaustufe sollten Zustände explizit und exklusiv sein: Bewachen,
Gefahr beobachten, Fliehen, Kampf, Plündern, Verstecken, Ausruhen, Selbstversorgung,
Wandern und Gespräch. Jeder Zustand braucht Eintrittsbedingung, Abbruchbedingung,
Zeitlimit und sichere Rückkehr zur vorherigen Aufgabe. Die gewünschten 500 Meter eignen
sich als **abstrakter** Simulationsradius; sichtbare Actors über diese Entfernung dauerhaft
aktiv zu halten wäre teuer. Kampftaktiken wie Schleichen, Kiting oder Entwaffnen dürfen erst
als umgesetzt gelten, wenn Bandits dafür verlässliche Steuerpunkte bietet.

## Bewertung und nächste Prioritäten

**Stark am Konzept:** Beruf und Alter geben verständliche Startbedingungen; langfristige
Trauer verhindert sprunghafte Stimmungswechsel; Beziehungen pro Person ermöglichen
nachvollziehbare Reaktionen. Die Kombination aus festen Regeln und LLM hält Gespräche
flexibel, ohne dem Modell Spielzustand zu überlassen.

**Größte Lücken:** Körper, Frisur und berufliche Kleidung werden bei Actor-Entdeckung
über Bandits gesetzt, aber noch nicht im laufenden Spiel geprüft. Die bisherige Gesundheit
ist nicht gleichwertig zur Spieler-Gesundheit mit verifizierten Bissen, Infektion und
Körperteilen. Volles Haus-zu-Haus-Looting, Wasserauffüllen, Herstellung von Bandagen,
geladene Waffen im tatsächlichen Kampf, Fraktionsdiplomatie und die detaillierten
Neutralize-/Hide-Taktiken fehlen. Ein sichtbarer NPC wird noch nicht verlustfrei in den
abstrakten Zustand zurückgeführt. Diese Punkte sind konkrete Entwicklungsaufgaben und
keine stillschweigend zugesagten Funktionen.

1. Zuerst Actor-Persistenz und Inventar-Abbild prüfen; ohne sie können lange Reisen
   Gegenstände verlieren oder duplizieren.
2. Danach Aussehen, Ausrüstung und Verletzung im laufenden Spiel gegen Bandits testen.
3. Anschließend den Zustandsautomaten mit ungefährlichen Einzelzuständen (Beobachten,
   Verstecken, Ausruhen) und erst dann Looting und Kampftaktik erweitern.
4. Gruppen um Rollen, gemeinsame Vorräte, Entscheidungen und Diplomatie ergänzen.

Der aktuelle Stand ist ein installierbarer Singleplayer-Prototyp. Die vollständige Liste
der Abnahmelücken steht in [Version 1: technischer Stand](version1-status.md).
