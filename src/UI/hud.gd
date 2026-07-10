extends Control

# Bottom selection panel for units and buildings (town hall training, villager build menu).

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
@onready var train_menu: VBoxContainer = $BottomBar/SelectionPanel/Margin/VBox/TrainMenu
@onready var train_buttons: HBoxContainer = $BottomBar/SelectionPanel/Margin/VBox/TrainMenu/TrainButtons
@onready var population_label: Label = $BottomBar/SelectionPanel/Margin/VBox/TrainMenu/PopulationLabel
@onready var minimap: Control = $MinimapFrame/Minimap

var _civ_label: Label = null

@export var map_half_size: Vector2 = Vector2(10.5, 14.5)
@export var own_color: Color = Color(0.35, 0.85, 1.0, 1.0)
@export var enemy_color: Color = Color(0.95, 0.35, 0.28, 1.0)

var _selected_unit: Node3D = null
var _selected_building: Node3D = null


func _ready() -> void:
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
	if is_instance_valid(_selected_unit) and _selected_unit.has_method("get_vitals"):
		_refresh_unit_vitals(_selected_unit.get_vitals())
		_refresh_owner_label(_selected_unit)
	elif is_instance_valid(_selected_building) and _selected_building.has_method("get_vitals"):
		_refresh_building_vitals(_selected_building.get_vitals())
		_refresh_building_owner_label(_selected_building)
	elif _selected_unit != null or _selected_building != null:
		_clear_selection()
	minimap.queue_redraw()


func set_selected_unit(unit: Node3D) -> void:
	_selected_unit = unit
	if unit != null:
		_selected_building = null
	_refresh_selection()


func set_selected_building(building: Node3D) -> void:
	_selected_building = building
	if building != null:
		_selected_unit = null
	_refresh_selection()


func _clear_selection() -> void:
	_selected_unit = null
	_selected_building = null
	_show_empty_selection()


func _refresh_selection() -> void:
	_clear_build_buttons()
	_clear_train_buttons()
	build_menu.visible = false
	train_menu.visible = false

	if _selected_unit != null and _selected_unit.has_method("get_vitals"):
		_show_unit_selection(_selected_unit.get_vitals())
		_refresh_owner_label(_selected_unit)
		_refresh_build_menu(_selected_unit)
		return

	if _selected_building != null and _selected_building.has_method("get_vitals"):
		_show_building_selection(_selected_building.get_vitals())
		_refresh_building_owner_label(_selected_building)
		_refresh_train_menu(_selected_building)
		return

	_show_empty_selection()


func _show_empty_selection() -> void:
	selection_panel.visible = false
	name_row.visible = false
	health_row.visible = false
	stats_block.visible = false
	build_menu.visible = false
	train_menu.visible = false
	if _civ_label:
		_civ_label.visible = false
		_civ_label.text = ""


func _show_unit_selection(vitals: Dictionary) -> void:
	selection_panel.visible = true
	name_row.visible = true
	health_row.visible = true
	stats_block.visible = true
	if _civ_label:
		_civ_label.visible = true
	_refresh_unit_vitals(vitals)


func _show_building_selection(vitals: Dictionary) -> void:
	selection_panel.visible = true
	name_row.visible = true
	health_row.visible = false
	stats_block.visible = false
	if _civ_label:
		_civ_label.visible = false
	_refresh_building_vitals(vitals)


func _refresh_unit_vitals(vitals: Dictionary) -> void:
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


func _refresh_building_vitals(vitals: Dictionary) -> void:
	unit_name_label.text = str(vitals.get("name", "Building"))
	unit_class_label.text = str(vitals.get("status", ""))

	if bool(vitals.get("is_house", false)):
		var bonus := int(vitals.get("population_bonus", TownState.POP_PER_HOUSE))
		unit_class_label.text = "%s — +%d pop cap" % [vitals.get("status", ""), bonus]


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


