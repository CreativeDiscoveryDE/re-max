shader_type canvas_item;
// Färbt eine Einheit ein:
//  1. Teamfarben-Teile (team_mask, Original-Palette 32–39) in der Farbe ihres Teams.
//  2. Leuchtende Teile (cycle_mask, Original-Palette 9–30): ihre Farben rotieren wie im
//     Original (World::InitColorCycles in klei1984/max) – z. B. die Lichter einer
//     arbeitenden Mining-Station. Die Farben kommen aus der Spielpalette (FRAMEPIC).
//  3. Wasserfarben (water_mask, Original-Palette 96–127): Farbe und Rotation wie das Wasser der
//     aktuellen Karte – so tarnen sich U-Boot und Truppentransporter auf jeder Welt.

uniform sampler2D team_mask : filter_nearest;
uniform vec4 team_color : source_color = vec4(0.63, 0.13, 0.13, 1.0);
uniform sampler2D cycle_mask : filter_nearest;      // R = Paletten-Index / 255, A = 1 wo rotiert
uniform sampler2D palette : filter_nearest;         // 256 × 1 Pixel, Spielpalette (game_palette.png)
uniform bool use_cycle = false;
uniform sampler2D water_mask : filter_nearest;      // R = Paletten-Index / 255, A = 1 wo Wasserfarbe
uniform sampler2D water_palette : filter_nearest;   // 256 × 1 Pixel, Palette der Karte
uniform bool use_water = false;
uniform vec4 tint = vec4(1.0, 1.0, 1.0, 1.0);       // abdunkeln, z. B. gemerkte Gebäude im Nebel

// Rotationsbereiche wie im Original: Anfang, Ende, Richtung (1 = rückwärts), Schritte pro Sekunde
const ivec4 RANGES[5] = ivec4[5](
	ivec4(9, 12, 0, 9), ivec4(13, 16, 1, 6), ivec4(17, 20, 1, 9), ivec4(21, 24, 1, 6), ivec4(25, 30, 1, 2));

// Wie palette_cycle.gdshader (Wasser der Karte), damit beide im Gleichschritt laufen
const ivec2 WATER_CYCLES[5] = ivec2[5](ivec2(96, 7), ivec2(103, 7), ivec2(110, 7), ivec2(117, 6), ivec2(123, 5));
const float WATER_STEPS_PER_SECOND = 8.0;

int water_index(int idx) {
	int step = int(TIME * WATER_STEPS_PER_SECOND);
	for (int i = 0; i < 5; i++) {
		ivec2 c = WATER_CYCLES[i];
		if (idx >= c.x && idx < c.x + c.y) {
			return c.x + (idx - c.x + step) % c.y;
		}
	}
	return idx;
}

int cycled_index(int idx) {
	for (int r = 0; r < 5; r++) {
		ivec4 range = RANGES[r];
		if (idx >= range.x && idx <= range.y) {
			int len = range.y - range.x + 1;
			int step = int(floor(TIME * float(range.w)));
			int pos = idx - range.x;
			pos = range.z == 1 ? pos - step : pos + step;
			return range.x + ((pos % len) + len) % len;
		}
	}
	return idx;
}

void fragment() {
	vec4 base = texture(TEXTURE, UV);
	vec4 mask = texture(team_mask, UV);
	// Abstufung etwas aufhellen, damit dunkle Teamfarben sichtbar bleiben
	vec3 tinted = team_color.rgb * (0.35 + mask.r * 0.9);
	vec3 rgb = mix(base.rgb, tinted, mask.a);
	if (use_cycle) {
		vec4 cyc = texture(cycle_mask, UV);
		if (cyc.a > 0.5) {
			int idx = cycled_index(int(round(cyc.r * 255.0)));
			rgb = texelFetch(palette, ivec2(idx, 0), 0).rgb;
		}
	}
	if (use_water) {
		vec4 wat = texture(water_mask, UV);
		if (wat.a > 0.5) {
			rgb = texelFetch(water_palette, ivec2(water_index(int(round(wat.r * 255.0))), 0), 0).rgb;
		}
	}
	COLOR = vec4(rgb, base.a) * tint;
}
