# Third-Party Notices

Wildlife Crossing incorporates third-party software. This file reproduces the
notices those components require. It is separate from `LICENSE` (which covers
Wildlife Crossing's own source code) and `LICENSE-ASSETS` (which covers this
project's original non-code material).

The MIT License requires its notice to be included "in all copies or
substantial portions of the Software", and the Godot engine is statically
linked into every exported executable.

**That obligation is discharged primarily by the in-game credits screen**
(`game/scripts/ui/credits_screen.gd`, reachable from the title menu or `F1`
in play), which renders every attribution and full licence text from inside the
binary and therefore cannot be separated from it.

This file is the second copy, and is still shipped beside every release by CI.
Keep it accurate: it is what a distributor, packager or reviewer reads without
launching the game.

---

## Components shipped inside released binaries

### Godot Engine 4.6.3-stable

Wildlife Crossing is built with Godot and exported using Godot's official
export templates. Each exported executable statically includes the engine.

Website: <https://godotengine.org>
License: MIT

```
Copyright (c) 2014-present Godot Engine contributors (see AUTHORS.md).
Copyright (c) 2007-2014 Juan Linietsky, Ariel Manzur.

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

#### Godot's own third-party components

The Godot engine bundles further third-party libraries — among them FreeType,
Brotli, ENet, mbedTLS, miniupnpc, Thorvg and zlib — several of which carry
their own attribution requirements. Godot aggregates all of these in its
`COPYRIGHT.txt`, published with each release at
<https://github.com/godotengine/godot/blob/master/COPYRIGHT.txt>.

Rather than duplicating that file (which changes between engine versions),
every Godot binary exposes it at runtime:

| Call | Returns |
|------|---------|
| `Engine.get_license_text()` | Godot's MIT licence text |
| `Engine.get_copyright_info()` | Per-component copyright and licence entries |
| `Engine.get_license_info()` | Full text of every bundled licence |

**This is what the credits screen does.** `CreditsScreen.build_document()`
generates the attribution and licence-text sections from these calls rather than
from a hand-maintained list, so it cannot drift when the engine is upgraded — on
4.6.3-stable that is 99 components across 19 distinct licences, which no
hand-written list would survive a version bump. `credits_screen_test.gd` asserts
both that the engine data still has the expected shape and that Godot's
copyright actually reaches the rendered output.

---

## Components used in development only

These are present in the repository but are **not** included in released
binaries. `game/export_presets.cfg` sets `exclude_filter="addons/gut/*,tests/*"`
on every preset, which keeps them out of the exported `.pck`.

If that exclude filter is ever removed, these notices move to the section above.

### GUT (Godot Unit Testing) 9.6.0

Vendored at `game/addons/gut/`. Used to run the test suite.

Website: <https://github.com/bitwes/Gut>
License: MIT — full text at `game/addons/gut/LICENSE.md`

```
Copyright (c) 2018 Tom "Butch" Wesley

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

### Fonts bundled with GUT

GUT ships three typefaces used by its test-output panel, all under the SIL Open
Font License 1.1. Full text at `game/addons/gut/fonts/OFL.txt`.

```
Copyright (c) 2009, Mark Simonson (http://www.ms-studio.com, mark@marksimonson.com),
with Reserved Font Name Anonymous Pro.
```

The three families present are **Anonymous Pro**, **Courier Prime** and
**Lobster Two**. Note that GUT's bundled `OFL.txt` carries only the Anonymous
Pro copyright statement above — it does not include copyright lines for Courier
Prime or Lobster Two. If this project ever ships those typefaces (it currently
does not, since `addons/` is excluded from export), their upstream copyright
statements must be sourced and added here first.

OFL Reserved Font Names may not be used for modified versions of these fonts.

### Blender 5.3 (art tool, not shipped)

Every 3D model, the eight species sprite sheets and the app icons and splash were
generated by scripts that run inside Blender 5.3 (`game/assets/source/blender/generate_*.py`,
driven by `tools/blender_export.py`, `tools/species_sprites.py` and `tools/make_icons.py`).
Blender is a development tool: it is not in the repository and not in any exported binary.

Blender's own licence file (`Contents/Resources/text/license/license.md` in the
installed app, read 2026-12-09) states that Blender is released under the GNU General
Public License, version 3 or later, `© 2011-2026 Blender Foundation`. The same text
says the output of running a covered work is covered by the licence only if that
output, given its content, constitutes a covered work. The models and sprites are
generated meshes and renders; they contain no Blender code or Blender-supplied assets
(the scripts build from primitives with vertex colour and use no Blender asset library,
HDRI, font or texture), so they are original material under `LICENSE-ASSETS`.

Open question for the product owner, not decided here: the generator scripts `import bpy`
and are published in this repository under the MIT licence. Whether a script that
imports Blender's Python API must itself be GPL is a legal question this file does not
answer.

---

## Geography source data (fetched by `tools/geo_fetch.py`, not committed)

