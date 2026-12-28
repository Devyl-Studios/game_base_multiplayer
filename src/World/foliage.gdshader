shader_type spatial;
render_mode cull_disabled, diffuse_lambert_wrap, specular_disabled;

// Leaves on flat cards, see tools/make_trees.py. Vertex colour: red is how much light gets
// that deep into the crown, green how far it sways in the wind.

uniform sampler2D albedo_texture : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform vec4 tint : source_color = vec4(1.0);
uniform float wind = 0.09;

varying vec3 crown_normal;

void vertex() {
	vec3 place = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float gust = sin(TIME * 0.9 + place.x * 0.35 + place.z * 0.25);
	float flutter = sin(TIME * 2.7 + place.x * 2.1 + place.y * 1.7 + place.z * 1.3) * 0.3;
	VERTEX.xz += vec2(gust + flutter, gust * 0.5 - flutter) * wind * COLOR.g * COLOR.g;
	crown_normal = (MODELVIEW_NORMAL_MATRIX * NORMAL);
}

void fragment() {
	vec4 leaf = texture(albedo_texture, UV);
	// Averaging makes distant leaves see-through; raise them again so far trees stay full.
	vec2 texel = UV * vec2(textureSize(albedo_texture, 0));
	float level = max(0.0, 0.5 * log2(max(dot(dFdx(texel), dFdx(texel)), dot(dFdy(texel), dFdy(texel)))));
	ALPHA = clamp(leaf.a * (1.0 + level * 0.3), 0.0, 1.0);
	ALPHA_SCISSOR_THRESHOLD = 0.4;
	ALBEDO = leaf.rgb * tint.rgb * COLOR.r * 1.35;
	NORMAL = normalize(crown_normal); // the same for both sides of a card
	ROUGHNESS = 0.95;
	BACKLIGHT = leaf.rgb * 0.35;
}
