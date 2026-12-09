# Notes for AI coding agents

re-m.a.x is a Godot 4.7 remake of *M.A.X.: Mechanized Assault & Exploration* (1996).
It was developed by a human author together with Claude Code (Anthropic); most commits carry a
`Co-Authored-By: Claude` trailer. This file collects what an agent (or a new contributor) needs
to know before changing anything. Design notes in more depth: `re-m.a.x/docs/DESIGN.md`
and `re-m.a.x/docs/ASSET_RECIPES.md` (both German).

## Layout

- `re-m.a.x/` – the Godot project. Open `re-m.a.x/project.godot`; all `res://` paths start here.
  - `scripts/game/` – rules and data as plain `RefCounted` objects without nodes
    (`MatchState` is the match, `MapData` the only place for cell ↔ pixel conversion,
    `rules/` combat, movement, …). Scenes listen to signals and only display.
  - `scripts/ai/` – computer players. `scripts/original/` – reading the original game files
    and building the local pack. `scripts/autoloads/` – global singletons (see `project.godot`).
  - `scenes/` – one folder per screen/dialog, `.tscn` next to its `.gd`.
  - `data/` – JSON data (units, credits, `asset_recipes.json` = how each original file is rebuilt).
  - `resources/locales/` – translations (`.po`, keys like `MENU_NEW_GAME`); all visible text goes
    through translation keys.
  - `tests/` – GUT tests. `licenses/` – licence texts, packed into every export.
- `tools/` – Python helper scripts used during development (German docstrings).
- `blender/` – Blender sources of the project's own graphics.

## Hard rules

1. **Never commit files from the original game** (graphics, sounds, music, maps, films, texts
   decrypted from game data). The paths are ignored by a generated block in `re-m.a.x/.gitignore`;
   their `.import` files stay tracked on purpose. Take only *facts* (unit values, who builds what)
   from the original or from the reconstructed source of [klei1984/max](https://github.com/klei1984/max).
2. **Getting the original files for development:** they come from the developer's own installation:

   ```bash
   cd re-m.a.x
   godot --headless --import --path .
   godot --headless --path . -s res://scripts/original/unpack_originals.gd -- "/path/to/M.A.X."
   godot --headless --import --path .
   ```

   The released game does the same at first start (setup dialog → `user://original.pck`).
   Nothing that runs before that dialog (autoloads, setup scene) may `preload` an original file.
3. **New original files** must get a recipe: `tools/asset_inventory.py` regenerates
   `data/asset_recipes.json`, then `tools/export_filter.py` updates the export exclude list and
   the `.gitignore` block.
4. **Code comments in `.gd` files are English.** Docs in `docs/`, Python tools and log/test messages
   are German. Keep it that way.
5. **Scenes belong in `.tscn` files.** Hang new dialogs into the parent scene (e.g. `hud.tscn`) as
   instanced nodes with `unique_name_in_owner`, instead of `instantiate()` + `add_child()` at
   runtime. Visible text: `Label` with fixed font size and `LabelSettings`; text on the zoomable map
   uses the MSDF font `assets/fonts/map/RobotoSlab-MSDF.ttf`.
6. **Think of Windows too.** Development happens on Linux, but paths, drive letters, install
   search (registry, Steam/GOG folders, CD drives) and exports must work on Windows as well.
7. **Fonts and other third-party files** need a free licence and an entry in
   `re-m.a.x/licenses/THIRD_PARTY_NOTICES.md` with the licence text in `licenses/`
   (`tests/test_licenses.gd` checks this).

## Tests

```bash
cd re-m.a.x
godot --headless --path . -s addons/gut/gut_cmdln.gd -gexit            # all
godot --headless --path . -s addons/gut/gut_cmdln.gd -gexit -gselect=test_combat.gd
```

- Run the tests before and after every refactoring; add a test for each new rule
  (base class for match setups: `tests/match_test.gd`).
- Long game simulations: always `--headless`, set `Settings.autosave = false`, and **never call
  `Settings.save_settings()`** in a test – it would overwrite the player's real settings.
- Scripts run with `-s` do not know autoload names at compile time; use the `class_name` of the
  script instead (e.g. `OriginalPackLoader` for the autoload `OriginalPack`).

## Game design guide rails

- Look of M.A.X., modern controls. Rules follow the original; additions are optional settings.
- Mouse controls are intentions (command / select / menu) mapped by a `ControlScheme`
  (`resources/controls/original|modern|strategy.tres`), never `if button == …` in game code.
  The original key list is documented in the game's `ReadMe.txt`, section 3.
- Terrain is data per cell in `MapData`, not tile custom data – custom and larger maps should stay
  possible later.
- Computer players: easy ones scout instead of rushing, never send everything at once, characters
  (builder, defender, attacker) are picked at random.
