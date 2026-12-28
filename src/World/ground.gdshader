shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://src/World/ground.gdshaderinc"

varying vec3 place;
varying vec3 up;

void vertex() {
	place = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	up = MODEL_NORMAL_MATRIX * NORMAL;
}

void fragment() {
	vec3 bent;
	paint_ground(place, normalize(up), ALBEDO, bent);
	NORMAL = normalize((VIEW_MATRIX * vec4(bent, 0.0)).xyz);
	ROUGHNESS = 0.95;
	SPECULAR = 0.2;
}
