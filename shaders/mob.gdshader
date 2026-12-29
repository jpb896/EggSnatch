// Creatures, players and eggs. The walk cycle and breathing run here, so a
// standing pet costs the CPU nothing.
// UV = (pivot height, swing direction) for legs and arms, UV2.x = pivot depth.
shader_type spatial;
render_mode unshaded, cull_back, shadows_disabled;

global uniform vec4 fog_tint;
global uniform float fog_far;
instance uniform vec4 mutation = vec4(1.0, 1.0, 1.0, 0.0); // rgb tint, a = strength
instance uniform vec4 pose = vec4(0.0, 0.0, 0.0, 0.0); // phase, swing, breathing, flash

varying vec3 col;
varying float fog;

void vertex() {
	float a = sin(pose.x) * pose.y * UV.y;
	float c = cos(a);
	float s = sin(a);
	float y = VERTEX.y - UV.x;
	float z = VERTEX.z - UV2.x;
	VERTEX.y = UV.x + y * c - z * s;
	VERTEX.z = UV2.x + y * s + z * c;
	VERTEX.y *= 1.0 + sin(TIME * 2.6 + pose.x) * 0.035 * pose.z;
	vec3 m = mutation.rgb;
	float shimmer = 0.5 + 0.5 * sin(TIME * 3.0 + VERTEX.y * 5.0 + VERTEX.x * 3.0);
	vec3 base = COLOR.rgb;
	float grey = dot(base, vec3(0.35, 0.45, 0.2));
	col = mix(base, m * (0.35 + grey * 0.85), mutation.a * 0.6) + m * shimmer * mutation.a * 0.14;
	col = mix(col, vec3(1.0), pose.w);
	fog = smoothstep(0.5, 0.96, length((MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz) / fog_far);
}

void fragment() {
	ALBEDO = mix(col, fog_tint.rgb, fog);
}
