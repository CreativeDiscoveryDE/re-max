# M.A.X. Nachbau – Design-Notizen

Entscheidungen und Ideen, damit nichts verloren geht.
Ablage im Projekt: `res://docs/DESIGN.md` (Godot ignoriert .md-Dateien beim Export).

---

## Grundsätze

- **Optik von M.A.X., Bedienung modern.** Kein 1:1-Klon des 640×480-HUDs.
- Basisauflösung **3840 × 2160**, Stretch Mode `canvas_items`, Aspect `expand`.
- Original-Grafiken werden ×4,5 skaliert (480 px → 2160 px).
- Alle Texte über Übersetzungsschlüssel (`de.po` / `en.po`).
- Dateien in `snake_case`, Verschieben nur im FileSystem-Dock von Godot.
  Ausnahme: aus MAX.RES exportierte Grafiken behalten ihren Originalnamen (z. B. `BARFUEL.png`),
  damit man sie mit `tools/maxres.py` wiederfindet und neu erzeugen kann.

### Daten und Anzeige getrennt
- **Daten + Regeln** sind reine Objekte (`RefCounted`) in `scripts/`, ohne Nodes:
  - `MapData` – Größe, Gelände **je Feld**, Feldgröße. Einzige Stelle für Feld ↔ Weltpixel
	(`cell_rect`, `cell_center`, `world_to_cell`, `pixel_size`).
  - `UnitState` – Zustand einer Einheit (Feld, Punkte, Treffer, Weg, Blickrichtung …).
  - `MatchState` – die Partie: Config, Karte, Rohstoffe, Teams, Einheiten, Runde, Phase
	(`LANDING → PLAYING → ENDED`). Alle Änderungen laufen hierüber (`land`, `order_move`,
	`step`, `end_turn`); Signale `unit_added`, `unit_moved`, `turn_started`, `phase_changed`.
  - `StartRules` – Landeplatz gültig?, Ring um die Station, Computer-Landeplatz.
- **Anzeige** (Nodes) hört zu und zeigt an: `WorldMap` zeichnet `MapData`, `Unit` zeigt einen
  `UnitState`, `UnitLayer` legt zu jedem neuen `UnitState` automatisch einen Node an.
  `game_world.gd` verbindet nur.
- **Zufall:** ein Partie-Seed (`GameConfig.match_seed`), daraus je Zweck ein eigener Strom
  (`match_state.rng("resources")`, `"ai_landing"`). Gleicher Seed = gleiche Partie.
- **Ziel:** Speichern = `MatchState` schreiben; eigene/größere/16:9-Karten, Editor und
  Zufallskarten erzeugen nur ein anderes `MapData` – nur `WorldMap` müsste neu zeichnen lernen
  (z. B. großes Bild in Blöcken + Geländemaske mit einem Pixel pro Feld).

### Ordnerstruktur
- **Nach Bereich, nicht nach Dateityp:** Was nur eine Szene braucht, liegt neben dieser Szene.
- `scenes/main_menu/`, `scenes/settings_menu/` – Szene, Skript und ihre Grafiken
- `scenes/game_world/` – Spielwelt, Kamera. `game_world.gd` baut auf (Landung, Pause, Rohstoffleisten),
  Kindknoten in game_world.tscn: `turn_flow` (Züge, Computer, Rundenuhr), `session_keeper` (Speichern,
  Laden, Verlassen), `unit_commands` (Menü- und Dialogbefehle, Hinausfahren), `match_announcer`
  (Meldungen), `game_keys` (Tasten), dazu `view_executor` für den Computerzug
  - `map/` – Karte, Wasser-Shader, Raster, Rohstoff-Overlay
  - `hud/` – Rahmen, HUD; Unterordner `minimap/`, `top_bar/`, `resource_bar/`
  - `units/` – Einheiten-Anzeige: `unit_layer.gd` (Unit-Nodes, Sicht, Auswahl) mit Kindknoten in
	game_world.tscn – `unit_input` (Bedienung), `action_player` (Abspielen mit Animation),
	`unit_overlay` (Weg, Auswahl, Kreise), `site_view` (Baustellen), `seen_buildings`,
	`saved_groups`. Neue Bedienung kommt nach unit_input, neue Animationen nach action_player.
- `scripts/` – Logik ohne eigene Szene (`autoloads/`, `game/`, `units/`, `ai/`)
  - `game/match_state.gd` – die Partie: wer wo steht, Fahren, Ablauf der Züge, Spielstand, alle Signale
  - `game/rules/` – Regeln nach Bereichen, je eine Klasse, die die Partie schwach hält (WeakRef):
	`combat`, `mines`, `infiltration`, `logistics`, `workshop`, `builders`, `factories`, `satellite`,
	`research_rules`, `derelicts`, `auto_survey`. Aufruf direkt: `match_state.combat.fire(a, b)`.
	Neue Regeln kommen in den passenden Bereich (oder einen neuen), nicht in MatchState.
  - Computerzug: `ai/computer_turn.gd` (ComputerTurn) führt die Aktionen der KI aus. Was Zeit braucht
	(Fahren, Schießen, Ein-/Ausladen, Hinausfahren), macht ein `TurnExecutor`: im Spiel
	`scenes/game_world/view_executor.gd` (animiert), ohne Bild `game/rules_executor.gd` (sofort, für
	Tests wie `tests/test_ai_match.gd` – KI gegen KI auf einer echten Karte).
- `assets/` – nur was mehrere Bereiche nutzen: `fonts/`, `audio/`, `maps/`, `survey/`,
  `ui/` (gemeinsamer Hintergrund + noch unbenutzte Grafiken), `units/portraits/`
- `resources/` – Themes, Übersetzungen
- `tests/` – feste Regeltests mit GUT (`addons/gut/`, nicht im Export)

### Tests
Regeltests laufen ohne Fenster gegen `MatchState`. Grundlage ist `tests/match_test.gd` (`MatchTest`):
Karte aus lauter Land, zwei Teams, Team 0 am Zug, `spawn()` und `drive()` als Helfer. Jede Datei
`tests/test_*.gd` erbt davon. Ausführen (vorher einmal `--import`, wenn neue Klassen dazukamen):

	godot --headless -s addons/gut/gut_cmdln.gd

Im Editor gibt es dafür das GUT-Panel unten. Vor jedem Umbau laufen lassen; neue Regeln bekommen
gleich einen Test dazu.

## Karte

- Jede WRL-Datei ist eine Karte (`snow_1` = „Snowcrab“).
- Lore-Idee: Die vier Welttypen bekommen eigene **Planetennamen**,
  die sechs Karten sind **Landezonen** auf diesem Planeten.
- `GameConfig.map_id` = Dateiname der Karte.
- Gelände steht **je Feld** in `MapData` (beim Laden aus dem Geländetyp der Kachel übernommen),
  nicht in der Grafik. Breite und Höhe sind unabhängig (16:9-Karten möglich).
- Wasser- und Küstenanimation per **Palettenrotation** (Shader `palette_cycle.gdshader`).
  Bereiche: 96–102, 103–109, 110–116, 117–122, 123–127.
  → 110–115 noch gegen andere Karten prüfen.
- Raster um die Felder: Node `Grid` (`map_grid.gd`), Taste **G**, standardmäßig aus.

## Rohstoffe im Boden

- Verteilung wie im **Original-M.A.X.** (rekonstruiert von klei1984/max, MIT-Lizenz).
- **Festes 2×2-Gitter:** Rohstoff auf (gerade, gerade), Gold auf (ungerade, gerade),
  Treibstoff auf (ungerade, ungerade), (gerade, ungerade) bleibt immer leer.
  → Pro Feld höchstens ein Rohstoff, eine Mining-Station (2×2) steht immer auf allen dreien.
- Menge **0–16** pro Feld. Daten in `ResourceMap` (`scripts/game/resource_map.gd`), ein
  `PackedByteArray` für die Mengen, der Typ ergibt sich aus der Position.
- Erzeugung in `ResourceAllocator` (`scripts/game/resource_allocator.gd`):
  1. Grundrauschen auf allen Gitterfeldern
  2. Startfleck Rohstoff + Treibstoff an jedem Landeplatz (bei Rich ca. 14 / 9 in der Mitte)
  3. gemischte Flecken (Rohstoff + Treibstoff an derselben Stelle)
  4. Flecken pro Rohstoff in einem versetzten, leicht verwackelten Raster
  5. 2×2-Zonen unter der Mindestmenge leeren → übrig bleiben die Flecken
- **Formvariation** (eigene Erweiterung): Auslauf pro Fleck ±1, Flecken leicht oval.
- Liegen überall, auch im Wasser – nur **Berge (BLOCKED) bleiben leer**.
- **Poor / Medium / Rich pro Rohstoff** ändert Abstand, Stärke und Auslauf der Flecken.
  Belegt sind immer ca. 6–7 % der Felder, die Stufe bestimmt vor allem die Ergiebigkeit.
  Zahlen in `resources/game/resource_gen_settings.tres` (Klassen `ResourceGenSettings`,
  `ResourceLevel`), zugewiesen am Node `GameWorld`.
- Erzeugt wird erst, wenn alle Landeplätze feststehen (wie im Original), mit
  `GameConfig.resource_seed` – gleicher Seed = gleiche Verteilung für alle.
- **Sichtbarkeit:** Zu Beginn sieht man nur das Startgebiet (8 × 8 Felder), der Rest muss
  von einer Einheit (Surveyor) aufgedeckt werden. „Erkundet“ wird pro Team gespeichert.
- ⚠️ **Fairness-Regel: Die KI sieht nur, was ihr Team erkundet hat** (`is_explored`).
  Sie fragt Mengen nie für unerkundete Felder ab – keine Ausnahme.
- Anzeige: `ResourceOverlay` mit den Original-Markierungen (`assets/survey/`), Taste **R**.
  Debug: **F9** zeigt alle Rohstoffe – nur beim Start aus dem Editor.
- Vorerst nicht: Ausgleich zwischen Startplätzen (mehr Rohstoffe für schlechter versorgte Spieler).

## Wirtschaft (Bergwerk, Kraftwerk)
Wie im Original (`GameManager_ManageEconomy`, `ProductionManager`, `Cargo_*`), Regeln in
`scripts/game/economy.gd` (ohne Anzeige):
- **Verbund:** eigene Gebäude mit Verbindungsstücken (`connector_frame` in units.json) und Verbinder,
  die sich mit einer Kante berühren, gehören zusammen (Original `UnitsManager_UpdateConnectors`) –
  direkt nebeneinander oder über eine Verbinder-Kette. Straße, Plattform, Brücke verbinden nicht.
