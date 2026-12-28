extends MeshInstance3D

# Small health bar that always faces the camera. Used above units and buildings.

const SHADER_CODE := "
shader_type spatial;
render_mode unshaded, shadows_disabled, cull_disabled;
uniform float ratio = 1.0;
void vertex() {
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
}
void fragment() {
	vec3 full = mix(vec3(0.85, 0.2, 0.15), vec3(0.3, 0.8, 0.3), smoothstep(0.25, 0.65, ratio));
	ALBEDO = UV.x <= ratio ? full : vec3(0.08);
}"


func _init(width: float = 1.1) -> void:
	var quad := QuadMesh.new()
	quad.size = Vector2(width, 0.13)
	mesh = quad
	var shader := Shader.new()
	shader.code = SHADER_CODE
	var mat := ShaderMaterial.new()
	mat.shader = shader
	material_override = mat
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func set_ratio(ratio: float) -> void:
	(material_override as ShaderMaterial).set_shader_parameter("ratio", ratio)
