# Rezepte: Dateien aus dem Original nachbauen

Ziel: re-m.a.x wird ohne Original-Dateien veröffentlicht. Beim ersten Start baut das Spiel alles,
was aus dem Original stammt, aus der Installation des Spielers neu (Steam, GOG oder CD).
Diese Liste sagt, **wie** jede Datei entsteht. Geprüft wird das mit

    python3 tools/asset_inventory.py original re-m.a.x --json /tmp/inventar.json

Das Werkzeug baut jede Datei nach und vergleicht sie mit der im Projekt.
Stand 28.11.2026: 1327 Dateien.

| Status | Anzahl | Bedeutung |
|---|---:|---|
| ok | 1185 | aus dem Original neu erzeugt, bitgleich |
| gleichwertig | 115 | aus dem Original nachbaubar, nur anders vergrößert oder verlustbehaftet umgewandelt |
| eigen | 27 | selbst gemacht (Blender, eigene Bilder), wird mitgeliefert |
| offen | 0 | |

## Im Spiel: Bauliste und Bau-Werkzeug

`tools/asset_inventory.py … --manifest re-m.a.x/data/asset_recipes.json` schreibt zu jeder Datei,
deren Rezept feststeht, eine feste Bauanweisung (nur Namen und Zahlen, nichts aus dem Original).
Das Spiel führt sie mit `scripts/original/` aus (`AssetBuilder`, `ResArchive`, `WrlFile`).
`tests/test_asset_builder.gd` baut alles aus `original/` und vergleicht mit den Projektdateien
(ohne `original/` übersprungen).

| Schritt | Inhalt | Stand |
|---|---|---|
| 1 | Bilder aus MAX.RES (einfach, Vollbild, Ausschnitte, Löcher, Freistellen) | 419 Dateien, fertig (03.12.2026) |
| 2 | Sounds (Kopien, auch GERMAN/FRENCH, CD `.SPW`) und Musik (WAV aus `.MSC`) | 424 Dateien, fertig (03.12.2026) |
| 3 | Einheiten-Blätter mit Team-/Leucht-/Wassermaske, Schatten, Türme, Streifen, Spielpalette | 273 Dateien, fertig (03.12.2026) |
| 4 | WRL-Karten: Kachel-Atlas, Index-Atlas, Palette, Minikarte, JSON (wie `wrl2godot.py`) | 120 Dateien, fertig (03.12.2026) |
| 5 | FLC-Animationen (eigener Decoder `FlcFile`, ohne ffmpeg) und Lade-Bild `saveload_anim` | 64 Dateien, fertig (03.12.2026) |
| 6 | übrige Sonderfälle | entfällt: alle 1300 Dateien aus dem Original stehen in der Bauliste; das Intro läuft direkt als MVE |

Der Prüftest vergleicht bei gleichwertigen Bildern auch die Durchsichtigkeit an den Mitten der
Quellpunkte (seit 03.12.2026; vorher zählten nur die deckenden Punkte der Projektdatei, so blieben
die Fenster von BGRSCRNL/R im Hauptmenü unbemerkt zu). Welche Farben durchsichtig sind, leitet
`asset_inventory.py` je Bild ab: `key` (Eckfarbe) oder `transparent` (Indizes); von Hand
ausgeschnittene Rechtecke stehen in `CUTS` und werden zu `cut`.

Vergrößern mit nearest ist bitgleich mit Pillow, auch bei ×4,5: Pillow zählt die Quellspalte
schrittweise weiter (`ImagingScaleAffine`), die Rundungsfehler entscheiden die Grenzfälle.
Bilinear rechnet Godot leicht anders als Pillow (Porträts, MLOGO, MenuLabel) – gleichwertig.

Sounds und Musik werden als AudioStreamWAV gebaut, QOA-komprimiert wie beim Import. Die Musik
liegt seit A5 auch im Projekt als WAV (die `.MSC` unverändert, vorher Ogg). Steam hat nur Englisch: Die 163 deutschen und französischen Ansagen fehlen dann, die Ansage
fällt wie bisher auf Englisch zurück.

Karten-JSON baut das Werkzeug als JSON-Ressource; `AssetBuilder.map_json_text` liefert denselben
Text wie `wrl2godot.py` (Schlüssel in fester Reihenfolge, ohne Leerzeichen). Alle 24 Karten
brauchen zusammen gut 1 s.

Die FLC-Animationen nutzen nur COLOR_256, BYTE_RUN und DELTA_FLC (dazu ein Vorschaubild, das
übergangen wird). `FlcFile` liefert dieselben Bilder wie ffmpeg, ohne das Ring-Bild am Ende.

## Paket und Startdialog (A3)