- **Zu Beginn jedes Teamzugs** (auch im ersten Zug nach der Landung) wird jeder Verbund abgerechnet:
  - **Bergwerk:** fördert bis zu 16 pro Zug, aufgeteilt auf Rohstoff / Treibstoff / Gold, je Sorte
	höchstens, was unter seinen 4 Feldern liegt (max. 16). Vorkommen werden **nie leer**.
	Braucht 1 Strom. Mit STOP aus = fördert nichts.
  - **Kraftwerk:** 2 Treibstoff → 1 Strom – auch wenn der Strom gerade nicht gebraucht wird.
  - Ergebnis kommt in die **Lager** des Verbunds (`cargo` + `cargo_type` aus units.json:
	Bergwerk 25 Rohstoff, später Lager/Tank/Tresor), bis sie voll sind; der Rest ist verloren.
- **Jedes Gebäude einzeln:** START/STOP schaltet nur das gewählte Gebäude, auch ein Kraftwerk.
  Das Spiel greift nur ein, wenn im Verbund etwas fehlt (Original: `OptimizeProduction` läuft nur
  bei negativen Werten) – geprüft nach jedem START/STOP, bei **End Turn** (Original
  `GameManager_RefreshOrders`) und noch einmal beim Fördern zu Beginn des nächsten eigenen Zugs:
  1. Strom = laufende Kraftwerke − Bedarf der laufenden Bergwerke; Treibstoff = Lager +
	 Förderung − Verbrauch der Kraftwerke. Alles ≥ 0 → nichts ändert sich.
  2. Fehlt Treibstoff → Förderung von Rohstoff/Gold zu Treibstoff umschichten, sonst ein
	 Kraftwerk aus.
  3. Fehlt Strom → ein ausgeschaltetes Kraftwerk an, wenn der Treibstoff dafür reicht; neu prüfen.
  4. Geht nichts mehr → ein Bergwerk aus: das, das am wenigsten Treibstoff fördert (Original
	 `OptimizeMiningIndustry` – sonst ginge das Bergwerk aus, das die Kraftwerke versorgt, und
	 danach nacheinander alles).
  Das gerade geschaltete Gebäude (Original: `selected_unit`): ein ausgeschaltetes wird nicht wieder
  eingeschaltet, ein eingeschaltetes Bergwerk geht bei Mangel als Erstes wieder aus. Gefördert wird erst zum Zugbeginn.
- **Kraftwerke sind nach dem Bau aus** (auch `/spawn`), nur das Kraftwerk der Landung läuft.
- **Abschalt-Reihenfolge** bei Strommangel (`Economy.CONSUMERS`): Original erst Forschung,
  Öko-Sphäre, Funkturm, dann Fabriken, Bergwerke zuletzt – bisher gibt es nur Bergwerke.
- **Meldung** (Originaltexte aus `ProductionManager`), nur wenn wirklich etwas fehlte, jede
  Gebäudeart einmal, unten rechts und im Verlauf, ohne Sprachausgabe (auch im Original keine):
  „Vorgenommene Einstellungen: / Mehr Energie benötigt, Energie-Generator eingeschaltet. /
  Mehr Treibstoff benötigt, … ausgeschaltet. / Treibstoffgewinnung auf 4 gesteigert.“
  Betrifft es das gerade geschaltete Gebäude: „Kann Bergwerk nicht einschalten, Energie benötigt.“
  MatchState meldet `economy_adjusted(team, notes)`, Text baut `game_world.gd`.
  **F1** springt zum ersten betroffenen Gebäude, jedes weitere F1 reihum zum nächsten
  (`Announcer.next_jump_cell`; gilt für alle Meldungen, die anderen haben nur einen Ort).
- **Sounds** wie im Original: Gebäude an = `…17.wav`, aus = `…18.wav` (z. B. `mstat17/18`,
  `powgn17/18`). Ein gescheitertes START geht kurz an und gleich wieder aus – zu hören ist die 18.
  Automatisches Umschalten anderer Gebäude spielt keinen eigenen Sound (Original nur am
  ausgewählten Gebäude; bei uns wie bisher in Hörweite).
- **Startaufteilung** eines Bergwerks (`UnitsManager_SetInitialMining`): erst 2 Treibstoff (für
  ein Kraftwerk), dann Rohstoff, dann restlicher Treibstoff, dann Gold. Beim Start-Bergwerk erst,
  nachdem die Rohstoffe verteilt sind.
- Gespeichert: Förderung je Sorte (`mining`) und Lagerbestand.
- **Lager:** Bergwerk 25 Rohstoff; Lagereinheit (`ADUMP`), Treibstoff-Tank (`FDUMP`), Goldtresor
  (`GOLDSM`) je 50 – Ingenieur, 2 Runden, kleine Platte. Gefüllt wird zuerst das Bergwerk, dann die
  Lager in Reihenfolge; was nicht passt, ist verloren. Lager haben im Menü nur X-FER (Original
  `Popup_InitFuelSuppliers`), START/STOP gibt es nur bei Gebäuden mit Strom-Rolle (Bergwerk,
  Generator), nur diese zeigen das „an“-Bild; Lager/Verbinder zeigen den Status „WARTET“.
- **Verteilung** ändern: Menü „Verteil“, siehe unten.
- Noch nicht: große Kraftwerke, Gold als Team-Guthaben, Computer-Bonus (Original: Meister/Gott
  fördern mehr).

## Verteilungs-Menü (Bergwerk)
Wie im Original (`AllocMenu`, Hintergrund `ALLOCFRM` ×4,5), Regeln in `Economy.allocation` /
`set_mining`, Befehl `MatchState.allocate` / `finish_allocation`, Anzeige `scenes/allocate_menu/`:
- **„VERTEIL“** (en ALLOCATE) ganz oben im Menü eines eingeschalteten Bergwerks (ausgeschaltet nur
  START). Gilt für den **ganzen Verbund** – alle eingeschalteten Bergwerke zusammen.
- Je Sorte (Rohstoff, Treibstoff, Gold) drei Balken: **Förderung** (◄ ► ±1, Klick in den Balken
  setzt den Wert), **Verbrauch** „10 (+12 / Runde)“ (bisher: Treibstoff der Generatoren),
  **Reserve** = Lagerbestand / Lagerplatz im Verbund. Maßstab = Vorkommen unter den Bergwerken.
- **Regel** (`AllocMenu_Optimize` + `Allocator::Optimize`): je Bergwerk höchstens 16, je Sorte
  höchstens das Vorkommen. Mehr von einer Sorte erst aus freier Leistung; eine andere Sorte wird
  dort nur zurückgenommen, wenn sie **anderswo im Verbund** wieder gefördert werden kann (rekursiv) –
  die anderen Sorten bleiben in der Summe gleich. Was so nicht erreichbar ist, deckt das
  **Absperrband** rechts im Förderbalken ab. Weniger: Bergwerk für Bergwerk zurücknehmen.
- **Balken** (`AllocBar`) wie in der oberen Leiste **geschoben, nicht abgeschnitten**: das
  ausgefranste Ende steht beim Wert, das Band schiebt sich von rechts herein. Eigene Exporte in
  Originalgröße (nicht die gekürzten der Leiste), Ecke als Transparenzfarbe (`--key-corner`),
  Zahl auf einem dunkelblauen Kasten so breit wie der Text.
- Schließen (Fertig/Esc/Enter): Strom und Treibstoff im Verbund ausgleichen wie bei START/STOP.

## Bauen – Teil A: Baumenü
Wie im Original (`MobileBuildMenu`, Hintergrund `CONBUILD`), Regeln in `scripts/game/construction.gd`:
- **„BAUEN“** im Einheitenmenü bei Konstrukteur und Ingenieur (nur im eigenen Zug). Öffnet das
  Vollbild-Menü `scenes/build_menu/`.
- **Wer was baut** (`built_by` in units.json, Original im verschlüsselten Regelskript, bei uns
  nach dem Handbuch): Konstrukteur die großen Gebäude (Bergwerk, Kraftwerk groß, Fabriken,
  Forschung …), Ingenieur die kleinen (Generator, Lager, Tank, Tresor, Türme, Straße, Verbinder …).
  In der Liste stehen nur schon eingebaute (mit Sprite) – jedes neue Gebäude erscheint von selbst.
- **Reihenfolge** wie im Original (`Construction.BUILD_ORDER`, auch für die Fabriken). Der Haken
  „A–Z“ unter der Liste sortiert nach dem Namen in der eingestellten Sprache und bleibt gemerkt
  (`Settings.build_list_sorted`).
- **Liste rechts:** Symbol (erstes Bild aus dem Sprite-Blatt, Teamfarbe), Name, Runden – rot,
  wenn der Rohstoff im Fahrzeug für ×1 nicht reicht. Pfeile/Mausrad blättern (Mausrad überall im Menü –
  die Karte dahinter zoomt nicht mit), Doppelklick = Fertig.
- **Links:** großes Bild (`portrait`, sonst Infofeld-Animation); Häkchen „Beschreiben“ legt den
  Originaltext (`description` → `UNIT_…_DESC`) darüber und bleibt zwischen den Aufrufen gesetzt.
  Darunter die **Werte-Tafel** (`BuildStats`, Original `UnitStats_DrawStats`): Zahl gelb,
  Bezeichnung, Symbolreihe in Fünfergruppen, rote Trennlinie; Produktion, Bedarf, Panzer,
  Treffer, Scan, Kosten (`Construction.build_cost`, Original `GetNormalRateBuildCost`: Gebäude
  2 Rohstoff je Bauzug, Infanterie/Infiltrator 1, alle anderen 3).
- **Porträts und Beschreibungen** für alle Einheiten aus den Original-Daten (`portrait`,
  `description` → `UNIT_<ID>_DESC`). Der Verbinder wird in der Liste als Kreuz aus Nabe und vier
  Armen gezeigt (allein wäre er eine winzige Nabe).
- **Tempo ×1/×2/×4** (Original `BuildMenu_GetMaxPossibleBuildRate`, `GetTurnsToBuild`):
  Rohstoff pro Runde 2 / 8 / 24, Runden und Kosten je Tempo; was der Vorrat nicht hergibt, ist
  gesperrt; gewählt = grün. Beispiel Bergwerk (12 Runden), 60 Rohstoff: ×1 12/24, ×2 6/48, ×4 5/56.
- **Fertig/Enter** merkt Gebäude, Tempo und Pfad am Fahrzeug (`UnitState.build_unit/_rate/_path`,
  gespeichert); bei ×1 ohne genug Rohstoff Original-Warnung „Nicht genügend Material …“.
  **Abbruch/Esc** nichts. „?“ ohne Funktion. Ingenieur: zusätzlich „Pfad“ (für Teil B).
- **Grafiken:** `maxres.py export … --scale 4.5 --palette-from CONBUILD` (Symbole mit
  `--key-corner`), alle Positionen = Original-Pixel × 4,5. Labels sind echte Labels, nicht skaliert.

