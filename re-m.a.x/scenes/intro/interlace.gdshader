shader_type canvas_item;
// Bild des MVE-Videos: TEXTURE enthält je Punkt den Palettenindex (R8), palette_tex die 256 Farben.
// Dazu der Zeilensprung wie die Interplay-Videos der 90er: jede Videozeile doppelt so hoch, die
// untere Hälfte dunkel. Weiche Kanten, damit die Streifen auch bei 1080p/1440p (nicht ganzzahlig)
// gleichmäßig bleiben.

uniform sampler2D palette_tex : filter_nearest;
uniform float rows = 320.0;        // Zeilen des Videos
uniform float dark = 0.0;          // Helligkeit der Zwischenzeile (0 = schwarz)
uniform float boost = 1.12;        // helle Zeilen etwas anheben, sonst wirkt das Bild zu dunkel

void fragment() {
	float index = texture(TEXTURE, UV).r * 255.0;
	vec3 c = texture(palette_tex, vec2((index + 0.5) / 256.0, 0.5)).rgb;
	float f = fract(UV.y * rows);
	float gap = smoothstep(0.42, 0.52, f) - smoothstep(0.92, 1.0, f);
	COLOR = vec4(c * mix(boost, dark, gap), 1.0);
}
