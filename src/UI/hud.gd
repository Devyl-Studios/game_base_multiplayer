extends Control

# AoE-style player HUD:
# - Bottom selection panel shows unit vitals when a unit is clicked
# - Shows own / enemy + the cosmetic player name
# - Circular minimap in the bottom-right shows units as coloured dots
# - Villagers get a build menu of placeable structures

@onready var selection_panel: PanelContainer = $BottomBar/SelectionPanel
@onready var unit_name_label: Label = $BottomBar/SelectionPanel/Margin/VBox/NameRow/UnitName
@onready var owner_label: Label = $BottomBar/SelectionPanel/Margin/VBox/NameRow/OwnerLabel
@onready var unit_class_label: Label = $BottomBar/SelectionPanel/Margin/VBox/NameRow/UnitClass
@onready var health_bar: ProgressBar = $BottomBar/SelectionPanel/Margin/VBox/HealthRow/HealthBar
@onready var health_label: Label = $BottomBar/SelectionPanel/Margin/VBox/HealthRow/HealthText
@onready var attack_label: Label = $BottomBar/SelectionPanel/Margin/VBox/StatsBlock/StatsGrid/AttackValue
@onready var armor_label: Label = $BottomBar/SelectionPanel/Margin/VBox/StatsBlock/StatsGrid/ArmorValue
@onready var pierce_label: Label = $BottomBar/SelectionPanel/Margin/VBox/StatsBlock/StatsGrid/PierceValue
@onready var range_label: Label = $BottomBar/SelectionPanel/Margin/VBox/StatsBlock/StatsGrid/RangeValue
@onready var stats_block: VBoxContainer = $BottomBar/SelectionPanel/Margin/VBox/StatsBlock
@onready var health_row: HBoxContainer = $BottomBar/SelectionPanel/Margin/VBox/HealthRow
@onready var name_row: HBoxContainer = $BottomBar/SelectionPanel/Margin/VBox/NameRow
@onready var build_menu: VBoxContainer = $BottomBar/SelectionPanel/Margin/VBox/BuildMenu
@onready var build_buttons: HBoxContainer = $BottomBar/SelectionPanel/Margin/VBox/BuildMenu/BuildButtons
@onready var minimap: Control = $MinimapFrame/Minimap

# Optional civ line under the name row (created at runtime so older scenes still work).
var _civ_label: Label = null

# World extents used to project 3D positions onto the circular minimap.
@export var map_half_size: Vector2 = Vector2(10.5, 14.5)
@export var own_color: Color = Color(0.35, 0.85, 1.0, 1.0)
@export var enemy_color: Color = Color(0.95, 0.35, 0.28, 1.0)

var _selected_unit: Node3D = null


func _ready() -> void:
	# Camera (and anything else) can push selection through this group.
	add_to_group("player_hud")
	_ensure_civ_label()
	_show_empty_selection()
	minimap.map_half_size = map_half_size
	minimap.queue_redraw()


func _ensure_civ_label() -> void:
	if _civ_label != null:
		return
	var vbox := $BottomBar/SelectionPanel/Margin/VBox
	_civ_label = Label.new()
	_civ_label.name = "CivLabel"
	_civ_label.visible = false
	_civ_label.add_theme_color_override("font_color", Color(0.75, 0.72, 0.55, 1))
	vbox.add_child(_civ_label)
	vbox.move_child(_civ_label, name_row.get_index() + 1)


func _process(_delta: float) -> void:
	# Keep vitals fresh if HP changes mid-selection.
	if is_instance_valid(_selected_unit) and _selected_unit.has_method("get_vitals"):
		_refresh_vitals(_selected_unit.get_vitals())
		_refresh_owner_label(_selected_unit)
	elif _selected_unit != null:
		# Unit was freed / despawned.
		set_selected_unit(null)
	minimap.queue_redraw()


# Called by the camera when the local player clicks a unit (or empty ground).
func set_selected_unit(unit: Node3D) -> void:
	_selected_unit = unit
	minimap.selected_unit = unit
	if unit == null or not unit.has_method("get_vitals"):
		_show_empty_selection()
		return
	_show_unit_selection(unit.get_vitals())
	_refresh_owner_label(unit)
	_refresh_build_menu(unit)