## Bauen – Teil B: Bauplatz wählen
Wie im Original (`MobileBuildMenu::Build`, `GetUnitActionCursor` bei `SELECT_SITE`,
`UnitsManager_IssueBuildOrder`, `Access_IsAccessible`), Regeln in `Construction`:
- **Gültiger Platz** (`can_place`, Geländearten aus dem Original-`land_type`): jedes Feld auf der
  Karte, kein Fahrzeug, kein anderes Gebäude, **kein Schrott**; das Feld des Bauenden zählt als frei.
  - Gebäude: **reines Land** oder eigene Wasserplattform; Straße und eigener Verbinder dürfen
	darunter liegen (verschwinden, wenn das Gebäude fertig ist), ein fremder Verbinder nicht.
  - Straße: reines Land oder eigene Plattform (Küste nur mit Plattform), nicht auf eine Straße.
  - Verbinder: überall außer Bergen, **auch auf Wasser ohne Plattform**; nicht auf einen Verbinder.
  - Wasserplattform, Brücke: Wasser oder Küste, nichts anderes am Boden (auf der Brücke darf nur ein
	Verbinder liegen).
- **Großes Gebäude (2×2, Konstrukteur):** Band `LRGTAPE` (Bild 0, Absperrband); es schließt immer
  das Feld des Konstrukteurs ein, Anfang = erste freie der 4 Lagen (Reihenfolge des Originals),
  danach bestimmt die Maus links/rechts bzw. oben/unten vom Konstrukteur die Lage, nur auf gültige
  Plätze. Meldung „Positionieren Sie das Band …“ mit Ansage F049/F050 (sagt genau das) – auch
  beim Pfad-Band, nicht beim Ingenieur ohne Band.
- **Kleines Gebäude (Ingenieur):** kein Band – er baut auf seinem eigenen Feld.
  **Pfad:** kleines Band `SMLTAPE`, nur in Zeile oder Spalte des Ingenieurs.
- **Zeiger** über dem Band `MAP_PTR` (Original CURSOR_MAP2), sonst „geht nicht“. **Klick ins Band**
  mit dem Befehls-Klick (Steuerungs-Preset) legt den Platz fest
  (`UnitState.build_site`, gespeichert): „Bergwerk 2 wird nach 6 Runden verfügbar sein.“
  Kein Platz frei: „Der … befindet sich in einer ungültigen Fläche …“.
- **Abbruch:** Esc, andere Auswahl, „End Turn“ – Band weg, Wahl verfällt (`cancel_build`).

## Bauen – Teil C: Bauen über Runden, Herausfahren, Pfad
Wie im Original (`StartBuilding`, `PositionInTape`, `PrepareConstructionSite`, `UpdateProduction`,
`SpawnNewUnits`, `BuildNext`, `ORDER_ACTIVATE`, `CancelBuilding`), Regeln in `MatchState`:
- **Baubeginn** mit dem gewählten Platz: Befehl `BUILDING`, `build_time` = Baurunden. Die Felder der
  Baustelle zeigen im Boden-Layer auf den Bauenden (niemand fährt drauf, Klick wählt ihn aus).
  Anzeige: Kegel (`LRGCONES`/`SMLCONES`, nicht auf Wasser/Küste) und Band Bild 1 (Pfosten).
  Der Konstrukteur rückt **schräg** auf die Mitte, dreht sich dort eine Achtel-Drehung weiter (steht
  beim Bauen immer senkrecht oder waagerecht – passt zum Schatten), kein Fahrgeräusch. Dann wächst
  die **Betonplatte** in 4 Stufen auf (1/16 … ganz, Sound „scale“), beim Ingenieur sofort.
  Ausgewählt: Arbeitsgeräusch MASTR17, Ansage F284, Meldung „Beim Bau: Bergwerk. Runden: 5.“
- **Jeder eigene Rundenbeginn** (nach der Wirtschaft): Tempo ggf. senken, Rohstoff aus dem Fahrzeug
  abziehen (2/8/24), Baurunden um das Tempo herunter; ist `build_time` ≤ Tempo: fertig
  (`BUILD_DONE`). Meldung „Beginnen Sie Runde 7 / Ein neues Bergwerk ist in dieser Runde verfügbar“
  (Geschlecht aus `gender`), Ansage F215–F217 bzw. F206/F207, F1 springt hin. Ohne fertige Bauten
  steht nur „Beginnen Sie Runde N“.
- **Fertig:** Das Gebäude wird noch **nicht gezeichnet** – auf der Platte steht das **Schild**
  „Neues Bergwerk verfügbar“ (`SiteSign`, Label-Szene, grün pulsierend, MSDF-Schrift, nur eigenes
  Team). Angewählt: Ansage F166/F169, „Bau von Bergwerk beendet …“, Rahmen um die ganze Baustelle;
  auf jedem freien Nachbarfeld blinkt die **Markierung** `BLDMRK1–5` (über allem), Zeiger `ACTVTPTR`.
- **Herausfahren** (`exit_build` → Anzeige `Unit.leave_site` → `finish_exit`): der Konstrukteur dreht
  sich zu seinem Baustellenfeld nahe dem Ziel, rückt still dorthin, dreht sich zum Ziel und **fährt**
  den Schritt normal (Fahrgeräusch, Halt, Punkte; Zustand `EXITING`). Erst draußen verschwinden Band
  und Kegel, das Gebäude entsteht, **wächst** in 4 Stufen auf und gehört sofort zum Verbund.
- **STOP** während des Baus = Abbruch wie im Original: Bau und verbrauchter Rohstoff verloren,
  Band, Kegel, Platte weg, der Konstrukteur rückt zurück. Fortsetzen gibt es nur bei Fabriken (später).
- **Pfad des Ingenieurs** (`next_path`, Original `BuildNext`): Ziel gemerkt (`build_target`), Band
  auf dem aktuellen Feld, der Weg mit Fahrpfeilen. Nach jedem fertigen Feld fährt er von selbst
  weiter, wenn das Ziel noch nicht erreicht ist und der Rohstoff für den ganzen nächsten Bau reicht –
  über schon Gebautes **derselben Art** hinweg bis zum nächsten bebaubaren Feld. Sonst bleibt er mit
  dem Schild stehen. (Weiterfahren stößt bisher die Anzeige an – nur für den Spieler.)
- **Sofort aktiv** (`Construction.is_instant`): Straße, Wasserplattform, Verbinder, Brücke – ohne
  Schild und Herausfahren, der Ingenieur bleibt darauf stehen.
- Während des Baus hat der Bauende nur STOP und fährt nicht. Gespeichert: `build` (Gebäude, Tempo,
  Pfad, Baustelle, Runden, Pfadziel), Befehl.
- **2×2-Gebäude sitzen im Original bei Feld·64 + 63** (nicht + 64): Export mit `maxres.py unit-sheet
  … --large`, sonst stehen Stutzen und Platte 1 px versetzt zu den 1×1-Gebäuden.

## Boden-Ebenen: Straße, Wasserplattform, Verbinder, Brücke
- **Ebenen in `MatchState`:** `_air` (Flugzeuge), `_ground` (Fahrzeuge, Schiffe, Gebäude),
  `_connectors` (Verbinder), `_cover` (Wasserplattform oder Brücke), `_roads` (Straße, auch auf
  einer Plattform). Nur `_air` und `_ground` blockieren. Zeichenreihenfolge: Plattform/Brücke,
  Straße, Baustellen, Gebäude (z 0), Fahrzeuge/Schiffe (1), gehobene Brücke (2), Verbinder (3),
  Flugzeuge (4).
- **Kosten** (`Pathfinder.cell_cost`, Original `Access_IsAccessible` + `Paths_CalculateStep`):
  normal 4 Viertelpunkte, Straße und Brücke 2 (Landfahrzeuge), Landfahrzeuge mit Wasser im
  `land_type` (Ingenieur, Konstrukteur, Späher, Truppentransporter – nicht der Vermesser) auf Wasser
  **12**; schräg ×1,5. Fahrtempo der Anzeige: Straße doppelt, teures Wasser halb so schnell.
  Die A*-Schätzung rechnet „überall Straße“, sonst findet sie billigere Umwege nicht.
- **Wasserplattform:** das Feld wird Land – Landfahrzeuge fahren drauf, Schiffe nicht mehr, Gebäude
  dürfen darauf. Porträt `P_WATER`, Infofeld `WP.FLC`.
- **Straße:** halbe Kosten; Bild = kleine Betonplatte (auch im Original mit den bläulichen Flecken).
  Porträt `P_ROAD`, Infofeld `ROAD.FLC`.
- **Verbinder** (`CNCT_4W`): Nabe + Arme zu den Nachbarn, über Fahrzeugen gezeichnet, verbindet
  Gebäude zum Verbund. Alle Gebäude zeigen ihre **Stutzen** (Bilder ab `connector_frame` im eigenen
  Sprite-Blatt; 1×1: N, O, S, W; 2×2: je Seite zwei), `MatchState.connection_mask`. Porträt
  `P_CONNEC`, Infofeld `CROSS.FLC`.
- **Brücke** (`BRIDGE`, 5 Bilder, `sprite_cell` 80): für Landfahrzeuge Land zu halben Kosten, für
  Schiffe bleibt das Feld Wasser. Fährt ein Schiff darauf, **hebt** sie sich erst (Bild für Bild,
  das Schiff wartet), liegt dann über ihm, und **senkt** sich, wenn es weg ist (`before_step`,
  Original ORDER_STATE_ELEVATE/LOWER). Steht beim Laden ein Schiff darunter, ist sie gleich oben.
  Fahrzeug darauf und Schiff darunter blockieren sich gegenseitig. Porträt `P_BRIDGE`, `BRIDGE.FLC`.
- **Anwählen:** Straße/Plattform/Verbinder sind Fahrziel, keine Auswahl. Nur der Auswahl-Klick auf
  ein Feld, auf dem sonst nichts steht, wählt sie: Verbinder vor Plattform vor Straße (für die
  spätere Selbstzerstörung). Durchklicken eines Stapels überspringt sie.

## Transfer (Rohstoff, Treibstoff, Gold)
Wie im Original (`GameManager_TransferCargo`, `TransferMenu`, `UnitInfo::ProcessTransfer`), Regeln
in `MatchState` (`can_transfer`, `is_transfer_target`, `transfer_amounts`, `transfer`):
- **„x-fer“ (de: TRSFER.)** im Einheitenmenü bei eigenen Einheiten mit Ladung Rohstoff/Treibstoff/
  Gold (nicht beim Räumen). Schaltet den Transfer-Modus der Anzeige ein, noch einmal = aus.
- **Ziel:** eigene Einheit mit derselben Ladungsart, die nicht räumt – oder (Fahrzeug an Gebäude)
  ein Gebäude, in dessen Verbund ein Lager dieser Art steht. Es muss daneben stehen (auch schräg),
  bei einem Gebäude als Quelle reicht neben irgendeinem Gebäude ihres Verbunds. Über einem
  gültigen Ziel zeigt der Zeiger `FRND_XFR`.
