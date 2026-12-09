// Seasonal grade for every terrain tile (art-direction §8): one shared material, no per-tile
// seasonal assets. Albedo is the vertex/instance colour; the season shifts it on top.
shader_type spatial;
render_mode diffuse_burley, specular_disabled;

// Strength of each seasonal effect, 0..1. SeasonLook sets them per season.
uniform float snow : hint_range(0.0, 1.0) = 0.0;
uniform float autumn : hint_range(0.0, 1.0) = 0.0;
uniform float spring : hint_range(0.0, 1.0) = 0.0;
// World height where snow is half-covering, and how wide the transition is.
uniform float snow_line = 2.0;
uniform float snow_band = 1.5;
// Snow that lies on flat ground whatever the height, so the lowlands are dusted too.
uniform float snow_floor : hint_range(0.0, 1.0) = 0.25;
uniform vec3 snow_color : source_color = vec3(0.93, 0.95, 0.97);
uniform vec3 autumn_color : source_color = vec3(0.80, 0.55, 0.16);
uniform vec3 spring_color : source_color = vec3(0.50, 0.72, 0.30);
// A final warm or cool wash over everything (art-direction §8: warmer autumn, cooler winter).
uniform vec3 grade_tint : source_color = vec3(1.0, 1.0, 1.0);

varying float world_y;
varying vec3 world_normal;

void vertex() {
	world_y = (MODEL_MATRIX * vec4(VERTEX, 1.0)).y;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 c = COLOR.rgb;
	// Green cover: leafy ground. Water (blue-led) and bare rock or earth (red-led) are left alone.
	float green = smoothstep(0.0, 0.08, c.g - max(c.r, c.b) + 0.03);
	float water = smoothstep(0.0, 0.06, c.b - c.r);
	float lum = dot(c, vec3(0.3, 0.5, 0.2));
	// Dark conifer green still turns: lift the target so it reads as turning leaf, not dark olive.
	c = mix(c, autumn_color * (0.4 + lum * 1.6), autumn * green * 0.6);
	c = mix(c, mix(c, spring_color, 0.45), spring * green);
	float up = smoothstep(0.35, 0.85, world_normal.y);
	float height_cover = smoothstep(snow_line - snow_band, snow_line + snow_band, world_y);
	float cover = snow * clamp(max(height_cover, snow_floor), 0.0, 1.0) * up * (1.0 - 0.8 * water);
	c = mix(c, snow_color, cover);
	ALBEDO = c * grade_tint;
	ROUGHNESS = 1.0;
}
