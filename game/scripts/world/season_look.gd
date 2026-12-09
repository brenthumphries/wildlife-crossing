## The sun, sky and terrain-grade settings for each season, and the quality tiers for them.
class_name SeasonLook
extends RefCounted

## Lighting quality: full has a sun shadow, low (chosen on mobile) has none.
enum Quality { FULL, LOW }

## Seconds a change of season takes to blend.
const BLEND_SECONDS := 1.5
## Fraction of the terrain's height range where snow is half-covering in winter and, as a dusting, in autumn.
const SNOW_LINE_FRACTION := 0.55
const SNOW_BAND_FRACTION := 0.25

## One entry per `SeasonManager` season. Warm and soft in every season (art-direction §1).
## sun_pitch is degrees below the horizon: higher summer sun, lower winter sun.
const LOOKS := {
	"spring": {
		"sun_color": Color(1.0, 0.96, 0.88), "sun_energy": 0.7, "sun_pitch": -52.0,
		"ambient_color": Color(0.90, 0.92, 0.84), "ambient_energy": 0.42,
		"sky": Color("#F1ECD6"), "snow": 0.0, "autumn": 0.0, "spring": 1.0,
		"tint": Color(1.0, 1.0, 0.98),
	},
	"summer": {
		"sun_color": Color(1.0, 0.95, 0.84), "sun_energy": 0.72, "sun_pitch": -58.0,
		"ambient_color": Color(0.92, 0.88, 0.78), "ambient_energy": 0.4,
		"sky": Color("#F3EAD0"), "snow": 0.0, "autumn": 0.0, "spring": 0.0,
		"tint": Color(1.0, 0.99, 0.95),
	},
	"fall": {
		"sun_color": Color(1.0, 0.86, 0.68), "sun_energy": 0.68, "sun_pitch": -40.0,
		"ambient_color": Color(0.94, 0.84, 0.72), "ambient_energy": 0.42,
		"sky": Color("#EFDCC0"), "snow": 0.0, "autumn": 1.0, "spring": 0.0,
		"tint": Color(1.03, 0.98, 0.92),
	},
	"winter": {
		"sun_color": Color(0.96, 0.95, 0.92), "sun_energy": 0.6, "sun_pitch": -30.0,
		"ambient_color": Color(0.82, 0.86, 0.92), "ambient_energy": 0.5,
		"sky": Color("#E4E8EA"), "snow": 1.0, "autumn": 0.0, "spring": 0.0,
		"tint": Color(0.95, 0.98, 1.03),
	},
}
const DEFAULT_SEASON := "summer"

## The look for `season`; an unknown name gets the summer look.
static func look_for(season: String) -> Dictionary:
	return LOOKS.get(season, LOOKS[DEFAULT_SEASON])

## Mobile builds start on the low tier (no shadow); desktop on full.
static func default_quality() -> Quality:
	return Quality.LOW if OS.has_feature("mobile") else Quality.FULL

## The quality a `--lighting=full|low` launch arg asks for, else `default_quality()`.
static func quality_from_args(args: PackedStringArray) -> Quality:
	for arg in args:
		if arg == "--lighting=full":
			return Quality.FULL
		if arg == "--lighting=low":
			return Quality.LOW
	return default_quality()

## Whether the sun casts a shadow at `quality`.
static func shadows_at(quality: Quality) -> bool:
	return quality == Quality.FULL

## Blend two looks: `t` 0 is `a`, 1 is `b`. Colours and numbers interpolate.
static func blend(a: Dictionary, b: Dictionary, t: float) -> Dictionary:
	var out := {}
	for key: String in a:
		out[key] = a[key].lerp(b[key], t) if a[key] is Color else lerpf(a[key], b[key], t)
	return out