- **Bedienung:** Ziel mit dem Befehls-Klick (Steuerungs-Preset); jeder Befehls-Klick beendet den
  Modus. Esc und das Auswählen einer anderen Einheit beenden ihn immer. Nach „End Turn“ gesperrt.
- **Mengen:** Gebäude rechnen mit ihrem Verbund (alle Lager dieser Art), außer beide gehören zum
  selben Verbund. Voreingestellt: min(Platz im Ziel, Vorrat der Quelle). Unter 0 holt man vom Ziel
  zurück (Pfeil dreht sich), höchstens min(Platz der Quelle, Vorrat des Ziels).
- **Dialog** `scenes/transfer_dialog/` (Grafiken ×4,5: `XFERPIC`, `SMBR*`, `XFR*`): links was die
  Quelle danach hat, Mitte die Menge, rechts was das Ziel danach hat; der Balken zeigt, wie voll
  das Ziel danach ist (Klick/Ziehen setzt die Menge). Pfeiltasten und Mausrad ±1 (die Karte
  dahinter zoomt nicht), Enter = Fertig, Esc =
  Abbruch. Bilder der Einheiten aus ihrem Sprite (`Unit.icon()`, zugeschnitten, mit Teamfarbe).
  „?“ ohne Funktion, bis es eine Hilfe gibt.
- **Ausführen:** sofort, ohne Kosten; aus den Lagern eines Verbunds nacheinander entnommen bzw.
  eingelagert, bis sie voll sind. Meldung „Gesamte Rohstoffe transferiert: 12“ (Treibstoff/Gold)
  und Ansage F224.

## HUD

- Karte bildschirmfüllend, darüber ein fester **Steinrahmen** (`rahmen_4k.png`).
- Kamera kennt den Innenbereich des Rahmens (`MapArea`, Offsets 91 / 91 / −52 / −64).
- Panels schweben im Rahmen, jedes als eigene Szene.

### Obere Leiste
- Freigestellte Leiste (Rundenende, Runde, Timer) – fährt beim Spielstart herein (Tween).
- **Rohstoffleisten links** (Rohstoff, Treibstoff, Gold; eigene Erfindung, das Original hat sie
  nicht): ist ein eigenes Gebäude gewählt, zeigen sie seinen Verbund, sonst alle eigenen Verbünde
  zusammen – Vorrat / Lagergröße, grün/rot die Änderung im nächsten Zug (`Economy.summary`).
- **Tooltips** im ganzen Spiel: Schrift 30, Rahmen wie die Popup-Menüs (`main_theme.tres`).

### Minimap (unten links)
- Eigene Szene `hud/minimap/minimap.tscn` in `HudBottom`. Rahmen + Tasten aus Blender:
  `minimap_up.png` / `minimap_down.png` (alle Tasten oben/gedrückt, gleich groß), jede Taste
  zeigt per AtlasTexture ihren Ausschnitt.
- **Schild „Karte“** ist ein Taster: Klick oder Taste **M** fährt die Minimap nach unten weg bzw.
  wieder hoch; eingefahren schaut nur das Schild heraus.
- Kartenansicht (`minimap_view.gd`): Geländebild, eigene Einheiten als Punkte in Teamfarbe
  (Größe = Grundfläche), weißer Rahmen = Kameraausschnitt. Klick/Ziehen springt mit der Kamera dorthin.
- **Zoom-Taste:** halber Kartenausschnitt um die Kamera, doppelt so groß.
- Gegnerische Einheiten erst, wenn es Sichtweite gibt (nur wenn gerade gesehen).
- **Kartenoptionen** (10 Toggle-Tasten) laufen über den Autoload `MapOptions`: Tastatur (G, R)
  und Knöpfe zeigen immer denselben Zustand. Bisher mit Wirkung: Survey, Grid, Zoom.

### Kartenoptionen (Tasten an der Minimap)
- 10 Tasten mit **Symbolen statt Text**: links Survey, Hits, Scan, Status, Ammo;
  rechts Grid, Colors, Range, Names, Zoom (Minimap vergrößern).
- Zwei Zustände: **aus** = dunkel eingeprägt, **an** = grün (wie die grüne Schrift im Original).
- SVGs in `hud/minimap/icons/<name>_off.svg` / `_on.svg`, erzeugt mit `tools/make_map_icons.py`
  (Motive, Farben, Größe zentral im Script).

### Rohstoffe (oben links)
- Drei Rohstoffe: Rohstoffe, Treibstoff, Gold.
- Pro Rohstoff: **Balken** (Lager / Kapazität) + **Vorschau** nach dieser Runde
  (heller Teil = Zuwachs, roter Teil = Verbrauch) + **Zahl** mit Netto (+8 grün / −4 rot).
- Tooltip mit Lager, Kapazität, Förderung, Verbrauch, Netto.
- ⭐ **Anzeige folgt dem gewählten Komplex:** Klick auf ein Gebäude zeigt die Werte
  seines Komplexes (verbundene Gebäude). Ohne Auswahl: Summe aller Komplexe,
  im Tooltip aufgeschlüsselt.
- Grafiken aus MAX.RES: `BARRAW`, `BARFUEL`, `BARGOLD`, von Rene gekürzt (passen bei 100 % in die
  Mulde). **Kein `TextureProgressBar`** – der schneidet ab; die Leiste wird durch ein Fenster
  (`BarWindow`, `clip_contents`) **geschoben**, so wandert das ausgefranste Ende mit dem Wert.
- Rohstoff-Symbole (Träger, Fässer, Gold) vorerst Platzhalter. Später in Blender nachbauen –
  Vorlage: `ALLOCFRM` aus MAX.RES (freigestellte Versionen in `grafiken/freigestellt/`).

## Einheiten

- **Drei Ebenen**, sauber getrennt:
  1. **Bauplan** `UnitData` – Werte des Typs, gleich für alle, zur Laufzeit **nie verändert**.
  2. **Teamwerte** `TeamUnits` (`match_state.teams[team]`) – Bauplan + Boni aus Gold-Upgrades,
	 Forschung und Clan. Neue Boni gelten für neu gebaute Einheiten.
  3. **Einzelne Einheit** `UnitState` – aktueller Zustand: Schaden, Munition,
	 Bewegungspunkte, Position. Angezeigt vom Node `Unit` (Sprite, Fahrt, Sounds).
- **Bausteine statt Vererbung:** `UnitData` hat `movement: MovementData` und
  `weapon: WeaponData` – `null`, wenn die Einheit es nicht kann. Weitere Bausteine
  (Bauen, Lager, Produktion …) kommen dazu, wenn die erste Einheit sie braucht.
- Bewegungs-**Code** gibt es nur einmal für alle; er liest die **Werte** der Einheit.
- **Werte:** `data/units.json` ist die einzige Quelle und wird von Hand gepflegt.
  Ursprung: Original-Tabelle ATTRIBS aus MAX.RES (einmalig umgewandelt mit
  `tools/attribs2json.py`). Was ATTRIBS nicht kennt (Größe, Untergrund, Fähigkeiten,
  Baulisten), wird beim Einbau der jeweiligen Einheit ergänzt.
- Autoload `UnitDatabase` liest die JSON beim Start und meldet Fehler mit Einheit und Feld.
- Untergrund: `terrain` = Art (`land`, `water`, `amphibious`, `air`) und **`surfaces`** = befahrbares
  Gelände wie im Original (`land_type`, aus den Port-Daten `SC_UNITS`): z. B. Panzer, Sturmgeschütz,
  LKWs nur `land` (**nicht auf die Küste**), Infanterie `land, coast`, Ingenieur, Konstrukteur,
  Vermesser, Späher, Truppentransporter `land, coast, water`, Kriegsschiffe nur `water`,
  Seetransporter/Frachter `coast, water`. Berge nur für Flugzeuge.
- Amphibische Einheiten wechseln die Grafik nur zwischen Land (inkl. Küste) und Wasser.
- **Sprites:** `assets/units/sprites/<id>.png` – Raster aus 64-px-Zellen, 8 Richtungen pro
  Zeile (im Uhrzeigersinn ab Norden), Zeile 2 = auf dem Wasser (nur amphibische Einheiten).
  Erzeugt mit `tools/maxres.py unit-sheet` (Karten-Palette).
- **Teamfarben:** Das Original nutzt Palettenplätze 32–39 als Teamfarbe. Dazu gibt es eine
  Maske `<id>_team.png`; der Shader `team_color.gdshader` färbt damit in der Spielerfarbe.
- **Wegsuche** `Pathfinder` (erbt von `AStarGrid2D`, überschreibt `_compute_cost`): sperrt pro
  Suche die Felder, die diese Einheit nicht befahren darf (Gelände, andere Einheiten).
- Angefangene Wege bleiben gespeichert und werden zu Beginn der nächsten Runde weitergefahren.
- **Weg-Anzeige wie im Original:** nur der festgelegte Rest-Weg, nur bei ausgewählter Einheit,
  keine Vorschau unter der Maus. Pro Feld ein Dreieck in Fahrtrichtung: **grün** = hier endet
  eine Runde (bzw. das Ziel), sonst **blau**. Rechtsklick fährt sofort los.
- **Surveyor ausgewählt → Rohstoffe automatisch sichtbar** (ohne R); beim Abwählen gilt wieder R.
- `survey` in units.json: Umkreis, den die Einheit beim Fahren erkundet (Surveyor: 1 = 3×3).
- Offen: Schatten (`S_<name>` in MAX.RES, anderes Format), Einheiten-Infofeld im HUD,
  Gestaltung der oberen Leiste im M.A.X.-Look.
- **Sounds:** in units.json pro Einheit `"sounds": {"drive": {"file": "survy5.wav", "volume": 40}, …}`,
  übernommen aus SOUNDVOL + MAX.RES mit `tools/soundvol2json.py`; `default_sounds` = GEN-Werte.
  Endnummer im Original = Art: 1/2 Stand, 5/6 Fahren, 7/8 Halt (Land/Wasser), 9 Verwandeln,
  10 Bauen, 13 Turm, 14 Schuss, 15 Treffer, 16 Explosion, 17/18 Strom an/aus, 19/20 Landen/Starten.
  Lautstärke 0–100 (`linear_to_db(volume / 100)`), die WAVs sind nicht angeglichen.
  WAVs liegen in `assets/units/sounds/` (Kleinbuchstaben); Fahr-/Stand-Sounds haben eingebaute
  Schleifenpunkte, die Godot beim Import übernimmt.
- **Wann:** Stand-Motor nur bei ausgewählter Einheit; Fahrgeräusch bei allen fahrenden Einheiten,
  danach Halt-Sound. Wasser-Variante auf reinem Wasser.
