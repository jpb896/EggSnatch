// Sky dome that follows the camera, with a little band of cloud.
shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, depth_draw_never;

global uniform vec4 fog_tint;
uniform vec3 top : source_color = vec3(0.22, 0.5, 0.88);
varying vec3 col;

void vertex() {
	vec3 d = normalize(VERTEX);
	col = mix(fog_tint.rgb, top, smoothstep(0.02, 0.65, d.y));
	col = mix(col, vec3(1.0), COLOR.a * 0.75);
}

void fragment() {
	ALBEDO = col;
}