ADR 0025 derives the sub-area maps and the corridor world map from the sources
below. `tools/geo_fetch.py` downloads them to a cache **outside the repository**
(`~/wildlife-sprint/cache/geo/`); `tools/geo_sources.json` records each URL,
licence and SHA-256 checksum. None of the raw data is committed and none of it
is in an exported binary. What ships is **derived data in `game/data/`** (hex
elevation, land-cover class, water and road flags), so the attribution
obligations below attach to that derived data and travel with it. Licence texts
were read from the publisher on 2026-12-08. No OpenStreetMap or other ODbL or
share-alike data is used.

### Copernicus DEM GLO-90 (elevation)

Source: <https://registry.opendata.aws/copernicus-dem/> (COG tiles, 2021 release)
License: Licence for COP-DEM-GLO-90-F, "Global 90m Full, Free & Open". Full
text: <https://dataspace.copernicus.eu/sites/default/files/media/files/2025-06/copernicus_contributing_mission_data_access_v2_cop_dem_licenses.pdf>
(Article 4 grants reproduction, distribution, communication to the public and
adaptation; Article 5 makes it free of charge).

Attribution, as published (Article 6a):

```
© DLR e.V. 2010-2014 and © Airbus Defence and Space GmbH 2014-2018 provided under COPERNICUS by the European Union and ESA; all rights reserved.
```

Where the data are adapted or modified (Article 6b) the notice reads
"produced using Copernicus WorldDEM-90" followed by the same text. Article 6c
requires this sentence in any notice covering distribution of the data or a
derivative: "The organisations in charge of the Copernicus programme by law or
by delegation do not incur any liability for any use of the Copernicus
WorldDEM-90". Article 6d forbids implying official endorsement.

Obligation on derived data: **hex elevations in `game/data/` carry the 6b notice
and the 6c sentence.** This is an attribution-and-disclaimer term that sits
beside CC0 for that data. It is flagged for the product owner (see the C48
notes) and the CC0 statement for `game/data/` should say so.

### Copernicus Global Land Service Land Cover 100 m (land cover)

Source: <https://zenodo.org/records/3939050> (collection 3, epoch 2019, v3.0.1,
discrete classification map; DOI 10.5281/zenodo.3939050)
License: Creative Commons Attribution 4.0 International (CC BY 4.0) —
<https://creativecommons.org/licenses/by/4.0/>

Attribution (the publisher's record gives the creators and DOI; this is the
data citation built from them):

```
Buchhorn, M.; Smets, B.; Bertels, L.; De Roo, B.; Lesiv, M.; Tsendbazar, N.-E.;
Herold, M.; Fritz, S. (2020): Copernicus Global Land Service: Land Cover 100m:
collection 3: epoch 2019: Globe. Zenodo. https://doi.org/10.5281/zenodo.3939050
```

Obligation on derived data: CC BY 4.0 requires credit, a link to the licence and
an indication that changes were made. Land-cover classes in `game/data/` are a
resampled, reclassified adaptation: say so wherever the credit appears. CC BY 4.0
forbids adding legal terms that restrict others, which is compatible with
releasing the derived data under CC0 only if the credit is kept; flagged for the
product owner.

### Natural Earth (rivers, lakes, roads, railways, state and province boundaries)

Source: <https://www.naturalearthdata.com/> (1:10m physical and cultural vectors:
`ne_10m_rivers_lake_centerlines`, `ne_10m_rivers_north_america`, `ne_10m_lakes`,
`ne_10m_roads`, `ne_10m_railroads`, `ne_10m_admin_1_states_provinces`)
License: Public domain — <https://www.naturalearthdata.com/about/terms-of-use/>

Terms, as published: "All versions of Natural Earth raster + vector map data
found on this website are in the public domain. You may use the maps in any
manner, including modifying the content and design, electronic dissemination,
and offset printing. ... Crediting the authors is unnecessary." The publisher
suggests, for those who wish to cite: "Made with Natural Earth. Free vector and
raster map data @ naturalearthdata.com."

No obligation on derived data. The in-game credits may carry the courtesy line.

### What these sources lose

- Roads and railways come from Natural Earth at 1:10m scale, so minor roads,
  logging roads and trails are absent; only primary routes appear. Canada's
  National Road Network and US TIGER are finer but were not fetched in this item.
- Rivers and lakes at 1:10m omit small streams and ponds. HydroRIVERS and the
  national hydrography datasets are finer but were not fetched.
- Copernicus DEM is a surface model (includes forest canopy), so forested
  ridges read a few metres high; at about 1 km per hex this is negligible.

---

## Maintenance

Update this file whenever a dependency is added, removed, or upgraded:

- Adding an addon under `game/addons/` — add a notice, and state whether the
  export presets exclude it.
- Upgrading Godot — update the version heading. The MIT text itself is stable.
- Adding third-party art, audio, or fonts to `game/assets/` — add a notice
  here. Those files are **not** covered by `LICENSE-ASSETS`, which applies only
  to original work by Brent Humphries.

See [ADR 0012](docs/adr/0012-godot-and-gut-version-pin.md) for the version pin
these notices track, and [ADR 0017](docs/adr/0017-licensing.md) for the
licensing decision itself.