- **Modern statt Original:** Im Original ist jede Einheit auf der ganzen Karte gleich laut.
  Bei uns: Stereo-Richtung und leiser mit Entfernung zur Bildmitte (`max_distance` 3000 px,
  `attenuation` 0,6 an Engine/Effect in unit.tscn) – kein Klangbrei bei vielen Einheiten.
- **Animation im Infofeld:** Original-FLC (Godot kann FLC nicht lesen) mit `tools/flc2strip.py`
  per ffmpeg in einen Bildstreifen umwandeln (`assets/units/animations/`), in units.json
  `"animation": {"file": "surveyor.png", "frame_ms": 71}`. Das letzte FLC-Bild ist ein „Ring-Bild“
  (= Bild 1) und wird weggelassen. Bisher Surveyor, Mining-Station (`MSTRSTAT.FLC`), Generator (`SPWR_ISO.FLC`) und
  großes Kraftwerk (`PWRGEN.FLC` – Achtung, der Name täuscht; alle drei nur ein Bild); alle 71 FLC
  lassen sich mit `--out-dir` umwandeln.
- **Sprite-Blatt von Fahrzeugen:** je Zeile 8 Richtungen, die Bedeutung der Zeilen steht in
  `sprite_rows` (Standard `["body", "water"]`). Tank: `["body", "turret", "turret_fire"]` –
  der Turm ist ein eigener Sprite mit eigener Richtung (`turret_facing`, beim Fahren nach vorn).
  Assault Gun: `["body", "fire"]`, kein Turm. `sprite_cell` 128, weil Mündungsfeuer übersteht.
- **Turm-Verschiebung** je Fahrzeug-Richtung (`turret_offsets`, 8 × [x, y] Pixel) aus den
  Original-Datensätzen `D_TANK`, `D_BATTLS`, `D_SP_FLK` in MAX.RES. Diese `D_…`-Einträge sagen
  auch, welche Bilder Fahrzeug/Turm/Schuss sind (FrameInfo im Port).
- **Bomber** (`BOMBER`, Zeilen body/fire, FLC `BOMBER03`), **Kanonenboot** (`BATTLSHP`, Turm wie
  Tank, FLC `HG1` – bestätigt), **Mobile Flak** (`SP_FLAK`, Turm, zwei Schuss-Zeilen,
  FLC `MAA`). `attack14.wav` und `gunbt14.wav` fehlen im Original-Ordner → Standard-Schusssound.
- **Ebenen pro Feld:** Boden (Land, Wasser, Gebäude) und Luft blockieren – Flugzeuge nur
  Flugzeuge (`MatchState.blocker`, `units_at`); dazu die Boden-Ebenen (siehe oben). Klick wählt
  zuerst das Flugzeug, der nächste die Einheit darunter. Der Befehls-Klick greift den ersten
  Gegner im Stapel an, den die Auswahl treffen darf.
  Flugzeuge werden über allem gezeichnet, ihr Schatten fällt versetzt auf den Boden.
  Später: Landen auf Landeplatz/Hangar (gelandet = Landziel); Treibstoff nutzt M.A.X. 1 nicht.
- **Schweben und Schaukeln** im Stand wie im Original (`UnitInfo::ShakeAir` / `ShakeWater`):
  Flugzeuge wandern in 8 Abschnitten je bis 2 Pixel in eine Richtung und zurück, der Schatten
  spiegelbildlich (wirkt wie Höhe); Schiffe auf reinem Wasser langsam 1 Pixel, Schatten bleibt.
  Takt 0,06 s, zufälliger Start je Einheit, beim Fahren aus. Das Original schaltet es mit der
  Einstellung „Effekte“ ab – kommt bei uns, wenn es mehr Effekte gibt.
- Fahrzeuge ohne eigene Sounds nehmen die Standard-Sounds (`default_sounds`, z. B. tanka_*).
- Infofeld-Animationen: Tank `TANK03.FLC`, Assault Gun `E_ART2.FLC`.
- **Konstrukteur** (`CONSTRCT`) und **Ingenieur** (`ENGINEER`, de: Pionier-Fahrzeug): amphibisch
  (Wasser-Bilder und -Sounds im Original). Blatt: Konstrukteur `["body", "water", "build" ×3]`
  (Bau-Animation: Richtung + 16, dann +8 reihum), Ingenieur `["body", "water", "build",
  "build_water"]`. Laden Rohstoff (60 / 40) – Transfer geht schon, Bauen kommt mit dem Baumenü.
- **Status über dem Bild** wie im Original (nur der Status, der Name steht schon in der
  Namensleiste): FÄHRT, WARTEND (auch bei „Fertig“ – wartet auf die nächste Aktion), WACHE,
  VERMESSEN (Auto), IN BETRIEB / AUS (Gebäude). BUILDING, DISABLED … kommen mit den Fähigkeiten.
  Die Play/Pause-Knöpfe des Originals fürs Bild lassen wir weg.
- **Gebäude-Zeilen** (nur eigene, Original `GameManager_DrawInfoDisplayType2`):
  Kraftwerk 2 ENERGIE (selbst) · 3 GESAMT (Erzeugung im Verbund, laufend/alle) · 4 VERBR.
  (Verbrauch im Verbund); Verbraucher ohne Lager 2 VERBR. · 3 GESAMT. Gebäude mit Lager
  (Bergwerk, Lager, Tank, Tresor) zeigen unter LADNG in Zeile 3 GESAMT = Vorrat dieser Sorte
  im ganzen Verbund. Ein Bergwerk hat ein Lager (25) und zeigt darum keine Stromzeilen.
  Zahlenspalte 140 px breit (passt „100/200“), Bezeichnungen 140 px.
- **ⓘ vor dem Namen** in der Namensleiste (eigene kleine Szene `info_button.tscn`, nur bei Auswahl)
  öffnet den **Einheit-Status** (Original `UnitStatsMenu` auf dem Rechtsklick, Hintergrund `STATS`
  ×4,5, „?“ übermalt, `scenes/unit_stats/`): links oben **immer das Porträt**, links unten die
  Werte-Tafel (`BuildStats`), rechts Name und Beschreibung. Die Tafel zeigt wie im Original die
  **Höchstwerte** (Schüsse pro Runde, volle Treffer), die aktuellen stehen im Infofeld. Auch für
  gegnerische Einheiten. Später: leere Symbole für fehlende Upgrades alter MK-Versionen.
- `fuel` ist übernommen, aber noch ungenutzt (prüfen, ob das Original ihn verwendet).
- Steuerung: siehe Steuerungs-Presets. Runden: Knopf „End Turn“ in der oberen Leiste.
- **Bewegungskosten:** gerade 1, diagonal 1,5; Straße/Brücke halbiert (0,5 / 0,75), Wasser für
  amphibische Landfahrzeuge dreifach (3 / 4,5).
  Intern in **Viertelpunkten** gerechnet (gerade 4, diagonal 6, Straße 2 / 3, Wasser 12 / 18),
  damit alles ganze Zahlen bleiben – angezeigt werden normale Punkte („3,5 / 7“).
  **Ausnahme Lufteinheiten:** jedes Feld kostet 1, auch diagonal; Straßen spielen keine Rolle.
  (Im Original zahlen sie die echte Luftlinie – schräg ≈ 1,4. Offen, ob wir das übernehmen.)
- **Flugzeuge fliegen gerade** (wie Original `AirPath`): keine Wegsuche, sondern die Felder
  entlang der Linie zum Ziel, schräge und gerade Schritte gleichmäßig verteilt – auch beim
  Anflug zum Angriff (bis zum ersten Feld im Reichweitenkreis). Bei gleichen Kosten pro Feld
  fände die Suche sonst beliebige gleich teure Wege mit Knick. Steht ein anderes Flugzeug auf
  der Linie, wird doch gesucht (`Pathfinder._air_line`).
  Die Regeln bleiben im Raster (belegte Felder, Kosten, Reaktionsfeuer), nur die **Anzeige**
  folgt der echten Linie: `UnitState.flight_from/flight_to` merken sie (auch im Spielstand),
  das Flugzeug gleitet von Linienpunkt zu Linienpunkt mit **einer** Blickrichtung, die Pfeile
  liegen auf der Linie und zeigen alle genau in Flugrichtung (Original `AirPath::Draw`). Endet
  die Runde unterwegs, wartet es auf seinem Linienpunkt; am Ziel steht es in der Feldmitte.
- **Restpunkte (Änderung zum Original):** Reicht der Rest nicht für den nächsten Schritt,
  ist dieser Schritt nicht möglich – die Punkte bleiben aber erhalten (im Original wurden
  sie abgezogen). Beispiel: mit 1 Punkt noch gerade ziehen, aber nicht mehr diagonal.
  Zu Rundenbeginn werden die Punkte wieder auf das Maximum gesetzt (kein Ansparen).

## Neue Einheit einbauen – Checkliste

Grundsatz: **vollständig, soweit wir es schon darstellen können.** Was die Einheit im Original hat
und unser Spiel schon kann, kommt sofort mit; was ein noch fehlendes System braucht (Bauen,
Landen, Wirtschaft …), wartet darauf. Danach prüfen mit:

	python3 tools/check_units.py            (alle eingebauten; mit einer ID nur diese, --all = Fortschritt)

1. **Sprite** aus MAX.RES: `maxres.py unit-sheet MAX.RES <RES_NAME> assets/units/sprites/<id>.png
   --cell 128 --shadow S_<…>` → Bild, Teamfarben-Maske `_team`, Schatten `_shadow`, ggf. Leucht-
   farben `_cycle`. `sprite_cell`, wenn Bilder über 64 px hinausragen. **2×2-Gebäude mit `--large`.**
   Gebäude mit allen Bildern exportieren – nach den eigentlichen kommen die Verbindungsstücke,
   deren erstes Bild als `connector_frame` in units.json. Geländearten (`surfaces`), Flags und
   Porträt stehen in den Port-Daten `SC_UNITS` (PATCHES.RES, XOR-verschlüsselt).
2. **Blattaufbau** aus dem Original-Datensatz `D_<…>` (FrameInfo): `sprite_rows` (body, water,
   turret, turret_fire, fire, work …) und bei Türmen `turret_offsets` (8 × [x, y]).
3. **Infofeld:** FLC mit `flc2strip.py` → `assets/units/animations/<id>.png`, in units.json `animation`;
   Porträt `P_…` (`portrait`) und Beschreibung (`description`).
4. **Sounds:** jede Art aus units.json (SOUNDVOL) als Datei nach `assets/units/sounds/` kopieren und
   prüfen, dass der Code sie abspielt (Stand, Fahren, Halt, Schuss, Treffer, Explosion, Arbeit,
   an/aus …). Fehlt eine Datei schon im Original, springt bei Fahrzeugen der Standard-Sound ein.
