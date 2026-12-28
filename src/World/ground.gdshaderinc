// The look of the ground on every map, worked out from world position, so nothing needs UVs.
// Used by ground.gdshader and put into Terrain3D's own shader by ground_painter.gd.
//
// ground_mask covers the map: red is forest floor, green is bare earth, blue is large, soft
// noise that breaks up the grass. Slopes too steep to walk on are rock.

uniform sampler2D grass_texture : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grass_relief : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D litter_texture : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D litter_relief : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D dirt_texture : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D dirt_relief : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_texture : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_relief : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D ground_mask : filter_linear, repeat_enable;
uniform float ground_mask_half = 48.0; // metres from the centre to the edge of the mask

const vec3 GRASS_FRESH = vec3(0.62, 0.92, 0.42);
const vec3 GRASS_DRY = vec3(1.05, 1.0, 0.5);

vec3 ground_relief(sampler2D relief, vec2 uv, vec2 dx, vec2 dy) {
	vec2 slope = textureGrad(relief, uv, dx, dy).rg * 2.0 - 1.0;
	return vec3(slope.x, 0.0, -slope.y);
}

// place and up are in world space; bent is the surface direction with the relief added.
void paint_ground(vec3 place, vec3 up, out vec3 color, out vec3 bent) {
	vec4 mask = texture(ground_mask, place.xz / (ground_mask_half * 2.0) + 0.5);
	vec2 uv = place.xz / 5.0;
	vec2 dx = dFdx(uv);
	vec2 dy = dFdy(uv);

	// The same picture again, turned and larger, hides the repetition.
	const mat2 turn = mat2(vec2(0.31, 0.19), vec2(-0.19, 0.31));
	vec3 grass = textureGrad(grass_texture, uv, dx, dy).rgb;
	vec3 broad = textureGrad(grass_texture, turn * uv, turn * dx, turn * dy).rgb;
	float height = dot(grass, vec3(0.33));
	grass = mix(grass, broad, 0.45);
	// The original has pink dead leaves in it: pull everything towards its green.
	grass = mix(vec3(dot(grass, vec3(0.3, 0.6, 0.1))), grass, 0.6);
	color = grass * mix(GRASS_FRESH, GRASS_DRY, smoothstep(0.35, 0.8, mask.b));
	vec3 relief = ground_relief(grass_relief, uv, dx, dy);

	// Tufts and patches of grass reach into the other layers, so the borders are ragged.
	float patches = textureLod(ground_mask, place.xz / 13.0 + 0.5, 0.0).b - 0.5;
	float ragged = (height - 0.3) * 1.4 + patches * 0.9;
	float litter = smoothstep(0.15, 0.7, mask.r - ragged * 0.55) * 0.92;
	float dirt = smoothstep(0.2, 0.75, mask.g - ragged * 0.6) * 0.92;
	float rock = smoothstep(0.85, 0.76, up.y + (height - 0.3) * 0.1);
	if (litter > 0.0) {
		color = mix(color, textureGrad(litter_texture, uv, dx, dy).rgb * vec3(0.5, 0.52, 0.62), litter);
		relief = mix(relief, ground_relief(litter_relief, uv, dx, dy), litter);
	}
	if (dirt > 0.0) {
		color = mix(color, textureGrad(dirt_texture, uv, dx, dy).rgb * vec3(0.62, 0.64, 0.62), dirt);
		relief = mix(relief, ground_relief(dirt_relief, uv, dx, dy), dirt);
	}
	bent = up + relief * 0.8;
	if (rock > 0.0) {
		// Projected from the side, so that it does not stretch down the cliff.
		vec2 side = abs(up.x) > abs(up.z) ? place.zy : place.xy;
		side /= 6.0;
		color = mix(color, textureLod(rock_texture, side, log2(max(length(dx), length(dy)) * 853.0)).rgb * vec3(0.8, 0.8, 0.82), rock);
		vec2 crack = textureLod(rock_relief, side, log2(max(length(dx), length(dy)) * 853.0)).rg * 2.0 - 1.0;
		bent = mix(bent, up + vec3(crack.x, crack.y, crack.x) * 0.9, rock);
	}
	color *= mix(0.86, 1.1, mask.b);
	bent = normalize(bent);
}
