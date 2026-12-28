shader_type spatial;
render_mode cull_disabled;

// Repaints the cloth of a character in its team's colour: every texel near cloth_hue gets
// team_hue instead, keeping its shading. Hues run from 0 to 1.
uniform sampler2D albedo_texture : source_color, filter_linear_mipmap;
uniform vec4 albedo : source_color = vec4(1.0);
uniform float roughness = 1.0;
uniform float cloth_hue = 0.0;
uniform float team_hue = 0.6;
uniform bool paint_all = false; // for parts that are team-coloured as a whole, like a shield
const float HUE_RANGE = 0.05;

vec3 to_hsv(vec3 c) {
	vec4 p = mix(vec4(c.bg, -1.0, 2.0 / 3.0), vec4(c.gb, 0.0, -1.0 / 3.0), step(c.b, c.g));
	vec4 q = mix(vec4(p.xyw, c.r), vec4(c.r, p.yzx), step(p.x, c.r));
	float d = q.x - min(q.w, q.y);
	return vec3(abs(q.z + (q.w - q.y) / (6.0 * d + 1e-6)), d / (q.x + 1e-6), q.x);
}

vec3 to_rgb(vec3 c) {
	vec3 p = abs(fract(c.xxx + vec3(1.0, 2.0 / 3.0, 1.0 / 3.0)) * 6.0 - 3.0);
	return c.z * mix(vec3(1.0), clamp(p - 1.0, 0.0, 1.0), c.y);
}

void fragment() {
	vec3 color = texture(albedo_texture, UV).rgb * albedo.rgb;
	vec3 hsv = to_hsv(pow(color, vec3(1.0 / 2.2)));
	float away = abs(fract(hsv.x - cloth_hue + 0.5) - 0.5);
	if (paint_all) {
		color = pow(to_rgb(vec3(team_hue, max(hsv.y, 0.6), min(hsv.z * 1.2, 1.0))), vec3(2.2));
	} else if (away < HUE_RANGE && hsv.y > 0.5) {
		color = pow(to_rgb(vec3(team_hue, min(hsv.y, 0.8), min(hsv.z * 1.15, 1.0))), vec3(2.2));
	}
	ALBEDO = color;
	ROUGHNESS = roughness;
}