5. **Name** in en/de/fr (Originaltexte), `res_name` für `/spawn`.
6. **Fähigkeiten und Befehle:** Bausteine/Flags in units.json (`weapon.targets`, `survey`,
   `clears_rubble` …), Befehle im Einheitenmenü, Status im Infofeld, Ansagen beim Anwählen.
7. Testen (Konsole `/spawn`), `check_units.py` ohne offene Punkte – oder bewusst offene notieren.

**Nie ausgeliefert:** `mstat17.wav` (Mining-Station an/Betrieb), `attack14.wav` (Bomber-Schuss),
`gunbt14.wav` (Kanonenboot-Schuss) stehen in MAX.RES/SOUNDVOL, fehlen aber schon auf der Original-CD
(dort als `.spw`). Wie im Original springt dann der Standard-Sound der Art ein – für jede Einheit,
auch Gebäude (Port: units.cpp). Bomber `land`/`take_off` kommen mit dem Landen.
Gebäude spielen beim An-/Ausschalten `power_on`/`power_off`, ausgewählt und an ihr Betriebs-
geräusch `building`.

## Partiestart: Landeplatz wählen

- Während der Wahl ist vom HUD **nur der Rahmen** zu sehen (`GameHUD.hide_controls`), der Hinweis
  „Landeplatz wählen“ steht groß oben in der Mitte. Kein Spielmenü – Speichern wäre hier nicht
  sinnvoll; **Esc geht zurück** (später zum Einkauf/Upgrade vor der Partie, vorerst Hauptmenü).
- Nach dem Kameraflug fahren die Leiste von oben und die Anzeigen von unten herein
  (`slide_in_controls`, 0,5 s, unten leicht versetzt), danach erst Menü und Konsole.

- Partie beginnt mit der ganzen Karte (herausgezoomt), Namensleiste zeigt „Landeplatz wählen“.
- Rahmen in Größe der Mining-Station unter der Maus: **grün** = gültig, **rot** = ungültig.
  Gültig wie im Original: 4×4-Block (Station + 1 Feld Rand) komplett **reines Land** (keine Küste),
  nicht am Kartenrand. Klick auf grün = sofort landen, ohne Nachfrage.
- Danach: Mining-Station (2×2) + Generator (1×1, erstes freie Feld im Ring wie im Original)
  + vorerst je ein Surveyor, Konstrukteur und Ingenieur (bis es den Einkauf gibt; die Vorgabe des
  Ports steht verschlüsselt in PATCHES.RES). Computer-Gegner landet automatisch,
  zufällig, mind. 16 Felder entfernt. **Dann** werden die Rohstoffe verteilt, Kamera fliegt hin.
- Computer-Gegner: unter vielen gültigen Plätzen der am weitesten entfernte (mind. 16 Felder).
- Gebäude = Einheiten ohne `movement`; `size` 2 belegt vier Felder.
- **Bilder der Gebäude:** Mining-Station 8 Clans × (aus/an) → `frames_per_clan` 2 in units.json;
  Generator aus/an. „Arbeiten“ = an-Bild, dessen Leuchtpunkte (Palette 9–30) wie im Original
  rotieren (Shader `team_color.gdshader`, Farben aus `assets/units/game_palette.png` = FRAMEPIC,
  denn die Kartenpaletten enthalten dort nur Magenta-Platzhalter).
- **Schatten** (`S_<name>`, nur Silhouetten) als `<id>_shadow.png`, halbtransparent unter der Einheit.
- **Betonplatten** unter Gebäuden (`"slab": "large"/"small"`), Variante zufällig, fest je Feld.
- Export: `maxres.py unit-sheet MAX.RES MININGST mining_station.png --cell 128 --large --shadow S_MINING`
  (erzeugt zusätzlich `_team`, `_cycle`, `_shadow`; Bilder 16–23 = Verbindungsstücke). Große Platte
  ebenso mit `--large`. Die Platte wächst beim Bauen auf und bleibt fest je Feld (gleiches Muster).

## Spielmenü, Pause, Speichern/Laden

- **Pause:** Pause-Taste oben = Schalter (zeigt den Zustand), Weiter = Taster (hebt die Pause auf).
  Das Spiel steht, solange Pause gedrückt **oder** das Spielmenü offen ist (`get_tree().paused`);
  dann ist auch die Pause-Taste eingedrückt. Nach dem Menü gilt wieder, was der Spieler gewählt hatte.
  HUD, Menü und Dialog laufen mit `process_mode = Always` weiter.
- **Spielmenü** (`scenes/game_menu/`, Hintergrund PREFSPIC): Fortsetzen, Speichern, Laden,
  Einstellungen, Hauptmenü, Spiel verlassen. Öffnen/Schließen mit der Menü-Taste oder **Esc**.
- **Speichern/Laden-Dialog** (`scenes/save_load/`, Original LOADPIC + SAVELOAD.FLC): zwei Modi,
  10 Plätze pro Seite, ▲▼ blättern, Platz 10 = Autosave (beim Speichern gesperrt). Gebaut in
  Original-Positionen (640 × 480) × Faktor = Breite von loadpic.png / 640 (zurzeit **450 %**,
  `maxres.py export --scale 4.5`; Gehirn-Animation als Raster 10 × 3, ein Streifen wäre breiter als
  Godots 16384 px); Schrift in echter Größe. Im grünen Feld der **Zeitpunkt der letzten
  Speicherung**, immer „2026-10-29 23:28“ (groß nach klein). Speichern und Laden sitzen am selben
  Platz rechts, „?“ entfällt. Auch im Hauptmenü („Spiel laden“).
- **Speichern/Laden** (Autoload `SaveGames`, `user://saves/saveN.json`, `VERSION` 1):
  `{"header": {Beschreibung, Typ, Runde, Karte, Zeit, Version}, "game": {"match": …, "view": …}}`.
  - `match` = `MatchState.to_dict()`: Config, Runde, Phase, wer am Zug ist, Landeplätze, Zufall
	(Schrott-Würfel als Text), Rohstoffe + „erkundet“ (Base64), Teams (Boni, MK, Nummern),
	Einheiten (alle Zustandsfelder, Befehl als Name), Schrott.
  - `view` = Kamera, Zoom, ausgewählte Einheit.
  - Einheiten haben eine feste Nummer `uid` – Verweise (Angriffsziel) werden darüber gespeichert.
  - **Laden:** `Game.pending_load` setzen und die Spielwelt neu starten; sie verbindet zuerst die
	Anzeige und ruft dann `MatchState.load_state()` – Einheiten und Schrott entstehen über dieselben
	Signale wie im Spiel. Keine Landung, Leiste sofort da. Getestet: geladener Zustand ist
	zeichengenau gleich dem gespeicherten.
  - Grenze: die Werte einer Einheit kommen beim Laden aus den heutigen Teamwerten – genügt, solange
	es keine nachträglichen Upgrades gibt (dann den Bauplan-Stand mitspeichern).
- **Autosave** (wie Original, Einstellung „Auto Save“): zu Beginn jedes eigenen Zuges still auf
  Platz 10, Beschreibung im Originaltext („Auto. Runde 5“). Erster Zug: nach dem Kameraflug zum
  Landeplatz. Direkt nach dem Laden nicht. Platz 10 ist im Speicherdialog gesperrt.
- **Spiel verlassen** (Hauptmenü / Spiel verlassen im Spielmenü): fragt wie das Original
  „Das Spiel beenden?“ (`ConfirmDialog`, Rahmen HELPFRAM, Knöpfe Abbruch/OK, Esc/Enter).
  **Änderung zum Original:** wurde in der letzten Minute von Hand gespeichert, ohne Nachfrage
  (das Autosave zählt nicht – es kann einen ganzen Zug alt sein).
- **Aufgeben** kommt mit den Sieg-/Niederlage-Bedingungen.

## Bedienung: Mauszeiger und Einheitenmenü

- **Zeiger zeigt, was der Klick tun würde** (Autoload `Cursors`). Originalgrafiken aus MAX.RES
  (`assets/ui/cursors/`), ×3 vergrößert wie die Hand. Jeder Zeiger liegt auf einer Godot-
  Zeigerform; über der Karte wird die Standardform umgeschaltet, über dem HUD bleibt die Hand.
  Bisher: `UNIT_GO` (erreichbar), `UNIT_NGO` (nicht erreichbar). Vorbereitet: Angriff,
  Angriff außer Reichweite, Auswahl. Weitere (reparieren, tanken, laden …) mit den Fähigkeiten.
- **Steuerungs-Presets** (`ControlScheme`, `resources/controls/modern.tres` und `original.tres`,
  Einstellung `control_preset`, im Menü „Steuerung wie im Original (M.A.X.)“): die Klick-Logik
  (`UnitLayer._command_click` / `_select_click`) kennt nur **Absichten** – Befehl (was der Zeiger
  zeigt: fahren, angreifen, Transfer, Bauplatz, Hinausfahren), Auswahl, Menü. Das Preset sagt,
  welche Taste was ist: **Modern** links Auswahl, rechts Befehl, rechts auf eigene Einheit = Menü,
  Klick ins Leere wählt ab. **Original** links Befehl, rechts Auswahl, rechts auf die gewählte =
  Menü, rechts ins Leere beendet nur Ziel-Modi, Befehls-Klick ohne Befehl wählt aus (Hand-Zeiger).
  Kontextregeln bleiben im Code. Später: Dialog „Steuerung“ mit Tastenbelegung (InputMap).
- **Einheitenmenü** (`hud/unit_menu/`): Knöpfe rechts neben der Einheit, Grafik `UNTBTN_U/_D`,
  Text aus der Übersetzung (Großbuchstaben). Esc oder Klick daneben schließt.
- **Befehle** (`UnitActions`) ergeben sich aus Bausteinen und Zustand, ausgeführt über
  `MatchState.perform()`: BUILD, ALLOCATE (Bergwerk, ganz oben), XFER, AUTO (survey), CLEAR, STOP
  (auch Bau abbrechen), SENTRY, DONE, STOP/START (nur Strom-Gebäude). Daueraufträge stehen in `UnitState.order`;
  ein Fahrbefehl von Hand beendet sie. SENTRY/DONE haben noch keine Wirkung außer dem Zustand
  (Wache reagiert später auf Gegner, „fertig“ für ein künftiges „nächste Einheit“).
- Tastenkürzel fürs Menü fehlen noch: A/S/D sind schon die Kamera (WASD).
- **Auto-Vermessung:** Spirale linksherum um den Startpunkt (hoch, links, runter, rechts),
  Bahnabstand = Vermessungsbreite (3). Schon vermessene oder unbetretbare Spiralpunkte werden
  übersprungen, A* fährt um Hindernisse. Gefahren wird **beim Rundenende** mit den Restpunkten,
  alle Auto-Einheiten gleichzeitig – so hat der Surveyor in der neuen Runde volle Punkte zum
  Ausweichen. Ist die Spirale größer als die Karte, endet der Auftrag.

