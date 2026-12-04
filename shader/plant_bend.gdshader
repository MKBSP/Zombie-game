// Weeds and bushes (scripts/3d/plants.gd): drawn as MultiMeshes, each
// instance bent away from whoever walks through it or whatever shot near it.
// INSTANCE_CUSTOM.rb = the push, in world XZ (plants.gd sets and decays it);
// the bend grows with the square of height, so roots stay put. Plus a slow sway.
shader_type spatial;
render_mode cull_disabled;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap;
uniform bool use_tex = false;
uniform vec4 albedo : source_color = vec4(1.0);
uniform float push_m = 0.6;   // how far the top of a 1 m plant moves at full push
uniform float wind_m = 0.03;  // sway at 1 m up

void vertex() {
	vec3 world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float h = max(world.y - MODEL_MATRIX[3].y, 0.0);
	vec3 push = vec3(INSTANCE_CUSTOM.r, 0.0, INSTANCE_CUSTOM.b) * push_m;
	vec3 sway = vec3(sin(TIME * 1.7 + world.x * 0.6), 0.0, cos(TIME * 1.3 + world.z * 0.6)) * wind_m;
	VERTEX += inverse(mat3(MODEL_MATRIX)) * ((push + sway) * h * h);
}

void fragment() {
	vec4 c = albedo;
	if (use_tex) {
		c *= texture(albedo_tex, UV);
	}
	ALBEDO = c.rgb;
	ALPHA = c.a;
	ALPHA_SCISSOR_THRESHOLD = 0.5;
	ROUGHNESS = 0.9;
}