Im veröffentlichten Spiel fehlen die Dateien aus dem Original. Beim ersten Start zeigt
`OriginalPack` (erster Autoload, `scripts/original/original_pack.gd`) statt des Intros den
Startdialog `scenes/original_setup/`:

- `InstallFinder` sucht die Installation: `original/` neben dem Spiel, Steam (alle Bibliotheken
  aus `libraryfolders.vdf`; Windows: Registry `SteamPath`), GOG (Windows: Registry
  `GOG.com\Games`, sonst übliche Ordner, Linux auch Heroic/Lutris), Laufwerke bzw. `/media`,
  `/run/media`, `/mnt` (CD). Eine Installation ist ein Ordner mit `MAX.RES`, auch eine Ebene
  unter dem gewählten (`max/`). Sonst wählt der Spieler den Ordner selbst.
- `PackBuilder` baut jede Datei der Bauliste und schreibt `user://original.pck`: Bilder als
  `PortableCompressedTexture2D` (verlustfrei, PNG; `keep_compressed_buffer`, sonst fehlen die
  Daten), Sounds als `AudioStreamWAV`, je unter `res://.original/<pfad>.res`, dazu
  `<pfad>.import` mit `[remap] path=…` und der UID aus der Bauliste. Karten-JSON liegt als Text
  unter ihrem Pfad.
- `user://original.cfg` merkt Installationsordner und Kennung der Bauliste (FORMAT + MD5).
  Passt sie nicht mehr (Update), erscheint der Dialog wieder. Danach startet das Spiel neu;
  `OriginalPack` lädt das Paket in `_init` und meldet die UIDs an, bevor andere Autoloads laden.

Gemessen (03.12.2026, alle 1300 Dateien aus `original/`): rund 49 s Bauzeit, Paket 179 MB.

Im Editor bleibt alles wie bisher. Zum Ausprobieren: `-- --original-setup` zeigt den Dialog,
`-- --original-pack` lädt das gebaute Paket über die Projektdateien.

## Export ohne Originale (A4)

`python3 tools/export_filter.py re-m.a.x` trägt die Dateien der Bauliste in `exclude_filter`
aller Vorlagen in `export_presets.cfg` ein (Ordner nur mit Original-Dateien als `ordner/*`, dazu
Tests, GUT und `assets/movies/`). Nach jeder neuen Bauliste erneut ausführen.
`python3 tools/pck_list.py <spiel>.pck` listet ein exportiertes Paket zum Nachprüfen.

Stand 03.12.2026 (Linux-Export): 19 MB, keine Datei der Bauliste darin, nur 57 eigene Bilder,
Schriften und Symbole. Ohne `user://original.pck` startet der Export fehlerfrei in den
Startdialog, mit Paket durchs Intro ins Hauptmenü. Dafür lädt nichts, was vor dem Dialog läuft,
Original-Dateien fest: kein `preload` in Autoloads (Announcer lädt `ping.wav` bei Bedarf, Cursors
setzt die Hand selbst statt `display/mouse_cursor/custom_image`), das Intro wartet, solange der
Dialog gebraucht wird. Der Windows-Export ist ungetestet.

## Öffentliches Repo ohne Originale (A5)

Die 1300 Dateien der Bauliste stehen nicht im Repo: `tools/export_filter.py` schreibt neben dem
Export-Ausschluss auch einen Block in `re-m.a.x/.gitignore`. Ihre `.import`-Dateien (Einstellungen
und UIDs) bleiben im Repo. Wer das Repo klont, holt die Dateien aus seiner eigenen Installation:

    cd re-m.a.x
    godot --headless --import --path .
    godot --headless --path . -s res://scripts/original/unpack_originals.gd -- [Installationsordner]
    godot --headless --import --path .

Der erste Import legt nur den Klassen-Cache an (Fehler wegen fehlender Bilder sind dabei normal).
Ohne Ordner sucht das Werkzeug wie der Startdialog (InstallFinder). Musik liegt seit A5 als `.wav`
im Projekt (die `.MSC` unverändert), damit das Werkzeug sie bytegleich schreiben kann.

## Lizenzen (A6)

Eigener Code und eigene Grafiken stehen unter MIT (`LICENSE` im Repo-Wurzelordner, Kopie in
`re-m.a.x/licenses/LICENSE.txt`). Alle fremden Teile mit Lizenz und Fundort der Lizenztexte stehen in
`re-m.a.x/licenses/THIRD_PARTY_NOTICES.md`. Der Ordner `licenses/` kommt über `include_filter` in
jeden Export, die Credits nennen am Ende die Lizenzen und dass es ein Fanprojekt ist.

- Die kaufpflichtigen Schriften Stymie Bold BT (Bitstream) und Citizen (Emigre) sind seit 09.12.2026
  ersetzt durch Rokkitt Bold (SIL OFL, `assets/fonts/rokkitt_bold.tres`, behält die UID der alten
  Stymie-Datei).