func _refresh_train_menu(building: Node3D) -> void:
	_clear_train_buttons()
	train_menu.visible = false

	if building == null or not building.has_method("get_vitals"):
		return
	var vitals: Dictionary = building.get_vitals()
	if not bool(vitals.get("is_town_hall", false)) or not bool(vitals.get("is_complete", false)):
		return

	var owner_id := int(vitals.get("owner_id", 0))
	if owner_id != _get_local_peer_id():
		return

	train_menu.visible = true
	population_label.visible = true
	var used := int(vitals.get("population_used", TownState.get_population_used(owner_id)))
	var cap := int(vitals.get("population_cap", TownState.get_population_cap(owner_id)))
	population_label.text = "Population: %d / %d" % [used, cap]

	var trainable: Array = vitals.get("trainable_units", [])
	var civ_id := MultiPlayerManager.get_civilization_for_peer(owner_id)
	for unit_type in trainable:
		var type_id := str(unit_type)
		var stats := CivilizationCatalog.get_unit_stats(civ_id, type_id)
		var label := str(stats.get("unit_display_name", type_id.capitalize()))
		var button := Button.new()
		button.text = label
		button.focus_mode = Control.FOCUS_NONE
		button.disabled = not TownState.can_train_unit(owner_id)
		button.pressed.connect(_on_train_button_pressed.bind(str(building.name), type_id))
		train_buttons.add_child(button)


func _clear_build_buttons() -> void:
	for child in build_buttons.get_children():
		child.queue_free()


func _clear_train_buttons() -> void:
	for child in train_buttons.get_children():
		child.queue_free()


func _on_build_button_pressed(building_id: String) -> void:
	var camera := get_viewport().get_camera_3d()
	if camera != null and camera.has_method("begin_building_placement"):
		camera.begin_building_placement(building_id)


func _on_train_button_pressed(building_id: String, unit_type: String) -> void:
	var cmd := {
		"type": "TRAIN_UNIT",
		"building_id": building_id,
		"unit_type": unit_type,
		"owner_id": _get_local_peer_id(),
	}
	_send_command(cmd)


func _send_command(cmd: Dictionary) -> void:
	if multiplayer.multiplayer_peer == null:
		SimulationManager.server_receive_command(cmd)
	else:
		SimulationManager.server_receive_command.rpc(cmd)


func _refresh_owner_label(unit: Node3D) -> void:
	var owner_id := _resolve_owner_id(unit)
	var local_id := _get_local_peer_id()
	var display_name := MultiPlayerManager.get_username_for_peer(owner_id)
	if owner_id == local_id:
		owner_label.text = "You — %s" % display_name
		owner_label.add_theme_color_override("font_color", own_color)
	else:
		owner_label.text = "Enemy — %s" % display_name
		owner_label.add_theme_color_override("font_color", enemy_color)


func _refresh_building_owner_label(building: Node3D) -> void:
	var owner_id := int(building.owner_id) if "owner_id" in building else 0
	var local_id := _get_local_peer_id()
	var display_name := MultiPlayerManager.get_username_for_peer(owner_id)
	if owner_id == local_id:
		owner_label.text = "You — %s" % display_name
		owner_label.add_theme_color_override("font_color", own_color)
	else:
		owner_label.text = "Enemy — %s" % display_name
		owner_label.add_theme_color_override("font_color", enemy_color)


func _resolve_owner_id(unit: Node3D) -> int:
	var owner_id := unit.get_multiplayer_authority()
	if "owner_id" in unit and int(unit.owner_id) != 0:
		var exported_owner := int(unit.owner_id)
		if exported_owner == owner_id or owner_id == 0:
			owner_id = exported_owner
	return owner_id


func _get_local_peer_id() -> int:
	if multiplayer.multiplayer_peer == null:
		return 1
	if multiplayer.multiplayer_peer.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
		return 1
	return multiplayer.get_unique_id()
