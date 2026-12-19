# Review: Power Grid Incremental

Stand: 15.12.2026, `main` bei `8c65045` (Version 0.22). Geprüft ohne Roblox Studio und ohne Studio-MCP. Nachtrag vom 19.12.2026: Studio-Lauf auf `main` bei `91488a2` (Version 0.23), siehe „Studio-Lauf vom 19.12.2026“.

## Gesamturteil

1. Das Fundament ist solide: Die Spiellogik liegt in einem reinen Kern, der Server rechnet jede Aktion selbst nach, und ich habe keinen Weg gefunden, wie ein Client sich Geld, Upgrades oder Käufe erschleichen kann.
2. Ein kritischer Fehler: Gekaufte Sonnenstunden und Turbo-Einspeisungen wurden bezahlt und gespeichert, aber nie gestartet. Behoben in PR #479.
3. Drei wichtige Fehler sind ebenfalls behoben (PRs #475, #476, #482): wirkungslose Funken-Knoten P3/P8, eine ungeschützte Server-Schleife und fehlende Reaktion, wenn ein anderer Server den Spielstand übernimmt.
4. Die Balance trifft den ersten Netz-Ausbau für gemächliche Spieler (34 Minuten), danach stockt es für alle außer dem Optimal-Spieler: 36 bis 72 Minuten pro Stufe statt 12 bis 25. Booster lassen sich ohne Premium auf ×3 kombinieren, der Bauplan erlaubt ×2. Nachtrag 19.12.2026: Beides ist geändert, zusammen mit schwächeren Dauer-Kraftwerken (Entscheidungen 1 bis 3).
5. Der Studio-Lauf vom 19.12.2026 bestätigt die Booster-Korrektur (Start, Neustart, Wiederbeitritt) und den Fehlerschutz. Vor einer Veröffentlichung fehlen noch der Zwei-Spieler-Test, die Spielstand-Übernahme und die Leistungsmessung.

## Was geprüft wurde und womit

| Prüfung | Ergebnis |
|---|---|
| `stylua --check src tests scripts sim` | sauber |
| `selene` | 0 Fehler, 0 Warnungen, aber nur mit einer Ersatz-Bibliothek für die Roblox-Typen: Selene konnte die echte Roblox-Liste hier nicht herunterladen. Mit der echten Liste läuft Selene in der CI (`check-repo`); dort ist es für alle vier Korrektur-PRs grün. |
| `lune run scripts/run-tests` | 43 bestanden, 0 fehlgeschlagen |
| `rojo build` für `default.project.json` und `test.project.json` | beide gebaut |
| `lune run scripts/balance` (ganze Kampagne, gut 4 Minuten) | läuft durch, `docs/balance` bleibt unverändert |
| `luau-lsp analyze` über ganz `src` (ohne `Vendor`) | 192 Typ-Meldungen, fast alle Rauschen des nicht-strikten Modus (optionale Werte, Testdateien, dynamischer Zugriff auf `Enum.Material`). Die CI prüft nur `src/client` auf unbekannte Eigenschaften, das ist grün. Kein Laufzeitfehler darunter gefunden. |
| `lune run scripts/economy` (neu, siehe unten) | läuft, etwa 1 Minute |
| Studio-Tests (`src/server/**/*.test.luau`, TestRunner) | beim Review nicht gelaufen. Nachtrag 19.12.2026: 45 bestanden, 1 fehlgeschlagen (`Session`, ein Fehler im Test selbst, PR #491) |

Nicht prüfbar ohne Studio: alles, was Roblox-Dienste braucht (DataStore, MarketplaceService, Replikation, Leistung, Darstellung). Diese Teile habe ich nur gelesen.

## Stand gegen Bauplan.md

**Fertig:** reiner Kern mit Lune-Tests; Kraftwerke, Tagesphasen, Wetter, Speicher und Regeln; Netz-Ausbau mit Funken und Dauer-Knoten; Offline-Einnahmen; Speichern mit Sitzungssperre und Migrationen (Datenversion 11); Käufe über einen einzigen `ProcessReceipt`; Pässe; Bestenliste; Texte in Englisch und Deutsch; Bot-Simulation mit Balance-Bericht; Abfrage der Roblox-Richtlinie für bezahlte Inhalte.

**Halb:**
- Booster: Kauf ohne Wirkung, Restzeit beim nächsten Besuch fehlte (PR #479).
- Funken-Knoten P3 und P8 ohne Wirkung (PR #475).
- Sprachumschalter: wirkt nur im Client und wird nicht gespeichert (siehe W8).
- Netzwerk: Der Bauplan sieht ein schlankes Delta vor (Münzen, Raten, Speicher); gesendet wird jede Sekunde die ganze Ansicht (siehe W10).
- Bestenliste: Welt-Liste wird alle 60 Sekunden statt alle 5 Minuten geholt, ohne Wiederholung nach Fehlern.

**Fehlt:** Messpunkte für Analytics; `MaxPlayers = 8` steht nicht im Repo (Studio-Einstellung); `tests/fixtures`; `HANDOVER.md` (AGENTS.md verweist darauf, PR #455 ist dazu offen).

**Weicht ab:**
- Shop: 22 Angebote (bis PR #507 waren es 28) statt der im Bauplan beschriebenen, darunter Funken-Pakete und Dauer-Kraftwerke gegen Robux (Entscheidung 2).
- Zeitsprung: 20 Minuten (`Config/Shop.luau`, 1200 s) statt 1 Stunde.
- Booster addierten sich in der Stärke (Entscheidung 1, behoben: PR #506).
- Zielwerte: Die Toleranzen in `docs/balance/tolerances.md` wurden gegenüber dem Bauplan geweitet (Issue #35); Z2 liegt bei 46 Minuten statt 26 bis 32.
- Zusätzlich gebaut, nicht im Bauplan: Land und Werkzeuge, Themen, Tutorial, Fluss, Prognose-Regel.
- Struktur: eine einzige Locale-Datei, kein `Types`/`Format`-Modul. Unkritisch.
- Bauplan in sich: U17 bis U20 stehen einmal mit 30/60/100/150 und einmal mit 45/90/150/225.

## Befunde

### Kritisch

**K1 – Gekaufte Booster starten nie** (behoben: PR #479)
- Wo: `src/server/Services/PurchaseService.luau:126-192` (`credit`), `src/server/Services/BoostService.luau:20-31`, `src/shared/Core/Shop.luau:291` (`Shop.advance`, wird vom Server nie aufgerufen).
- Was passiert: Eine Sonnenstunde (99 Robux) oder Turbo-Einspeisung (39 Robux) wird in `profile.boosters` geschrieben und der Kauf bestätigt. Die Einnahmen liest der Server aber nur aus den Zeitgebern in `BoostService`, und die startet kein Kauf. Der Käufer zahlt und bekommt nichts. Weil der Vorrat im Profil nie abläuft, werden nach 60 Minuten gekauftem Vorrat alle weiteren Booster-Käufe für immer abgelehnt. Die im Bauplan zugesagte Restzeit beim nächsten Besuch gab es nicht.
- Behebung: Der Kauf startet den Zeitgeber direkt nach dem bestätigten Speichern. Das Profil führt mit, wie viele Sekunden dem Käufer noch gehören, und beim Beitritt laufen gespeicherte Reste wieder an. Grenzen der Korrektur stehen unter „Annahmen“.

### Wichtig

**W1 – Funken-Knoten P3 und P8 wirken nicht** (behoben: PR #475)
- Wo: `src/shared/Core/Shop.luau:221-258`, `src/shared/Core/GameCore.luau:254, 447, 518`.
- Was passiert: P3 (Auto-Ausbau, 8 Funken) und P8 (dritte Regel, 70 Funken) lassen sich kaufen, aber Auto-Ausbau und dritter Regelplatz kamen nur vom Pass „Smart-Zentrale“. 78 von 215 Funken kauften nichts.
- Behebung: `Shop.envValues` liest die Dauer-Knoten. Der Balance-Bericht bleibt unverändert.

**W2 – Ein Fehler bei einem Spieler stoppt den ganzen Server** (behoben: PR #476)
- Wo: `src/server/Main.server.luau:39-43`, `src/server/Services/Session.luau:359-417`, `src/server/Services/LandService.luau:290-301`.
- Was passiert: Die Sekunden-Schleife lief ohne Fehlerschutz. Ein einziger Laufzeitfehler bei einem Spieler beendete sie für immer: keine Einnahmen, keine Anzeige, bis der Server neu startet.
- Behebung: Jeder Spieler-Schritt läuft geschützt; ein Fehler wird gemeldet, die Schleife läuft weiter.

**W3 – Spieler spielt ohne Speichern weiter, wenn ein anderer Server den Spielstand übernimmt** (behoben: PR #482, gemergt)
- Wo: `src/server/Services/DataService.luau:37-57`.
- Was passiert: Endet die Sitzung von außen (Übernahme der Sperre), wird das Profil inaktiv. Niemand reagierte darauf, der Spieler spielte weiter, gespeichert wurde nichts mehr. Außerdem fehlte `AddUserId` für Löschanfragen nach DSGVO.
- Behebung: Der Spieler wird mit einem Hinweis in seiner Sprache entfernt.

**W4 – Pass geht für die ganze Sitzung verloren, wenn Roblox beim Beitritt nicht antwortet** (Vorschlag)
- Wo: `src/server/Services/PurchaseService.luau:257-285`.
- Was passiert: Beim Beitritt werden die Pass-Merker gelöscht und neu abgefragt. Schlägt die Abfrage fehl, gilt der Pass als nicht vorhanden, und es gibt keinen zweiten Versuch.
- Behebung: Fehlgeschlagene Abfragen (Fehler, nicht „nein“) im Abstand von etwa 30 Sekunden wiederholen.

**W5 – Booster addieren sich ohne Premium zu ×3** (Entscheidung 1, behoben: PR #506)
- Wo: `src/shared/Core/Shop.luau:221-231`.
- Was passiert: Turbo verdoppelt den Verkaufspreis, die Sonnenstunde hebt die Erzeugung um bis zu ×1,5, zusammen ×3. Der Bauplan sagt: höchstens ein Booster wirkt, ×2. Gemessen: Turbo und Sonnenstunde dauerhaft ohne Premium bringen den ersten Ausbau in 9,5 Minuten, schneller als mit Premium und beiden (10,2).

**W6 – Der Gelegenheits-Bot bleibt nach dem ersten Ausbau stehen** (Vorschlag)
- Wo: `sim/Sim.luau:52-60` und die Stelle in `decide`, die `record.clock < bot.crankUntil` prüft.
- Was passiert: `crankUntil` zählt ab Spielbeginn. Nach einem Ausbau kurbelt der Bot nie wieder und hat kein Startgeld. Die Werte für Z5 und Z10 im Bericht und die dafür geweitete Toleranz messen diesen Bot-Fehler, nicht das Spiel.
- Behebung: Die Kurbelzeit nach jedem Ausbau neu zählen (so macht es `scripts/economy.luau`), dann den Bericht neu erzeugen und die Toleranzen prüfen.
- Nachtrag 19.12.2026 (Issue #487): Der Fehler ist behoben, aber meine Folgerung war zu weit gegriffen. Der neu erzeugte Balance-Bericht ist Zeichen für Zeichen gleich. Z2 misst den ersten Ausbau, also vor jedem Neustart. Bei Z10 reicht die Spielzeit des ersten Tages (85 Minuten) auch mit Kurbeln nicht für den zweiten Ausbau (rund 103 Minuten). Bei Z5 erreicht der Bot Stufe 6 auch repariert nicht. Die Zahlen und die geweitete Toleranz messen also das Spiel, nicht den Bot-Fehler.

**W7 – Der Balance-Bericht meldet „OUT“, die Prüfung ist trotzdem grün** (Vorschlag)
- Wo: `scripts/balance.luau:255` und die Bereiche um Zeile 303 und 323, gegen `docs/balance/tolerances.md`.
- Was passiert: Die Bereiche stehen zweimal im Repo und weichen voneinander ab. Der Bericht zeigt für Z3, Z5 und Z6 „OUT“, `tests/test_balance_report.py` prüft gegen die andere Quelle und bleibt grün.
- Behebung: Eine Quelle; das Skript liest die Bereiche aus `tolerances.md`.

**W8 – Sprachumschalter wirkt nur halb und wird nicht gespeichert** (Entscheidung 5)
- Wo: `src/client/Controllers/Hud.luau:126, 159-162`, `src/shared/Core/Data.luau:84` (`settings.lang` wird nie benutzt).
- Was passiert: Die gewählte Sprache gilt nur im Client und nur bis zum Verlassen. Texte, die der Server schreibt (Hinweise an Objekten, Werkzeuge, Meldungen), bleiben in der Sprache des Roblox-Kontos.
- Behebung: Sprache als Nachricht an den Server, in `settings.lang` speichern, Servertexte danach wählen.

**W9 – Fest eingebaute englische Texte** (Vorschlag)
- Wo: `src/shared/Core/Cosmetics.luau:190-191` (Meldung zum Netz-Ausbau an alle), `src/server/Services/Session.luau:162, 175`, `src/server/Services/Action.luau:41` (Kick-Texte).
- Behebung: In `Config/Locale` aufnehmen; die Ausbau-Meldung als Schlüssel plus Werte senden, damit jeder Client sie in seiner Sprache zeigt.
- Dazu: `ShopView.short` schreibt Zahlen sprachunabhängig („1.1K“ mit Punkt).

**W10 – Leistung auf dem Server** (Vorschlag, Messung nur in Studio)
- `src/server/Services/PlotService.luau:330`: rekursive Suche `FindFirstChild("CrankPrompt", true)` je Spieler und Sekunde. Den Verweis einmal merken.
- `src/server/Services/PlotStyle.luau:91-131`: Neon und Kabel werden jede Sekunde neu geschrieben, auch wenn sich nichts ändert. Nur bei Änderung schreiben.
- `src/server/Services/LandService.luau:273`: Die Position der Anker wird alle 0,15 Sekunden gesetzt und an alle Clients repliziert. Nur setzen, wenn sich der Spieler bewegt hat.
- `Session.luau`: Jede Sekunde geht die ganze Ansicht als Delta an den Client. Der Bauplan sieht nur Münzen, Raten und Speicher vor.
- `PlotService.updateUnits` und `PlotGround.write` bauen synchron um; bei großen Parzellen kann das ruckeln.

**W11 – Leistung im Client** (Vorschlag, Messung nur in Studio)
- `src/client/World.client.luau:211`: `glowPlants` ruft viermal pro Sekunde `GetDescendants()` über alle Parzellen auf. Die leuchtenden Teile einmal sammeln und per Ereignis nachführen.
- `src/client/Controllers/Market.luau:887-889`: Bei offenem Markt wird bei jedem Delta neu gezeichnet, mit vielen `GetTextSize`-Aufrufen. Nur neu zeichnen, wenn sich die Karten ändern.
- `src/client/Controllers/TutorialGuide.luau:118-122` und `Market.luau:861-870`: Hervorhebungs-Schleifen laufen dauerhaft, auch ohne Ziel.

**W12 – Spätere Stufen stocken für alle außer dem Optimal-Spieler** (Entscheidung 3, geändert: PR #509)
- Zahlen im Abschnitt „Wirtschaft“. Der Bauplan nennt 12 bis 25 Minuten pro späterer Stufe.

### Kleinkram

- `src/shared/Config/Shop.luau`: Der Kopfkommentar nennt 14 Angebote, es sind 28.
- Der neunte Spieler lädt erst sein Profil und wird dann mit „Server voll“ entfernt (`Session.luau:171-177`). `MaxPlayers = 8` in Studio setzen.
- `PolicyService` liest nur `ArePaidRandomItemsRestricted` und blendet bei einem Fehler den Shop für die ganze Sitzung aus.
- Bestenliste: Namens-Zwischenspeicher ohne Grenze; der letzte Schreibvorgang kann beim Herunterfahren verloren gehen.
- Kurbel-Hinweis ohne Abstandsprüfung auf dem Server; die Grenze von 8 pro Sekunde ist der Schutz.
- Die Ratenbegrenzung in `Action.luau` zählt in festen Fenstern, an der Fenstergrenze ist kurz das Doppelte möglich.
- `TutorialService.entryOf` (`TutorialService.luau:16-33`) kann einen Eintrag anlegen, bevor das Profil geladen ist, und später den gespeicherten Schritt überschreiben.
- `PlantModels.isRemoved` entfernt aus importierten Modellen keine `ProximityPrompt`, `ClickDetector` oder `Seat`.
- Der Zeitsprung zahlt mehr, solange Turbo läuft; seine Münzen können ausgegeben werden, während das Speichern noch scheitern kann.
- Abgelehnte Belege (Tageslimit, Funken nicht nötig) bleiben „noch nicht verarbeitet“; Roblox fragt immer wieder und erstattet nach einigen Tagen.
- Toter Code im Kern: `Shop.advance`, `Shop.activeBooster`, `Shop.generationMultiplier`, `Shop.incomeMultiplier` werden nur von Tests benutzt.
- `profile.sessions` und `profile.firstJoin` (`Data.luau:76-77`) werden anscheinend nie geschrieben (nicht abschließend geprüft).
- `docs/design` zum Land nennt 185 Funken (es sind 215) und „Funken werden nie gegen Robux verkauft“ (es gibt Funken-Pakete).
- Deutsche Texte uneinheitlich: Spaten/Schaufel, Münzen/Coins, Smart Hub/Smart-Zentrale, Leerzeichen vor „%“.
- Mehrere Repo-Workflows schlagen fehl (offene Issues #462 bis #468). `strip-attribution` scheitert bei jedem Pull Request schon beim Start (bei Issues läuft er); dadurch muss ein Fix-Lauf mit Modell die Herkunftszeile entfernen, was der Workflow gerade vermeiden sollte.
- Lokal schlagen 3 Python-Tests in `tests/agent` fehl, weil sie die Git-Umgebung dieser Sitzung nicht vertragen; in der CI sind sie grün.

## Was sauber ist

- **Client-Vertrauen:** Alle Nachrichten laufen durch `Net.check` (nur erklärte Felder, Typen, Zeichenketten bis 64 Zeichen, endliche Zahlen) und durch Ratenbegrenzungen mit Kick bei Dauerfeuer. Der Kern rechnet Preise und Voraussetzungen selbst nach und arbeitet nur auf dem Zustand des absendenden Spielers. Es gibt keine RemoteFunctions. Der Client kann Käufe nur anstoßen; gutgeschrieben wird ausschließlich über `ProcessReceipt`.
- **Speichern:** Sitzungssperre über ProfileStore, automatisches Speichern, Speichern beim Verlassen und beim Server-Ende (`BindToClose`). Schlägt das Laden fehl oder ist die Datenversion neuer als der Code, wird der Spieler entfernt und nichts überschrieben. Migrationen 1 bis 11 liegen einzeln vor; fehlt ein Schritt, wird nicht geladen.
- **Käufe:** Ein Beleg wird genau einmal gutgeschrieben (Beleg-Nummer im Profil, Sperre je Spieler). Bestätigt wird erst, wenn das Speichern mit dieser Beleg-Nummer zurückgemeldet ist; sonst wird die Gutschrift zurückgenommen. Pass-Besitz wird nicht gespeichert, sondern bei Roblox erfragt. Premium ×1,5 und der Deckel ×3 stimmen mit dem Bauplan überein; die Abweichung ist W5.
- **Sonstiges:** Land-Aktionen prüfen Besitz, Haltezeit und Position auf dem Server. Die Bestenliste ist vollständig gegen Fehler geschützt. Keine echten Speicherlecks gefunden. EN und DE haben dieselben Schlüssel (Test). Es gibt einen Test mit Zufallseingaben.

## Wirtschaft, offline gerechnet

`lune run scripts/economy` rechnet nur aus den Werten in `src/shared/Config` und mit den Bots aus `sim/`. Es schreibt nichts.

**Solar nachts:** Mit 10 % Nachtleistung stammen 3,9 % der Solar-Energie und 4,3 % der Solar-Einnahmen aus der Nacht. Mit 0 % statt 10 % dauert der erste Ausbau etwa eine Minute länger (20,5 → 21,5 beim Optimal-Bot). Die Regel ist kaum spürbar, schadet aber nicht.

**Erster Netz-Ausbau** (Median, Minuten; Ziel im Bauplan: echter Spieler 30 bis 45, Bot Z1 22 bis 27):

| Spielertyp | Minuten |
|---|---|
| Optimal-Bot | 20,5 (18,8 bis 24,2) |
| Kind-Bot | 23,0 |
| flotter Spieler | 26,0 |
| gemächlicher Spieler | 33,7 (30,5 bis 36,2) |
| Gelegenheits-Bot | 48,3 |

Der gemächliche Spieler liegt im Ziel. Der Optimal-Bot liegt knapp unter dem Bauplan-Bereich für Z1; der Bericht im Repo nennt 21,4.

**Weg dorthin** (Optimal-Bot, Umsatz erreicht nach Minuten): 1 000 nach 0,8; 10 000 nach 2,8; 100 000 nach 7,3; 1 Mio. nach 12,8; 10 Mio. nach 20,5. Die letzte Zehnerstufe ist die langsamste (7,7 Minuten), es gibt aber keine tote Strecke.

**Rückzahlzeit des ersten Kraftwerks:** von 39 Sekunden (Solarpanel) bis 936 Sekunden (Windrad). Kein Kraftwerk fällt aus der Reihe.

**Käufe** (Optimal-Bot, erster Ausbau in Minuten):

| Kombination | Minuten |
|---|---|
| ohne alles | 20,5 |
| Premium | 16,5 |
| Turbo dauerhaft | 12,5 |
| Sonnenstunde dauerhaft | 12,2 |
| Turbo + Sonnenstunde, ohne Premium | 9,5 (Faktor ×3,00) |
| Premium + Turbo + Sonnenstunde | 10,2 (Deckel ×3) |

Der Bericht im Repo zeigt außerdem: Premium plus Turbo ×50 Einkommen in der ersten Stunde, 10 Dauer-Kraftwerke ×37. Hier **explodiert** der Fortschritt für Käufer.

**Spätere Stufen** (Minuten bis Stufe 1 bis 6, ein Durchlauf):

| Spielertyp | 1 | 2 | 3 | 4 | 5 | 6 |
|---|---|---|---|---|---|---|
| Optimal-Bot | 19 | 34 | 48 | 61 | 79 | 103 |
| flott | 30 | 56 | 81 | 105 | 139 | 181 |
| gemächlich | 31 | 67 | 103 | 145 | 199 | 271 |
| gelegentlich | 49 | 103 | 164 | 244 | 332 | nicht erreicht |

Der Optimal-Bot braucht 13 bis 24 Minuten pro Stufe, das passt zum Bauplan (12 bis 25). Der gemächliche Spieler braucht 36 bis 72 Minuten pro Stufe, mit steigender Tendenz. Hier **stockt** der Fortschritt. Im Bericht des Repos liegt Z2 (zweiter Ausbau) bei 46,4 Minuten statt 26 bis 32.

## Behobene Befunde

| Befund | Issue | Pull Request |
|---|---|---|
| K1 Booster starten | #471 | #479 |
| W1 Funken-Knoten P3/P8 | #472 | #475 |
| W2 Schutz der Server-Schleife | #473 | #476 |
| W3 Sitzungsende beim Speichern | #474 | #482 (gemergt; ersetzt #477) |
| W4 Pass-Abfrage wiederholen | #484 | #496 |
| W6 Kurbelzeit des Mess-Bots | #487 | mit diesem Nachtrag |
| W7 Balance-Grenzen aus einer Quelle | #485 | #498 |
| W9 Server-Texte auf Deutsch und Englisch | #486 | #497 |
| W8 Sprachwahl speichern und überall anwenden | #490 | #502 |
| W5 Nur ein Booster wirkt | #503 | #506 |
| Dauer-Kraftwerke: höchstens 3 je Typ (Entscheidung 2) | #504 | #507 |
| W12 Kosten der Stufen 2 bis 6 | #505 | #509 |

Stand beim Schreiben: Die CI war bei allen vier PRs grün, einschließlich der Luau-Prüfungen und der Balance-Kampagne. Der Review-Bot des Repos hat #475 und #476 freigegeben. Bei #479 verlangt er weitere Studio-Tests (Turbo-Kauf, Abgleich, Verlassen). Bei #477 verlangte er einen Studio-Test für den neuen Kick-Pfad; die Repo-Automatik hat #477 daraufhin geschlossen, die Aufgabe #474 neu gestartet und die gleiche Korrektur mit Test als #482 gemergt.

Jeder PR wurde von einem Entwickler-Agenten geschrieben, von mir als Test-Rolle mit allen Werkzeugen geprüft und von einem getrennten Review-Agenten gelesen. Beim Booster-PR fand das Review zwei Wettlauf-Fehler (doppelter Start beim Beitritt, Verlust beim Verlassen während eines Kaufs); beide sind eingearbeitet. #476 und #479 ändern verschiedene Stellen derselben Datei `Session.luau`; die Reihenfolge beim Mergen ist egal.

Nicht umgesetzt, obwohl ohne Studio machbar: W4, W6, W7, W9. Grund: Das Repo deckelt offene Pull Requests auf 5 (AGENTS.md). Mit den zwei schon offenen (#455, #461), den vier Korrekturen und diesem Bericht ist der Deckel bereits überschritten. W6 und W7 ändern außerdem die gemessenen Balance-Zahlen. Nachtrag 19.12.2026: Dafür gibt es jetzt die Issues #484 (W4), #487 (W6), #485 (W7) und #486 (W9).

## Annahmen

- „Normaler Ablauf“ habe ich so gelesen: je Thema ein Issue, ein Zweig `agent/<Nummer>-<name>`, kleine Commits `V0.22-<NAME>: …`, ein PR mit `Closes #…`. Die Agenten dieser Sitzung haben die Rollen Entwickler, Test und Review getrennt übernommen; die Repo-Workflows (Review, Automerge) laufen zusätzlich.
- Entwickler- und Review-Agenten liefen auf dem Modell „sonnet“ (AGENTS.md: opus nur mit Freigabe).
- Booster-Korrektur, bewusste Festlegungen:
  - Ein bezahlter Booster wird nie wegen einer vollen Server-Warteschlange abgelehnt. Der eigene Vorrat bleibt bei 60 Minuten gedeckelt, die Sonnenstunden mehrerer Käufer zusammen können darüber liegen.
  - Verlässt der Käufer einen laufenden Server, bleibt seine Sonnenstunde bei den verbleibenden Spielern. Geht er als Letzter, behält er den Rest (der leere Server schließt). Turbo behält er immer.
  - Fährt der Server herunter, bleibt der zuletzt gesicherte Stand im Profil (höchstens eine Sekunde alt).
  - Käufer werden über den Namen zugeordnet, wie es die Anzeige schon tat.
- Die GitHub-Anbindung dieser Sitzung hängt an jeden PR-Text automatisch eine Herkunftszeile an, die ich nicht entfernen kann. Auf `agent/…`-Zweigen entfernt sie der Fix-Lauf des Repos von selbst (Label `formfix`); das kostet je PR eine zusätzliche CI-Runde. Der eigentlich dafür gebaute Workflow `strip-attribution` scheitert bei Pull Requests schon beim Start (Issue #462). Commits und Dateien enthalten keine Herkunftszeilen.
- Die Repo-Automatik hat die Zweige der PRs neu geschrieben (gleicher Inhalt, neue Commit-Nummern).
- Dieser Bericht und `scripts/economy.luau` brauchen kein Changelog-Fragment (nichts für Spieler Sichtbares).

## Studio-Lauf vom 19.12.2026

Gemessen von einer zweiten Sitzung auf Daniels Rechner über Studio-MCP (nur lesen und testen), `main` bei `91488a2`. Die Werte sind von dort übernommen, nicht in dieser Sitzung gemessen. Die Schritte 1, 8, 11 und 13 liefen mit `test.project.json`, die Neustart-Teile von 2, 3 und 5 mit `default.project.json`, weil das Testprojekt den Spielstand nur im Arbeitsspeicher hält (`DataService.useMock`).

| Nr. | Schritt | Ergebnis | Beleg |
|---|---|---|---|
| 1 | Alle Server-Tests | fehlgeschlagen | 45 bestanden, 1 fehlgeschlagen. Nur `Session` fällt: `TutorialService:46: attempt to index nil with 'FireClient'`. Der Test-Attrappe fehlte die Tutorial-Nachricht; danach blieben zwei Testspieler im Spiel. Issue #488, PR #491. `PurchaseService`, `BoostService` und `DataService` bestehen. |
| 2 | Testkauf Sonnenstunde | bestanden | Banner mit Restzeit, Erzeugung 0,150 → 0,300. Neustart: vorher „noch 8:01“, gespeichert 477,3 s, nach dem Neustart „noch 7:49“ und weiterlaufend. |
| 3 | Testkauf Turbo | bestanden | Einkommensfaktor 1,50 → 3,00 (Flaute ×1,5 mal Turbo ×2). Raus und wieder rein: vorher „noch 13:01“, gespeichert 777,3 s, danach 770,8 s. |
| 4 | Zwei Spieler, Sonnenstunde | offen | Braucht Studios lokalen Server mit 2 Spielern, von Hand. |
| 5 | Letzter Spieler geht | bestanden | Nach 2 Minuten „noch 8:02“, gespeichert 478,8 s, nach dem Wiederkommen „noch 7:50“. Reihenfolge in drei Messungen: erst `PlayerRemoving`, 9 bis 30 ms später `BindToClose` mit 0 Spielern. |
| 6 | Funken-Knoten P3 und P8 | offen | Das Testkonto besitzt den Smart-Hub-Pass und hat 0 Funken. Braucht ein Konto ohne Pass mit 8 und 70 Funken. |
| 7 | Spielstand-Übernahme (PR #482) | offen | Braucht zwei Server auf demselben DataStore. |
| 8 | Fehlerschutz (PR #476) | bestanden | Der Schritt der zwei hängengebliebenen Testspieler scheiterte jede Sekunde mit Meldung im Protokoll, der echte Spieler verdiente weiter (Coins 623,0 → 637,7 in 6,5 s). |
| 9 | Leistung Client | offen | Der MicroProfiler zeigt Skripte nur namenlos; `glowPlants` ließ sich nicht zuordnen. Die Bildzeit war bei 60 Bildern pro Sekunde gedeckelt und sagt nichts aus. |
| 10 | Leistung Server mit 8 Spielern | offen | Braucht 8 Clients. |
| 11 | Sprache umschalten | fehlgeschlagen | Konto `de-de`, auf Englisch umgeschaltet: Werkzeugname und alle Objekt-Hinweise bleiben deutsch, weil der Server die Kontosprache nimmt (Issue #490, Entscheidung 5). Der Bestenlisten-Knopf hing eine Umschaltung hinterher (Issue #489, PR #492). HUD, Markt, Tutorial und Bestenliste wechseln richtig. Meilenstein- und Kick-Texte wurden nicht ausgelöst. |
| 12 | Servergröße | offen | `MaxPlayers` steht auf 60. Auf 8 stellen (Spiel-Einstellungen, Daniel). |
| 13 | Fremde Bedienelemente | bestanden | `workspace.Plots`: 33 `ProximityPrompt`, alle vom Spiel; 0 `ClickDetector`, 0 `Seat`. |

Kein Fehler, aber aufgefallen: Die HUD-Zeile „Preis x…“ zeigt nur den Marktpreis aus Tageszeit und Wetter; den Turbo zeigt sein eigenes Banner.

## Entscheidungen für Daniel

1. **Dürfen sich zwei Booster verstärken?** Wer Turbo und Sonnenstunde gleichzeitig hat, verdient ohne Premium dreimal so viel. Der Bauplan sagt: Es wirkt immer nur einer, also doppelt; mehrere Booster verlängern nur die Zeit. Empfehlung: dem Bauplan folgen. Sonst ist die Kombination aus zwei Boostern stärker als Premium und macht Premium unattraktiv. Nachtrag 19.12.2026: Umgesetzt (Issue #503, PR #506). Annahme: Laufen beide, wirkt der Turbo (×2, der stärkere und der eigene); die Sonnenstunde wirkt nur, solange kein Turbo läuft. Beide Zeiten laufen dabei weiter ab.
2. **Funken-Pakete und Dauer-Kraftwerke gegen Robux:** Der Bauplan sagt, Pässe verkaufen Bequemlichkeit, keinen Fortschritt. Die Planungsnotiz zum Land sagt sogar, Funken würden nie verkauft. Im Shop gibt es beides, und zehn Dauer-Kraftwerke bringen in der ersten Stunde das 37-Fache. Empfehlung: bewusst entscheiden. Wenn es bleiben soll, den Bauplan anpassen und die Dauer-Kraftwerke schwächer oder teurer machen; so wie jetzt entwertet ein Kauf die erste Spielstunde. Nachtrag 19.12.2026: Dauer-Kraftwerke sind auf 3 je Typ begrenzt, die Zehnerpakete sind aus dem Shop entfernt (Issue #504, PR #507). Die Grenze 3 stammt aus der Messung (Optimal-Bot, Minuten bis Stufe 6 mit den alten Stufenkosten): ohne Kauf 102,9; 1 je Typ 90,9; 3 je Typ 84,3; 10 je Typ 72,7; Premium allein 84,1. Mit 3 je Typ lag der Kauf also gleichauf mit Premium. Meine erste Einschätzung („das 37-Fache entwertet die erste Stunde“) war zu hart: Der Faktor entsteht erst nach dem ersten Ausbau und wächst über die Neustarts. Funken-Pakete sind unverändert; der Bauplan ist an dieser Stelle noch nicht angepasst. Offen: Mit den kürzeren Stufen aus Punkt 3 sind 3 Dauer-Kraftwerke wieder stärker als Premium (Stufe 6 nach 50,0 gegen 60,0 Minuten).
3. **Tempo nach dem ersten Ausbau:** Der erste Ausbau passt für normale Spieler (34 Minuten). Danach braucht ein gemächlicher Spieler 36 bis 72 Minuten pro Stufe, geplant waren 12 bis 25. Empfehlung: zuerst den Mess-Bot reparieren (Punkt 4), dann die Kosten der Stufen 2 bis 6 senken, bis ein gemächlicher Spieler bei etwa 30 Minuten pro Stufe liegt. Die Zielwerte im Bauplan sollten für einen normalen Spieler gelten, nicht für den perfekten. Nachtrag 19.12.2026: Umgesetzt (Issue #505, PR #509). Nötiger Umsatz der Stufen 2 bis 6 jetzt 12, 30, 50, 250 und 900 Mio. (vorher 60 Mio. bis 78 Mrd.); Stufe 1 und die Stufen 7 bis 10 sind unverändert. Gemessen für den gemächlichen Spieler aus `scripts/economy.luau`: 29,0, 29,4, 30,3, 30,8 und 30,1 Minuten pro Stufe, über 9 Zufallsreihen und 3 Startzeiten 24 bis 42 Minuten. Die Zielbereiche in `docs/balance/tolerances.md` sind dafür neu gesetzt; der Bericht zeigt 0 von 11 Zeilen außerhalb. Nebenwirkungen, bewusst in Kauf genommen: Der Optimal-Bot braucht nur noch 9 bis 13 Minuten pro Stufe und erreicht Stufe 6 nach 73 Minuten (Bauplan: 100 bis 130). Stufe 7 bleibt für den gemächlichen Spieler bei etwa 97 Minuten, ein Sprung nach 30. Die Kostenkurve ist bis Stufe 6 fast flach und springt danach. Sauberer wäre ein Startbonus nach jedem Ausbau statt niedrigerer Kosten, denn die Zeit steckt im Neuaufbau, nicht im Umsatzziel; das ist ein Vorschlag, nicht umgesetzt.
4. **Mess-Bot reparieren:** Der „Gelegenheitsspieler“ in der Simulation hört nach dem ersten Ausbau auf zu kurbeln und kommt kaum noch voran. Die Zahlen, an denen die Balance geprüft wird, sind dadurch zu pessimistisch, und eine Toleranz wurde deshalb geweitet. Empfehlung: reparieren und die Toleranzen danach neu festlegen. Die Berichtszahlen ändern sich dadurch, das Spiel selbst nicht. Nachtrag 19.12.2026: Repariert (Issue #487). Die Berichtszahlen haben sich dadurch nicht geändert, die Toleranzen bleiben also, wie sie sind; der langsame Fortschritt des Gelegenheitsspielers ist echt (siehe W6 und Punkt 3).
5. **Sprache merken:** Der Sprachumschalter gilt nur bis zum Verlassen, und ein Teil der Texte folgt ihm nicht. Empfehlung: die Wahl speichern und für alle Texte verwenden. Kleiner Umbau. Nachtrag 19.12.2026: Umgesetzt (Issue #490, PR #502), in Studio noch nicht gelaufen.
6. **Zeitsprung 20 Minuten oder 1 Stunde?** Der Bauplan nennt eine Stunde, eingebaut sind 20 Minuten. Empfehlung: 20 Minuten behalten (weniger Sprung im Fortschritt) und den Bauplan anpassen.
7. **Wem gehört die Sonnenstunde, wenn der Käufer geht?** Jetzt bleibt sie beim Server, damit die anderen nicht plötzlich im Dunkeln stehen; nur der letzte Spieler nimmt den Rest mit. Empfehlung: so lassen. Die Alternative (sie geht immer mit dem Käufer) ist für den Käufer besser, für die Mitspieler überraschend.
8. **Fehlende Pass-Antwort von Roblox:** Antwortet Roblox beim Beitritt nicht, fehlt dem Spieler sein Pass bis zum nächsten Beitritt. Empfehlung: im Hintergrund wiederholen (W4). Kein Risiko, nächster kleiner PR.