- `licenses/Godot-COPYRIGHT.txt` wird aus `Engine.get_copyright_info()`/`get_license_info()`
  erzeugt und enthält auch den Apache-2.0-Text für Roboto Slab. Bei einem Godot-Update neu erzeugen.
- `tests/test_licenses.gd` prüft: beide Lizenzkopien gleich, jede Schrift in `assets/fonts/` in
  den Hinweisen genannt, alle genannten Lizenztexte vorhanden. Neue Schrift = Eintrag plus Lizenztext.

## Bausteine

Diese Bausteine ins Spiel (GDScript) zu übertragen ist die eigentliche Arbeit:

- **MAX.RES lesen:** Inhaltsverzeichnis, Vollbilder mit eigener Palette (`big`), einfache Bilder
  (`simple`), Sprite-Sätze (`sprite`), Schatten (`S_…`), Dateiverweise.
- **Paletten:** `MAINPIC` für Einheiten und Effekte, die Karten-Palette (WRL) für Gebäude,
  `FRAMEPIC` für die Farbrotation. Einfache Menübilder sehen mit allen drei gleich aus.
- **Blätter:** `unit_sheet` (8 Bilder je Zeile, Hotspot in der Zellmitte, 2×2-Gebäude 1 px nach
  links oben), dazu die Masken `_team` (Teamfarben), `_cycle` (rotierende Farben 9–30) und
  `_water`.
- **Streifen:** `strip` (einfache Bilder nebeneinander, Hotspot in der Zellmitte, Farbe links oben
  durchsichtig).
- **Vergrößern:** Menüs ×4,5, Einstellungen ×3, Porträts und MLOGO ×4 **bilinear**, sonst nearest.
- **WRL-Karten:** `wrl2godot`.
- **Intro-Video:** kein Nachbau nötig – `scripts/media/mve_decoder.gd` spielt `MAXINT.MVE` direkt aus der Installation (bitgleich mit ffmpeg geprüft, 28.11.2026). `assets/movies/maxint.ogv` wird nicht mehr gebraucht.
- **FLC-Animationen:** im Werkzeug über ffmpeg (`flc2strip`), im Spiel `FlcFile`.
- **Sounds:** WAV bzw. `.SPW` direkt laden (`AudioStreamWAV.load_from_file`).
- **Musik:** `.MSC` sind WAV-Dateien, auch direkt ladbar.

## Sonderfälle mit Rezept

Die Rezepte stehen in `RECIPES` in `tools/asset_inventory.py`.

### Bitgleich

| Datei | Rezept |
|---|---|
| `assets/survey/{raw,fuel,gold}_marks.png` | `strip` RAWMSK/FUELMK/GOLDMK 0–16, Zelle 64 |
| `assets/ui/tapes/build_marks.png` | `strip` BLDMRK1–5 |
| `assets/effects/hit_explosion`, `land_explosion`, `rocket_smoke`, `torpedo_bubbles`, `rocket`, `torpedo` | `unit_sheet` HITEXPLD (64), LNDEXPLD (128), RKTSMOKE, TRPBUBLE, ROCKET, TORPEDO (64) |
| `assets/ui/tapes/*_tape*`, `*_cones*` | `unit_sheet` LRGTAPE/SMLTAPE/LRGCONES/SMLCONES mit `_team`, `_cycle` |
| `assets/units/rubble/*` | `unit_sheet` LRGRUBLE/SMLRUBLE, Schatten S_LRGRBL/S_SMLRBL |
| `assets/units/slabs/*` | `unit_sheet` LRGSLAB (128, `--large`), SMLSLAB |
| `assets/units/sprites/{infantry,infiltrator}_death*` | `tools/infantry_death.py`: Bilder 168–199, Zelle 256 |
| Geschütz-, Flak-, Artillerie- und Raketenturm | `unit_sheet` Zelle 128, umsortiert: Zeile 1 = Sockel + 4 Verbindungsstücke (letzte Bilder), dann Turm und Feuer; Schatten genauso, Zelle 192 |
| `awac_shadow`, `connector_shadow`, `mobile_anti_aircraft_shadow` | S_AWAC (erste 8), S_CNCT4W (6 in einer Zeile, Zelle 128), S_FLAK (32) |
| `assets/units/game_palette.png` | Palette von FRAMEPIC als Bild 256×1 |
| `hud/unit_info/icons/*` (28) | `SI_…` (voll) und `EI_…` (leer), Ecke durchsichtig |
| `confirm_dialog/*` | HELPFRAM, HELPOK_U/D, XFRCAN_U/D je ×4 |
| `game_menu_background.png` | PREFSPIC ×3 |
| `HUD_Fuel`, `HUD_Gold` | Ausschnitt aus ALLOCFRM (Rohstoff-Verteilung), freigestellt: von außen alle Hintergrundfarben des Kastens wegfüllen |
| `HUD_Mats_frame` | Ausschnitt (168,65) 251×40 aus ALLOCFRM |