## Kampf (Grundlagen)

Regeln wie im Original (klei1984/max), **kein Zufall**, alles in `MatchState`:
- **Schaden** = Angriff − Panzerung, mindestens 1 (Tank→Assault Gun 12, umgekehrt 8).
- **Reichweite** ist ein Kreis: dx² + dy² ≤ Reichweite² (Felder).
- **Schuss kostet Bewegung** (ohne „Bewegen und Schießen“): Grundtempo ÷ Schüsse, ganzzahlig
  auf die Schüsse verteilt (Tank 3 Punkte, Assault Gun 6). Nicht unter 0.
- **Bewegung kostet Schüsse:** nach jedem Schritt Schüsse = abrunden(Schüsse_max × Rest ÷
  Grundtempo), nie mehr als vorher. Deshalb ist ein 3. Schuss (Upgrade) so wertvoll.
- **Munition:** −1 pro Schuss; Rundenbeginn: Schüsse = min(Schüsse_max, Munition).
- **Angriff außer Reichweite** (wie Original): hinfahren bis in Reichweite, danach feuern, wenn
  noch ein Schuss da ist – sonst zu Beginn der nächsten Runde (`attack_target`). Ziel der Fahrt
  ist das **billigste** Feld im Reichweitenkreis (Dijkstra, `Pathfinder.find_path_into_range`),
  bei Gleichstand das vom Ziel am weitesten entfernte – nicht das erste Feld auf dem A*-Weg,
  denn schräg angefahren käme die Einheit sonst näher heran als nötig.
- **Angriffsmodus** (`attack_target`) bleibt, bis das Ziel weg oder die Munition aus ist oder ein
  anderer Befehl kommt (fahren, STOP, Wache). Automatisch (nach der Anfahrt, zu Rundenbeginn)
  feuert die Einheit **alle** möglichen Schüsse; ein Rechtsklick in Reichweite = ein Schuss.
  Ziel außer Reichweite zu Rundenbeginn → wieder heranfahren. Status im Infofeld: ANGRIFF.
  Mehrere Schüsse kommen **nacheinander** wie im Original: der nächste erst, wenn die Explosion
  des vorigen abgespielt ist, plus kurze Pause (`SHOT_PAUSE`). So lange nimmt die Einheit keine
  Befehle an.
- **Zielarten** (wie Original, `Access_GetValidAttackTargetTypes`): jede Waffe hat `targets` in
  units.json – "land", "sea", "air", "building". Boden-Waffen (Tank, Assault Gun, Schiffe,
  Bomber, Türme …) treffen Land/See/Gebäude, Flak (mobil/Turm), Jäger und Escort nur Luft,
  Alien-Flugzeug alles, Minen Land/See. Zielart einer Einheit: `UnitData.target_class()`
  (Brücke, Wasserplattform, Seemine zählen als Land). Sonderregeln: das U-Boot greifen nur
  Bomber, U-Boot, Korvette, Alien-Flugzeug, Seemine an; U-Boot und Korvette schießen nur auf
  Ziele auf Wasser/Küste. Später: gelandete Flugzeuge zählen als Land.
- **Gegenfeuer** (rundenbasiert wie im Original, `UnitsManager_CheckReaction`): nach jedem Schritt
  einer Einheit und nach jedem gezielten Schuss feuern alle Gegner, die sie treffen dürfen,
  in Reichweite haben und noch Schüsse haben, **je einen Schuss**, nacheinander
  (`MatchState.reactors`, `UnitLayer._react_to`). Der Auslöser wartet. Gegenfeuer-Schüsse
  lösen kein weiteres Gegenfeuer aus (keine Kette – ob das Original eine Kette bildet, ist
  aus dem Code nicht eindeutig; bei Bedarf ändern). Wache spielt im Rundenmodus dafür keine
  Rolle (alle reagieren), sie zählt erst im gleichzeitigen Modus.
- **Bei Feindkontakt anhalten** (Einstellung, Original `enemy_halt`): kommt beim Fahren ein neuer
  Gegner in die Sichtweite (`scan`) und einer könnte den anderen treffen, hält die Einheit an
  (Signal `enemy_spotted`). Das Ziel des Angriffsbefehls zählt nicht. Ohne Nebel des Krieges
  heißt „entdeckt“ = in Sichtweite gekommen. Später: Meldung/Sprachausgabe für den Spieler.
- Für die KI später: abwägen statt stur anhalten – wehren, angreifen oder fliehen.
- Wird ein Fahrzeug mitten in der Fahrt zerstört, löscht sich sein Node erst nach drive()
  (`Unit.dispose`), sonst liefe drive() auf einem gelöschten Objekt weiter.
- **Schrott** (Original `UnitsManager_BuildClearing`): Wird etwas **zerstört** (`MatchState.destroy`),
  bleibt auf reinem Land ein Haufen – 2×2-Gebäude groß (`LRGRUBLE`, 2 Bilder), sonst klein
  (`SMLRUBLE`, 5 Bilder), Bild gewürfelt. Kein Schrott von Flugzeugen in der Luft, Infanterie,
  Infiltrator, Verbindern, Minen und auf Wasser/Küste. Inhalt: halbe Baukosten (Gebäude 2,
  Fahrzeuge 3 Rohstoffe pro Bauzug) + Ladung. Befahrbar, aber darauf nicht bauen. Eigene Schicht
  (`MatchState.rubble`, `RubbleLayer` unter den Einheiten); Maus darüber: „Schrott: 6 Rohstoffe“.
- **Bulldozer** (`BULLDOZR`, Zeilen body/work, FLC `DOZER01`, `clears_rubble`): fährt auf den
  Schrott, Befehl „Entf.“ (Original „Remove“), räumt 1 Zug (klein) bzw. 4 Züge (groß), zeigt dabei
  sein Arbeitsbild, Status „RÄUMT“, Ansage F171. Danach kommen die Rohstoffe in seine Ladung,
  höchstens bis zur Kapazität (30), der Rest ist verloren. Während des Räumens fährt er nicht.
- **Küste:** wer darauf darf, steht je Einheit in `surfaces` (Original `land_type`) – Panzer z. B.
  nicht, Infanterie und amphibische Fahrzeuge schon.
- Ziel bei 0 Treffern → entfernt (große Explosion `LNDEXPLD`), sonst Treffer-Explosion `HITEXPLD`.
- **Bedienung:** Rechtsklick auf Gegner. Zeiger `ENMY_PTR` mit Balken (grün = Rest danach,
  rot = dieser Schuss), `PTR_FTRG` = außer Reichweite / kein Schuss.
- **Anzeige:** Turm (bzw. Fahrzeug) dreht sich achtelweise zum Ziel, Schussbild mit Mündungsfeuer,
  Sound `fire`; Ziel: Sound `hit`/`explode` (Standard: hitmed/explmed). Infofeld zeigt echte
  Munition und verbleibende Schüsse.
- **Später:** Gegenfeuer/Wache, Nebel des Krieges (scan), Zielarten (Luft/See), Nachladen,
  Flächenschaden, Trümmer. Idee zum Testen: nur so weit fahren, dass ein Schuss übrig bleibt.

## Runden und Timer

- **Rundenbasiert** wie im Original: die Teams sind **nacheinander** am Zug (`MatchState.active_team`,
  `end_team_turn`, `start_team_turn`). Jedes Team wird zu Beginn **seines** Zuges aufgefüllt
  (Punkte, Schüsse) – darum hat der Gegner in deinem Zug noch Schüsse fürs Gegenfeuer. Waren alle
  dran, zählt die Runde hoch. Computer-Teams sind vorerst sofort fertig (hier zieht später die KI).
- **„End Turn“** bleibt gedrückt, solange andere am Zug sind (wie im Original nach Zugende),
  die Beschriftung zeigt die Farbe des Teams, das gerade zieht. Computer-Teams „denken“ bis zur
  KI 10 s (`COMPUTER_THINK_TIME`), die Pause hält das mit an. Die Zeitanzeige zeigt immer die
  Restzeit des Teams am Zug – auch die des Computers (später: die eingestellte Zugzeit).
- **Timer** (`GameConfig.turn_time`, 0 = aus, Standard aus; Original „timer“ 180 s): Countdown oben
  rechts, unter 20 s rot, bei 20 s Ansage (F272 „20 seconds left“ / F273 „20 seconds to end turn“),
  bei 0 endet der Zug von selbst. Pause und Menü halten ihn an. Debug: `/timer 60`.
- **Später: gleichzeitiger Modus** (alle ziehen zugleich; wer fertig ist, lässt den anderen nur
  noch `end_turn_time` = 45 s; dazu F275 „We are running out of time“).

## Musik im Spiel

- Wie im Original (`SoundManager::PlayMusic/UpdateMusic`): zuerst das Stück der Welt
  (Schnee `snow`, Krater `crtr`, Grün `gren`, Wüste `dsrt`), danach gemischt durch alle
  Spielstücke (`main`, die vier Welten, `bkg1–6`), jedes einmal vor einer Wiederholung
  (`GameMusic`, Bus „Music“). Original `*_MSC.MSC` (WAV 22 kHz, je ~15 MB) → OGG q5 (~1,6 MB).
  `BKG7–9` gibt es im Original nicht als Datei. Sieg/Niederlage (`WINR`/`LOSE`) später.

## Klickgeräusche

- Wie im Original hat jeder Knopf eine Klick-Art (`Button::SetSfx` im Port), Autoload **`UiSounds`**:
  Leiste, Einheitenmenü, Hilfe `MENGENS4` (MENUOP/MBUTT0) · Abbrechen/Weiter `MENGENS3` ·
  Fertig/Speichern/Laden `MENU38` · Listen/Blättern `KBUY0` · Kartenoptionen `IHITS0` ·
  Minimap aus-/einfahren `IOPEN0`/`ICLOS0L` · Beenden `FQUIT`.
- `MENGENS4` ist leise aufgenommen (Spitze ~39 %) und wird um 6 dB angehoben (`UiSounds.VOLUME_DB`).
  End Turn klickt auch, wenn der Timer den Zug beendet.
- Bauteile setzen nur Metadaten `ui_sound` am Knopf; angeschlossen wird einmal im HUD
  (`UiSounds.attach`) – so klickt nichts doppelt. Das Hauptmenü klickt weiter mit seinem eigenen
  Player (`MENGENS4`).

## Ansagen (Sprache und Meldungen)

- **Nur eine Sprecherin** im Original (`F???.WAV`, 106 Dateien). Die `V_M…`-Namen im Code sind
  Platzhalter ohne Dateien; der Port wählt gezielt nur die F-Varianten. Umstellen konnte man nichts.
- Autoload **`Announcer`**: `say(&"event")` würfelt eine Variante, Warteschlange (nie übereinander),
  Abkühlzeit 4 s pro Ereignis, Bus "Voice". Signal `message(text_key)` → Namensleiste im Infofeld
  (`UnitInfo.show_message`, 3 s).