func _show_empty_selection() -> void:
	# Hide the whole selection panel when nothing is selected (minimap stays).
	selection_panel.visible = false
	name_row.visible = false
	health_row.visible = false
	stats_block.visible = false
	build_menu.visible = false
	_clear_build_buttons()
	unit_name_label.text = ""
	owner_label.text = ""
	if _civ_label:
		_civ_label.visible = false
		_civ_label.text = ""
	health_bar.value = 0.0
	health_label.text = ""


func _show_unit_selection(vitals: Dictionary) -> void:
	selection_panel.visible = true
	name_row.visible = true
	health_row.visible = true
	stats_block.visible = true
	if _civ_label:
		_civ_label.visible = true
	_refresh_vitals(vitals)


func _refresh_vitals(vitals: Dictionary) -> void:
	unit_name_label.text = str(vitals.get("name", "Unit"))
	unit_class_label.text = str(vitals.get("class", ""))
	if _civ_label:
		var civ_name := str(vitals.get("civilization", ""))
		_civ_label.text = civ_name if civ_name != "" else CivilizationCatalog.get_display_name(str(vitals.get("civilization_id", "")))
	var hp: float = float(vitals.get("health", 0.0))
	var max_hp: float = float(vitals.get("max_health", 1.0))
	health_bar.max_value = max_hp
	health_bar.value = hp
	health_label.text = "%d / %d" % [int(hp), int(max_hp)]
	attack_label.text = str(int(vitals.get("attack", 0)))
	armor_label.text = str(int(vitals.get("armor", 0)))
	pierce_label.text = str(int(vitals.get("pierce_armor", 0)))
	range_label.text = str(vitals.get("attack_range", 0))


func _refresh_build_menu(unit: Node3D) -> void:
	_clear_build_buttons()
	build_menu.visible = false

	if unit == null or not unit.is_multiplayer_authority():
		return
	if not unit.has_method("get_buildable_buildings"):
		return

	var buildings: Array = unit.get_buildable_buildings()
	if buildings.is_empty():
		return

	build_menu.visible = true
	for def in buildings:
		var building_id := str(def.get("id", ""))
		var button := Button.new()
		button.text = str(def.get("display_name", building_id))
		button.tooltip_text = str(def.get("description", ""))
		button.focus_mode = Control.FOCUS_NONE
		button.pressed.connect(_on_build_button_pressed.bind(building_id))
		build_buttons.add_child(button)


func _clear_build_buttons() -> void:
	for child in build_buttons.get_children():
		child.queue_free()


func _on_build_button_pressed(building_id: String) -> void:
	var camera := get_viewport().get_camera_3d()
	if camera != null and camera.has_method("begin_building_placement"):
		camera.begin_building_placement(building_id)


# Shows "You — Alice" (cyan) or "Enemy — Bob" (red) using cosmetic lobby names.
func _refresh_owner_label(unit: Node3D) -> void:
	# Prefer multiplayer authority — owner_id may not replicate to clients.
	var owner_id := unit.get_multiplayer_authority()
	if "owner_id" in unit and int(unit.owner_id) != 0:
		# Only trust owner_id when it matches authority (avoids stale defaults).
		var exported_owner := int(unit.owner_id)
		if exported_owner == owner_id or owner_id == 0:
			owner_id = exported_owner

	var local_id := _get_local_peer_id()
	var display_name := MultiPlayerManager.get_username_for_peer(owner_id)
	var is_own := owner_id == local_id

	if is_own:
		owner_label.text = "You — %s" % display_name
		owner_label.add_theme_color_override("font_color", own_color)
	else:
		owner_label.text = "Enemy — %s" % display_name
		owner_label.add_theme_color_override("font_color", enemy_color)


func _get_local_peer_id() -> int:
	if multiplayer.multiplayer_peer == null:
		return 1
	if multiplayer.multiplayer_peer.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
		return 1
	return multiplayer.get_unique_id()
