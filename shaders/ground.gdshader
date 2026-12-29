// Ground, fences and scenery. No lights and no shadows: shading is baked into
// vertex colours, and the roughness texture drives one cheap sun glint.
shader_type spatial;
render_mode unshaded, cull_back, shadows_disabled;

uniform sampler2D albedo_tex : source_color, filter_nearest_mipmap, repeat_enable;
uniform sampler2D rough_tex : filter_nearest_mipmap, repeat_enable;
global uniform vec4 fog_tint;
global uniform float fog_far;

varying vec3 tint;
varying float fog;
varying float glint;

void vertex() {
	tint = COLOR.rgb;
	vec3 world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 view = normalize(CAMERA_POSITION_WORLD - world);
	vec3 half_way = normalize(view + vec3(0.36, 0.56, -0.74));
	glint = pow(max(dot(NORMAL, half_way), 0.0), 14.0);
	fog = smoothstep(0.5, 0.96, distance(CAMERA_POSITION_WORLD, world) / fog_far);
}

void fragment() {
	float shine = 1.0 - texture(rough_tex, UV).r;
	vec3 c = texture(albedo_tex, UV).rgb * tint + shine * glint * 0.55;
	ALBEDO = mix(c, fog_tint.rgb, fog);
}
