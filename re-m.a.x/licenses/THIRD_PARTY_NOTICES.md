# Licences and third-party notices

re-m.a.x is a fan remake of *M.A.X.: Mechanized Assault & Exploration* built with the
Godot Engine. This file lists everything in the project that was not written by the
re-m.a.x authors, the licence it comes under and where its licence text is.
All licence texts are in this folder (`licenses/`), which is also packed into every
exported game.

## re-m.a.x itself

The source code, scenes, tools and the project's own artwork (game icon, launch pad and
satellite rocket graphics, menu background, Blender files) are licensed under the
**MIT License**, Copyright (c) 2026 CreativeDiscoveryDE – see `LICENSE.txt`
(the same text as `LICENSE` in the repository root).

## Original game – not included

*M.A.X.: Mechanized Assault & Exploration* is © 1996 Interplay Productions.
M.A.X. and Interplay are trademarks of their respective owners. re-m.a.x is not
affiliated with or endorsed by them.

- No graphics, sounds, music, films or maps of the original game are part of this
  repository or of the exported game. On first start the game reads them from the
  player's own installation (Steam, GOG or CD) and keeps them in a local pack.
- The unit, building and menu texts in `resources/locales/` are largely taken from the
  original game (English, German, French and Italian versions), partly via the
  `language.json` of the M.A.X. Port below. These texts remain the property of their
  rights holders. Texts marked "eigene Übersetzung" in the `.po` files were written for
  re-m.a.x.
- Game rules and numbers (unit values, combat, economy) follow the original game; many
  of them were looked up in the reconstructed source code of the M.A.X. Port.

## Software

| Component | Used for | Licence | Licence text |
|---|---|---|---|
| [Godot Engine](https://godotengine.org) 4.7 | game engine (in every export) | MIT (Expat), Copyright (c) 2014-present Godot Engine contributors, (c) 2007-2014 Juan Linietsky, Ariel Manzur | `Godot-LICENSE.txt`; Godot's own third-party components (FreeType, HarfBuzz, …) in `Godot-COPYRIGHT.txt` |
| [M.A.X. Port](https://github.com/klei1984/max) by klei1984 | MVE film format (`scripts/media/mve_decoder.gd` follows `src/mvelib32.c`, DELTA table taken from there), reconstructed rules referenced in code comments, Spanish and Russian texts and parts of the French and Italian texts (`language.json`) | MIT, Copyright (c) 2020-2026 M.A.X. Port Team | `klei1984-max-LICENSE.txt` |
| [GUT](https://github.com/bitwes/Gut) (`addons/gut/`) | unit tests – development only, not in the exported game | MIT, Copyright (c) 2018 Tom "Butch" Wesley; its fonts under SIL OFL 1.1 | `addons/gut/LICENSE.md`, `addons/gut/fonts/OFL.txt` |

## Fonts

| Font | Files | Licence | Licence text |
|---|---|---|---|
| [Rokkitt](https://github.com/googlefonts/RokkittFont) (Bold, menus and titles) | `assets/fonts/Rokkitt-VariableFont_wght.ttf`, used via `rokkitt_bold.tres` | SIL Open Font License 1.1, Copyright 2016 The Rokkit Project Authors | `Rokkitt-OFL.txt` |
| [Roboto Slab](https://github.com/googlefonts/robotoslab) | `assets/fonts/RobotoSlab-VariableFont_wght.ttf`, `assets/fonts/map/RobotoSlab-MSDF.ttf` (same file, imported as MSDF) | Apache License 2.0, Copyright 2018 The Roboto Slab Project Authors | `Godot-COPYRIGHT.txt`, section "Apache-2.0" |
| [Hack](https://github.com/source-foundry/Hack) 3.003 | `assets/fonts/Hack-Regular.ttf`, `Hack-Bold.ttf`, `Hack-BoldItalic.ttf` | MIT, Copyright 2018 Source Foundry Authors; based on Bitstream Vera Sans Mono, Copyright 2003 Bitstream Inc. (Bitstream Vera License) | `Hack-LICENSE.txt` |
| [Russo One](https://fonts.google.com/specimen/Russo+One) | `blender/RussoOne-Regular.ttf` – logo source only, not in the game | SIL Open Font License 1.1, Copyright (c) 2011-2012 Jovanny Lemonad | `blender/OFL-RussoOne.txt` |
