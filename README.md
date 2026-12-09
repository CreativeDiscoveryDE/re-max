# re-m.a.x

A remake of the 1996 strategy game **M.A.X. – Mechanized Assault & Exploration**, built with
[Godot 4](https://godotengine.org). Turn-based like the original, with the original rules, maps
and units, plus modern controls and a few optional additions.

This is a fan project. It is not affiliated with Interplay or any rights holder of M.A.X.

![A snow base with a rocket launch pad](screenshots/snow-base-launch-pad.jpg)

| | |
|---|---|
| ![Mining complex](screenshots/green-mining-complex.jpg) | ![Army on a green planet](screenshots/green-army.jpg) |
| ![Main menu](screenshots/main-menu.jpg) | ![Preferences](screenshots/preferences.jpg) |

More in the [wiki](https://github.com/CreativeDiscoveryDE/re-max/wiki): installation, controls,
differences from the original, FAQ.

## Download

Ready-to-play builds for Windows and Linux are on the
[Releases page](https://github.com/CreativeDiscoveryDE/re-max/releases): download the ZIP for
your system, unpack it and start `re-max.exe` (Windows) or `re-max.x86_64` (Linux). You still
need your own copy of M.A.X. – see below. Building from source is only needed if you want to
work on the game.

## You need your own copy of M.A.X.

This repository and the released game contain **no files from the original game** – no graphics,
sounds, music, maps or videos. On its first start the game asks for your M.A.X. installation
(Steam, GOG or the CD), reads the original files from it and prepares them for itself. Nothing is
downloaded.

Supported installations:

- Steam and GOG (Windows and Linux; on Steam the speech is English only)
- the original CD (German, English, French and Italian speech)
- a folder with `MAX.RES` that you choose yourself

## Running from source

1. Install Godot 4.7 (standard version, not .NET).
2. Clone this repository.
3. Put the original files into the project (they are not in the repository). From `re-m.a.x/`:

   ```bash
   godot --headless --import --path .
   godot --headless --path . -s res://scripts/original/unpack_originals.gd -- "/path/to/M.A.X."
   godot --headless --import --path .
   ```

   Without a path the tool searches the usual places (`original/` next to the project, Steam,
   GOG, CD). The first import only creates Godot's class cache; errors about missing images are
   expected there.
4. Open `re-m.a.x/project.godot` in Godot and run it.

Useful start options (after `--`): `--debug` (console with debug commands), `--original-setup`
(show the setup dialog), `--original-pack` (use the built package instead of the project files).

## Tests

```bash
cd re-m.a.x
godot --headless --path . -s addons/gut/gut_cmdln.gd -gexit
```

The tests use [GUT](https://github.com/bitwes/Gut). Tests that need the original files are
skipped when `original/` is missing.

## Project layout

- `re-m.a.x/` – the Godot project (scenes, scripts, data, own assets, tests)
- `re-m.a.x/data/asset_recipes.json` – how every original file is rebuilt (names and numbers only)
- `re-m.a.x/docs/` – design notes and the asset recipes (German)
- `tools/` – Python tools used during development (inventory, converters)
- `blender/` – Blender sources of the own graphics

## How this was made

re-m.a.x is developed by its author together with **Claude Code**, Anthropic's AI coding agent
(models of the Claude family). The author decides what the game should be and how it should
play, tests every change, makes the own graphics and reviews the results; Claude writes large
parts of the code, tools, tests and documentation in conversation with the author. Commits made this
way carry a `Co-Authored-By: Claude` line.

Notes for AI agents and new contributors – project rules, layout, how to run the tests – are in
[AGENTS.md](AGENTS.md).

## Credits

The rules, formats and many details follow the reconstructed source code of the
[M.A.X. port by klei1984](https://github.com/klei1984/max) (MIT licence).

## Licence

re-m.a.x is released under the [MIT License](LICENSE). This covers the code and the project's
own artwork – not the original game. *M.A.X.: Mechanized Assault & Exploration* is © 1996
Interplay Productions; this is a fan project, not affiliated with or endorsed by Interplay.
The game texts in `re-m.a.x/resources/locales/` are largely taken from the original game and
remain the property of their rights holders.

Third-party components (Godot, the M.A.X. port, GUT, fonts) and their licences are listed in
[re-m.a.x/licenses/THIRD_PARTY_NOTICES.md](re-m.a.x/licenses/THIRD_PARTY_NOTICES.md); that
folder is also packed into every exported game.
