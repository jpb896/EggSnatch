// The shimmering gate in front of a biome you can't enter yet.
shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, blend_mix, depth_draw_never;

uniform vec3 color : source_color = vec3(1.0);

void fragment() {
	float stripes = step(0.5, fract((UV.x * 24.0 + UV.y * 2.0) + TIME * 0.35));
	ALBEDO = color;
	ALPHA = mix(0.2, 0.5, stripes);
}