### Gleichwertig

Andere Rundung beim Vergrößern: Die Bildpunkte haben die Originalfarben, aber die Pixelkanten
liegen bei ×4,5 an anderer Stelle. Im Spiel erzeugen wir sie einfach neu mit nearest.

| Datei | Rezept |
|---|---|
| Porträts `P_*` (70), `MLOGO` | Vollbild ×4 **bilinear** (Abweichung höchstens 2 Farbstufen) |
| Transfer-Dialog `XFR*`, `SMBR*`, `XFERPIC` | ×4,5 nearest |
| `STATS` | ×4,5 nearest (an 0,2 % der Stellen leicht übermalt) |
| `BARFUEL`, `BARGOLD`, `BARRAW` | ohne die linken 48 / 16 / 16 px |
| `BGRSCRNL/R`, `TOPIC_ON/OF`, `PRFSLIDE` | ×4 bzw. auf Zielgröße, nearest |
| `settings_menu/MNUDAROD` | Ausschnitt (2,3)–(25,26), ×3 |
| `handpointer_big`, `file10_up/dn`, `SBLNK_*_0_0` | HANDPTR, FILE10UP/DN, SBLNK_UP/DN auf Zielgröße |
| `saveload_anim.png` | SAVELOAD.FLC, 10 Bilder je Zeile, ×4,5 nearest |
| `HUD_RAWMaterial` | ALLOCFRM (473,71) 128×102, freigestellt: von außen alles außer den Trägerfarben wegfüllen. Die Lücke im Original bleibt; Renes übermalte 89 Punkte entfallen (Entscheidung 24.11.2026) |
| `settings_menu/prefs_background` | PREFSPIC ×3; der Titel-Schlitz (101,8)–(298,34) wird mit dem gespiegelten Streifen direkt darunter gefüllt (statt Renes Übermalung, Entscheidung 28.11.2026) |
| `main_menu/MenuLabel` | MAINPIC Titel-Schlitz (229,141)–(412,162), bilinear auf 1167×139, Ecken rund mit Radius 24 (Rene hatte weich vergrößert und die Ecken von Hand freigeschnitten) |
| Musik (14) | `.MSC` → Ogg Vorbis; `MainSound` = MAIN_MSC, `win` = WINR_MSC. Im Spiel besser gleich die WAV laden. |

## Eigen (wird mitgeliefert)

Aus `grafiken/` (Blender):

- `rahmen_4k`, Minimap, Koordinaten, Infofeld und Namensleiste unten Mitte
- Leisten oben (`top_bar_*`, `top_bar_left_resourcen`)
- `title_bar`, `Mapschrim`, `background`
- `main_menu/logo_remake` (`blender/logo_remake.py --menu`, Schrift Russo One, OFL)
- Spiel-Icon `assets/icon.png` / `icon.ico` (Renes Cyborg-Kopf)
- `credits/credits_plus.png`: vier neue Tanks (klei1984, Claude, Rene, leer), im Abspann rechts neben CREDITS ×4 (`credits_original.png` ist das Original 1:1)

Raketenstartplatz und Satelliten-Rakete stammen aus `tools/rocket_sprites.py` und Renes Bildern.
**Achtung:** Die Verbindungsstücke im Blatt des Startplatzes kommen aus dem Blatt der
Ausbildungshalle (Original). Das Werkzeug muss sie beim ersten Start einsetzen, statt sie
mitzuliefern.

## Offen

Nichts mehr (28.11.2026): jede Datei ist nachbaubar, gleichwertig oder eigen.

## Release (von Hand)

Fertige Spielversionen liegen nicht im Repo, sondern als ZIP an einem GitHub-Release (erstes:
`v0.1-alpha`, 09.12.2026, Vorabversion). Ablauf:

1. Version in `project.godot` (`config/version`) und für Windows in `export_presets.cfg`
   (`application/file_version`, `product_version`, nur Ziffern wie `0.1.0.0`) anheben.
2. Beide Presets exportieren („Linux“, „Windows Desktop“), Programm und `.pck` je in einen Ordner
   `re-max-<version>-<system>/`, dazu `README.txt` (eigenes M.A.X. nötig, Start, SmartScreen) und
   eine Kopie von `licenses/`; mit `zip -r` packen (behält das Ausführungsrecht unter Linux).
3. Committen, Tag setzen und pushen, dann
   `gh release create v<version> <zips> --prerelease --title … --notes …`.
