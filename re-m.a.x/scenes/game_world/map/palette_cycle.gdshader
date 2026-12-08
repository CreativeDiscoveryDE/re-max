shader_type canvas_item;
// Farbrotation wie im Original-M.A.X.
// TEXTURE enthält statt Farben Palettenindizes (Graustufe 0–255).
// Indizes innerhalb der Rotationsbereiche werden pro Schritt weitergeschoben,
// dann wird die Farbe aus der Palette geholt.

uniform sampler2D palette : filter_nearest;
uniform float steps_per_second = 8.0;   // 0 = keine Animation

// Rotationsbereiche: (Startindex, Anzahl Farben)
const int CYCLE_COUNT = 5;
const ivec2 CYCLES[CYCLE_COUNT] = {
	ivec2(96, 7),   // offenes Wasser, Gruppe 1
	ivec2(103, 7),  // offenes Wasser, Gruppe 2
	ivec2(110, 7),  // Wasser an der Küste
	ivec2(117, 6),  // Welle, die über den Strand läuft
	ivec2(123, 5)   // Gischt
};

void fragment() {
	int idx = int(texture(TEXTURE, UV).r * 255.0 + 0.5);
	int step = int(TIME * steps_per_second);
	for (int i = 0; i < CYCLE_COUNT; i++) {
		ivec2 c = CYCLES[i];
		if (idx >= c.x && idx < c.x + c.y) {
			idx = c.x + (idx - c.x + step) % c.y;
			break;
		}
	}
	COLOR = texelFetch(palette, ivec2(idx, 0), 0);
}