- **Beim Auswählen einer eigenen Einheit** (wie `GameManager_PlayUnitStatusVoice`): Munition leer
  (F142) / knapp ≤ ¼ (F138), Bewegung aufgebraucht (F145), Status kritisch ≤ ¼ Treffer
  (F154/F155) / beschädigt ≤ ½ (F150/F151); nur wenn nichts davon: Surveyor „Surveying/Searching“
  (F191/F192), Angriff (F196/F198), Wache (F158). Ohne Textzeile.
- **Ereignisse mit Textzeile:** kein Weg (F094 „No path to destination“; Ziel besetzt: F095
  „Path blocked“), Munition reicht zu Rundenbeginn nicht für alle Schüsse (F270/F271),
  Feind gesichtet (kein Sprachfile, Radar-Ping `ping.wav`). Ohne Text: eigene Einheit feuert
  per Gegenfeuer außerhalb des Bildes (F250/F251).
- Inhalte der Dateien von Rene angehört; weitere Ereignisse kommen mit ihren Features.
- Weitere Ansagen: F278 bei der Landeplatzwahl, F053 wenn man wieder am Zug ist.
- **Sprachversionen:** Die Sprecherin spricht die Spielsprache – Dateien aus `original/GERMAN`
  und `original/FRENCH` in `assets/audio/voice/de|fr/`, gleiche Nummern; fehlt eine, Englisch.
  Die italienische Version hat keine Sprachdateien (auch im Original englische Sprecherin).
- **Meldungen** erscheinen nicht mehr quer übers Bild (Original: roter Balken), sondern unten
  rechts, halbtransparent ohne Rahmen, höchstens 4 Zeilen, je 15 s, dann ausblenden
  (`GameConsole.add_message`). Mit Namen und Ort wie im Original („Feind in Sichtweite:
  Erdkampfflugzeug“). Meldungen mit Ort zeigen **[F1]** – F1 fährt die Kamera dorthin.
- Das Konsolenfenster ist der **Verlauf**: alles Eingeblendete zum Nachlesen, immer verfügbar
  (^ oder die Lasche am rechten Rand), ohne Rahmengrafik. Spielbefehle nur im Debug-Modus.
  Die Namensleiste zeigt keine Meldungen mehr.

## Debug-Modus und Konsole

- **Debug-Modus** per Startparameter hinter `--` (Autoload `Debug`, `Debug.enabled`):
  `godot --path re-m.a.x -- --debug`. Im Editor: Projekteinstellungen → Editor → Run →
  Main Run Args `-- --debug`. Schaltet die Konsole und F9 frei.
- **Konsole** (`hud/console/`): unten rechts über der Koordinatenanzeige, fährt mit **^** oder der
  Lasche von rechts herein, ohne Rahmengrafik (halbtransparent). Ein Fenster für beides:
  Text mit `/` = Befehl, sonst Chat (kommt mit dem Mehrspieler). ↑/↓ Verlauf, Tab ergänzt.
- **Befehle** (`scripts/debug/debug_commands.gd`, laufen über `MatchState`), englisch wie die
  Basissprache, brauchen keine Übersetzung: `/spawn <NAME> [team]` (Einheit unter die Maus,
  NAME wie in MAX.RES, z. B. `TANK`, `ARTILLRY` = Assault Gun), `/kill`, `/reveal`,
  `/endturn [n]`, `/points`, `/timer <s>`, `/units`, `/rawfull`, `/fuelfull`, `/goldfull` (alle eigenen
  Lager und Fahrzeuge der Sorte voll), `/help`, `/clear`.
- `res_name` in units.json = Name in MAX.RES (für alle außer master_builder).

## Blender – einheitlicher Look für eigene Grafiken

Material: **polierter Sandstein, kein Metall** (Glanzlichter fast weiß, Flächen matt).

- Textur: `sandstone_albedo.png` (+ `_normal`, `_roughness`, `_height`), kachelbar,
  Farben aus den Original-Grafiken. Neu erzeugen mit `sand_texture.py` (anderer `SEED` = anderes Muster).
- **Flächen** (Tafel): Roughness 0,5, Specular IOR Level 0,3, UV-Projektion.
- **Rundungen** (Rohre, Kugeln): eigenes Material mit
  - Texture Coordinate **Object** → Mapping (Scale ~4) → Image Texture **Box**, Blend 0,2–0,4
  - Noise Texture (Scale 20, Detail 8) → Bump (Strength 0,3) → Normal
  - Ambient Occlusion × Albedo (Mix Color, Multiply) für dunkle Fugen
  - Roughness 0,3–0,35, Specular IOR Level 0,5 (kräftiges Glanzlicht)
- Licht: **Sun**, Rotation X −45°, Y −45° (Licht von oben links), Strength 4–5, Angle 5–10°.
- World: warmes Grau-Beige, Strength 0,3 (Schatten bräunlich statt schwarz).
- Kamera: senkrecht von oben, **Orthographic**.
- Render: Color Management **Standard** (nicht AgX!), Film **Transparent**, Speichern als PNG **RGBA**.
- Zielwerte: flache Fläche ≈ `#d3b38c`, helle Kanten ≈ `#dfc39b`, Schatten ≈ `#85765a`.
- Texte nie in Blender einbauen – immer als Label in Godot (Übersetzung).
- **Szene einrichten mit `blender/max_look.py`** (Scripting-Tab → Run): Render-Einstellungen,
  Licht, Kamera (passt auf die Breite, `CAMERA_IGNORE` für Teile, die oben herausragen dürfen)
  und drei prozedurale Materialien `MAX_Sandstein`, `MAX_Messing`, `MAX_Anzeige`.
  Zuordnung zu Objekten in `ASSIGN`, Farben oben im Script. Zielgröße `TARGET_SIZE`.
  Wichtigster Fehler vorher: Color Management **AgX** statt Standard → alles grau.
- Ablauf: Script → F12 rendern → `python3 tools/retro.py render.png -o x.png --size 1024x96 --noise 4`
  (die Körnung kommt schon aus den Materialien, daher wenig Rauschen).
- **Nachbearbeitung mit `tools/retro.py`:** verkleinert auf Original-Pixelgröße (÷4,5),
  fügt Rauschen hinzu (bricht Dither-Muster auf, wirkt wie Körnung), reduziert auf die
  M.A.X.-Palette mit Dithering und vergrößert wieder scharf. Optional `--outline` (dunkle Kontur),
  `--scale 1` für einen scharfen „Remaster“-Look. Die Farbe selbst (warm, sandig, Messingränder)
  muss aus Blender kommen – die Palette verändert keinen Farbton.

## Sprachen

- Englisch, Deutsch, **Französisch**, **Italienisch** (`resources/locales/*.po`). Deutsch,
  Französisch und Italienisch kommen aus den **Originaltexten** der Sprachversionen – der
  Port (klei1984/max) hat sie in
  `assets/language.json` (1105 Texte, auch Italienisch/Spanisch). Bewusst **1:1 übernommen**,
  auch Kuriositäten („Gutachter“ = Surveyor, „Bergwerk“ = Mining Station, „Studie“ = Survey);
  ändern lässt sich das einfach in der `.po`. Was es im Original nicht gibt, bleibt im Deutschen
  wie bisher und ist im Französischen als eigene Übersetzung markiert.
- Status, Infofeld-Zeilen und Menüknöpfe in Großbuchstaben. Lange Statustexte („AUF WACHPOSTEN“)
  verkleinern die Schrift automatisch.
- `it.po` ist aus `fr.po` abgeleitet: jeder französische Originaltext wurde in `language.json`
  gesucht und der italienische daneben genommen; die eigenen Übersetzungen sind wie dort markiert.
  Kurioses bleibt auch hier 1:1 (Fabrik-Knopf „Delete“ heißt im italienischen Original „Cancel“).
- `original/GERMAN|FRENCH|ITALIAN` enthalten außerdem eigene MAX.RES (Grafiken mit Text, Hilfe, Tipps)
  und Szenario-/Kampagnentexte (`DESCR*`) – für später. `ITALIAN` hat keine Sprachdateien
  (`F???.WAV`) und kein eigenes Intro (`MAXINT.MVE`).

## Rand-Scrollen (auch mit zwei Monitoren)

- Scrollzone links/rechts 80 px (4K-Grundauflösung, etwa Rahmenbreite; auf 1080p 40 px), oben/unten
  24 px (1080p: 12 px) – sonst scrollt es beim Griff zur Leiste oder zu den Knöpfen unten
  (`edge_margin`, `edge_margin_y`).
- **Hysterese:** einmal begonnen, scrollt es weiter, bis die Maus 200 px (oben/unten 60 px) nach
  innen geht – Zittern an der Grenze schaltet es nicht mehr an und aus.
- **Nachlauf 0,3 s**, wenn die Maus aus dem Fenster rutscht (Fenster-Benachrichtigungen
  `NOTIFICATION_WM_MOUSE_EXIT/ENTER`, denn außerhalb kennt Godot nur die letzte Position).
- Über Knöpfen, Eingabefeld und Verlauf wird nicht gescrollt – Leiste und Minimap bleiben klickbar.
- Später vielleicht „Stufe 2“: Maus am Rand kurz festhalten (`MOUSE_MODE_CONFINED`), freigeben
  bei Bewegung nach innen, am Kartenende, bei Fokusverlust; Einstellung Aus/Am Rand/Immer.
  Offen: ob „Weiterschieben gibt frei“ unter X11 erkennbar ist (gefangen meldet Godot evtl.
  keine Bewegung mehr).

## Einstellungen

- Programm-Einstellungen im Autoload `Settings` → `user://settings.cfg`.
- Regeln einer Partie (Rundenzeit, Siegbedingung …) gehören in `GameConfig` / den Spielstand.

## Reihenfolge (Plan)

1. ~~Menü, Einstellungen, Sprachen~~
2. ~~Karte, Kamera, Wasseranimation~~
3. ~~HUD: Rahmen, Minimap-Klappen, obere Leiste, Rohstoffe~~
4. ~~Mauszeiger auf der Karte, Absetzpunkt wählen (nur auf Land)~~
5. ~~Einheiten-Daten (`UnitData`), erste Einheit (Surveyor), Bewegung, Runden~~
6. ~~Kampf, Speichern/Laden, Wirtschaft, Transfer~~
7. ~~Bauen (Konstrukteur, Ingenieur), Straße, Plattform, Verbinder, Brücke, Lager, Verteilung~~
8. Steuerungs-Dialog, Selbstzerstörung, Radar-Ping/Sichtweite
9. Fabriken (Anhalten/Fortsetzen), KI, Sieg/Niederlage, gleichzeitiger Modus, Landeplatz
10. Dialoge vor dem Spiel (Optionen, Planetenwahl, Spieler, Einkauf)
