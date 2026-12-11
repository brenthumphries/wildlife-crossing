# geo_overrides

Per-sub-area inputs to `tools/geo_build.py` that the raw data cannot supply (C51).
One file per sub-area, `sub_area_<n>.json`. Only Bow Valley (7) has one; the other
sub-areas get theirs when they unlock.

| Key | What it does |
|---|---|
| `window` | `centre_lat`, `centre_lon`, `cols`, `rows`, `centred_on`: replaces the default 80 x 50 window from `WINDOWS` in `geo_build.py`. |
| `towns` | `name`, `lat`, `lon`, `radius_km`: the hex under the point becomes `urban` (the nearest free hex if a road, river or railway already holds it), grown through neighbours with at least `RULES["town_built_share"]` built-up land cover, within the radius. 100 m land cover misses small towns such as Lake Louise. |
| `reference_points` | `label`, `tile`, `lat`, `lon`, optional `tolerance_hexes` with a `tolerance_reason`: known positions the derived map must honour. The build fails if the nearest hex of `tile` is further than the tolerance (default `reference_tolerance_hexes`). |
| `crossing_sites` | `id`, `label`, `hazard_type`, `lat`, `lon`, `site_basis` (`real` or `inferred`), `site_source`, `connectivity_note`, optional `search_radius` and `span_through`: each becomes a segment in `game/data/segments.json` (see `docs/data-schemas.md` §5). |

Rules:

- Coordinates are public positions of towns, stations, interchanges and crossing
  structures, written here by hand with their source. They are facts, not data
  copied from a licensed dataset. Never take them from OpenStreetMap.
- Town names here are the settler names of municipalities. No Indigenous place names or
  territories (cultural-advisor gate, roadmap Phase 5).
- Say `inferred` whenever a site's position is not documented. Say how it was placed in
  `site_source`.
- Rerun `~/wildlife-sprint/venv/bin/python tools/geo_build.py --only <n>` after any edit.
  Never hand-edit the generated world file or segments.
