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
@onready var build_buttons: HFlowContainer = $BottomBar/SelectionPanel/Margin/VBox/BuildMenu/BuildButtons
@onready var train_menu: VBoxContainer = $BottomBar/SelectionPanel/Margin/VBox/TrainMenu
@onready var train_buttons: HBoxContainer = $BottomBar/SelectionPanel/Margin/VBox/TrainMenu/TrainButtons
@onready var top_civ_label: Label = $TopBar/Margin/HBox/CivLabel
@onready var top_food_label: Label = $TopBar/Margin/HBox/FoodLabel
@onready var top_wood_label: Label = $TopBar/Margin/HBox/WoodLabel
@onready var top_gold_label: Label = $TopBar/Margin/HBox/GoldLabel
@onready var top_stone_label: Label = $TopBar/Margin/HBox/StoneLabel
@onready var top_population_label: Label = $TopBar/Margin/HBox/PopulationLabel
@onready var top_housing_label: Label = $TopBar/Margin/HBox/HousingLabel
@onready var top_amenities_label: Label = $TopBar/Margin/HBox/AmenitiesLabel
@onready var top_happiness_label: Label = $TopBar/Margin/HBox/HappinessLabel
@onready var minimap: Control = $MinimapFrame/Minimap

const PLURAL_NAMES := {"villager": "villagers", "archer": "archers"} # the others stay as they are
const PAUSE_MENU_SCRIPT := preload("res://src/UI/pause_menu.gd")
const NOTICES_SCRIPT := preload("res://src/UI/notices.gd")
const UNAVAILABLE := Color(1.0, 1.0, 1.0, 0.4)
const MATCH_RESULT_SCRIPT := preload("res://src/UI/match_result.gd")

var _notices: VBoxContainer = null
var _civ_label: Label = null
var _research_menu: VBoxContainer = null
var _research_title: Label = null
var _research_bar: ProgressBar = null
var _research_buttons: HFlowContainer = null
var _menu_state: Array = [] # what the open menus were built from; rebuilt when it changes

@export var map_half_size: Vector2 = Vector2(10.5, 14.5)
@export var own_color: Color = Color(0.35, 0.85, 1.0, 1.0)
@export var enemy_color: Color = Color(0.95, 0.35, 0.28, 1.0)

var _selected_units: Array[CharacterBody3D] = []
var _selected_unit: Node3D = null # set only when exactly one unit is selected
var _selected_building: Node3D = null


func set_map_half_size(half: Vector2) -> void:
	map_half_size = half
	if minimap != null:
		minimap.map_half_size = half


func _ready() -> void:
	add_to_group("player_hud")
	_ensure_civ_label()
	_create_research_menu()
	_notices = NOTICES_SCRIPT.new()
	add_child(_notices)
	SimulationManager.order_failed.connect(_on_order_failed)
	SimulationManager.match_ended.connect(_on_match_ended)
	SimulationManager.match_resumed.connect(_on_match_resumed)
	SimulationManager.match_repaired.connect(notify.bind("Back in step with the host"))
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


# Pops up a short message for the local player.
func notify(text: String) -> void:
	_notices.notify(text)


func _on_order_failed(owner_id: int, reason: String) -> void:
	if owner_id == MultiPlayerManager.get_local_peer_id() and reason != "":
		notify(reason)


func open_pause_menu() -> void:
	add_child(PAUSE_MENU_SCRIPT.new())


func _on_match_ended(winner_id: int, opponent_left: bool) -> void:
	var result: Control = MATCH_RESULT_SCRIPT.new()
	result.name = "MatchResult"
	add_child(result)
	result.show_result(winner_id, opponent_left)


func _on_match_resumed() -> void:
	var result := get_node_or_null("MatchResult")
	if result != null:
		result.queue_free()


func _create_research_menu() -> void:
	_research_menu = VBoxContainer.new()
	_research_menu.visible = false
	train_menu.get_parent().add_child(_research_menu)
	_research_title = Label.new()
	_research_title.add_theme_font_size_override("font_size", 14)
	_research_title.add_theme_color_override("font_color", Color(0.75, 0.72, 0.55))
	_research_menu.add_child(_research_title)
	_research_bar = ProgressBar.new()
	_research_bar.max_value = 1.0
	_research_bar.custom_minimum_size.y = 16
	_research_menu.add_child(_research_bar)
	_research_buttons = HFlowContainer.new()
	_research_menu.add_child(_research_buttons)


# Menus depend on more than the selection: finished buildings, upgrades and ages.
func _get_menu_state() -> Array:
	var local_id := MultiPlayerManager.get_local_peer_id()
	var state := [TechState.get_count(local_id), TownState.player_has_town_hall(local_id), TownState.player_has_completed_town_hall(local_id),
		TownState.count_completed_buildings(local_id, BuildingCatalog.ROLE_BARRACKS)]
	if is_instance_valid(_selected_building) and "is_complete" in _selected_building:
		state.append_array([_selected_building.is_complete, _selected_building.get("research_id")])
	return state


func _process(_delta: float) -> void:
	if (not _selected_units.is_empty() or is_instance_valid(_selected_building)) and _get_menu_state() != _menu_state:
		_refresh_selection()
	_refresh_top_bar()
	if _selected_units.size() > 1:
		_refresh_group_vitals()
	elif is_instance_valid(_selected_unit) and _selected_unit.has_method("get_vitals"):
		_refresh_unit_vitals(_selected_unit.get_vitals())
		_refresh_owner_label(_selected_unit)
	elif is_instance_valid(_selected_building) and _selected_building.has_method("get_vitals"):
		_refresh_building_vitals(_selected_building.get_vitals())
		_refresh_building_owner_label(_selected_building)
	elif _selected_unit != null or _selected_building != null:
		_clear_selection()
	minimap.queue_redraw()


func set_selection(units: Array[CharacterBody3D], building: Node3D) -> void:
	_selected_units = units
	_selected_unit = units[0] if units.size() == 1 else null
	_selected_building = building
	minimap.selected_units = units
	_refresh_selection()


func _clear_selection() -> void:
	set_selection([] as Array[CharacterBody3D], null)


func _refresh_selection() -> void:
	_menu_state = _get_menu_state()
	_research_menu.visible = false
	_clear_build_buttons()
	_clear_train_buttons()
	build_menu.visible = false
	train_menu.visible = false

	if _selected_units.size() > 1:
		_show_group_selection()
		return

	if _selected_unit != null and _selected_unit.has_method("get_vitals"):
		_show_unit_selection(_selected_unit.get_vitals())
		_refresh_owner_label(_selected_unit)
		_refresh_build_menu(_selected_unit)
		return

	if _selected_building != null and _selected_building.has_method("get_vitals"):
		_show_building_selection(_selected_building.get_vitals())
		_refresh_building_owner_label(_selected_building)
		_refresh_train_menu(_selected_building)
		_refresh_research_menu(_selected_building)
		return

	_show_empty_selection()


func _refresh_top_bar() -> void:
	var owner_id := MultiPlayerManager.get_local_peer_id()
	PlayerState.ensure_player(owner_id)
	var snapshot: Dictionary = PlayerState.get_top_bar_snapshot(owner_id)

	top_civ_label.text = TechState.get_age_name(owner_id)

	var resources: Dictionary = snapshot.get("resources", {})
	var rates: Dictionary = snapshot.get("rates", {})
	top_food_label.text = _format_resource_line("Food", int(resources.get("food", 0)), float(rates.get("food", 0.0)))
	top_wood_label.text = _format_resource_line("Wood", int(resources.get("wood", 0)), float(rates.get("wood", 0.0)))
	top_gold_label.text = _format_resource_line("Gold", int(resources.get("gold", 0)), float(rates.get("gold", 0.0)))
	top_stone_label.text = _format_resource_line("Stone", int(resources.get("stone", 0)), float(rates.get("stone", 0.0)))

	var used := int(snapshot.get("population_used", 0))
	var cap := int(snapshot.get("population_cap", TownState.BASE_POPULATION_CAP))
	top_population_label.text = "Pop: %d / %d" % [used, cap]
	top_housing_label.text = "Housing: %d" % cap

	var amenities_provided := int(snapshot.get("amenities_provided", 0))
	var amenities_balance := int(snapshot.get("amenities_balance", 0))
	var balance_text := "+%d" % amenities_balance if amenities_balance >= 0 else str(amenities_balance)
	top_amenities_label.text = "Amenities: %d (%s)" % [amenities_provided, balance_text]

	var happiness := str(snapshot.get("happiness", "Content"))
	top_happiness_label.text = happiness
	top_happiness_label.add_theme_color_override("font_color", _happiness_color(happiness))

	_refresh_button_states()


func _format_resource_line(resource_name: String, amount: int, rate: float) -> String:
	if rate > 0.01:
		return "%s: %d (+%.1f/s)" % [resource_name, amount, rate]
	return "%s: %d" % [resource_name, amount]


func _happiness_color(happiness: String) -> Color:
	match happiness:
		"Ecstatic":
			return Color(0.45, 0.95, 0.55, 1.0)
		"Happy":
			return Color(0.55, 0.9, 0.62, 1.0)
		"Content":
			return Color(0.75, 0.78, 0.55, 1.0)
		"Displeased":
			return Color(0.95, 0.7, 0.35, 1.0)
		_:
			return Color(0.95, 0.4, 0.35, 1.0)


# Unavailable buttons look greyed out but can still be clicked: that pops up the reason.
func _refresh_button_states() -> void:
	for container in [train_buttons, build_buttons, _research_buttons]:
		if not container.is_visible_in_tree():
			continue
		for button in container.get_children():
			button.modulate = Color.WHITE if _get_button_problem(button) == "" else UNAVAILABLE


# Adds a button that performs `action`, unless `get_problem` names something in the way.
func _add_order_button(container: Control, label: String, cost: Dictionary, tooltip: String, get_problem: Callable, action: Callable) -> Button:
	var button := Button.new()
	button.text = label
	button.tooltip_text = tooltip
	button.focus_mode = Control.FOCUS_NONE
	button.set_meta("cost", cost)
	button.set_meta("get_problem", get_problem)
	button.pressed.connect(func():
		var problem := _get_button_problem(button)
		if problem != "":
			notify(problem)
		else:
			action.call())
	container.add_child(button)
	button.modulate = Color.WHITE if _get_button_problem(button) == "" else UNAVAILABLE
	return button


# Rules first, then the price: saving up is no use while something else is missing.
func _get_button_problem(button: Button) -> String:
	var problem: String = button.get_meta("get_problem").call()
	if problem != "":
		return problem
	return PlayerState.format_missing(MultiPlayerManager.get_local_peer_id(), button.get_meta("cost"))


# "House\n30 wood" — name on the first line, price on the second.
func _label_with_cost(label: String, cost_text: String) -> String:
	if cost_text == "":
		return label
	return "%s\n%s" % [label, cost_text]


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


func _show_group_selection() -> void:
	selection_panel.visible = true
	name_row.visible = true
	health_row.visible = true
	stats_block.visible = false
	if _civ_label:
		_civ_label.visible = false
	owner_label.text = ""
	_refresh_group_vitals()
	for unit in _selected_units:
		if str(unit.unit_type) == CivilizationCatalog.UNIT_VILLAGER:
			_refresh_build_menu(unit)
			break


# "5 units", "3 infantry, 2 villagers" and their combined health.
func _refresh_group_vitals() -> void:
	var counts := {}
	var hp := 0.0
	var max_hp := 0.0
	for unit in _selected_units:
		var type_id := str(unit.unit_type)
		counts[type_id] = int(counts.get(type_id, 0)) + 1
		hp += unit.health
		max_hp += unit.max_health
	var parts: Array[String] = []
	for type_id in counts:
		parts.append("%d %s" % [counts[type_id], PLURAL_NAMES.get(type_id, type_id) if counts[type_id] > 1 else type_id])
	unit_name_label.text = "%d units" % _selected_units.size()
	unit_class_label.text = ", ".join(parts)
	health_bar.max_value = max_hp
	health_bar.value = hp
	health_label.text = "%d / %d" % [int(hp), int(max_hp)]


func _show_building_selection(vitals: Dictionary) -> void:
	selection_panel.visible = true
	name_row.visible = true
	health_row.visible = vitals.has("max_health") # resources share this panel
	stats_block.visible = false
	if _civ_label:
		_civ_label.visible = false
	_refresh_building_vitals(vitals)


func _refresh_unit_vitals(vitals: Dictionary) -> void:
	unit_name_label.text = str(vitals.get("name", "Unit"))
	unit_class_label.text = _format_unit_class(vitals)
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


# "Civilian — Gathering wood (7/10 wood)" for a working villager, plain class otherwise.
func _format_unit_class(vitals: Dictionary) -> String:
	var text := str(vitals.get("class", ""))
	var task := str(vitals.get("task", ""))
	if task != "":
		text = "%s — %s" % [text, task]
	var carried := int(vitals.get("carry_amount", 0))
	if carried > 0:
		text += " (%d/%d %s)" % [carried, int(vitals.get("carry_capacity", carried)), str(vitals.get("carry_type", ""))]
	return text


func _refresh_building_vitals(vitals: Dictionary) -> void:
	unit_name_label.text = str(vitals.get("name", "Building"))
	unit_class_label.text = str(vitals.get("status", ""))
	if vitals.has("max_health"):
		health_bar.max_value = float(vitals["max_health"])
		health_bar.value = float(vitals["health"])
		health_label.text = "%d / %d" % [ceili(vitals["health"]), int(vitals["max_health"])]
	if _research_bar.visible and is_instance_valid(_selected_building) and _selected_building.has_method("get_research_progress"):
		_research_bar.value = _selected_building.get_research_progress()

	if bool(vitals.get("is_house", false)):
		var bonus := int(vitals.get("population_bonus", TownState.POP_PER_HOUSE))
		unit_class_label.text = "%s — +%d pop cap" % [vitals.get("status", ""), bonus]
	elif bool(vitals.get("is_wall", false)):
		unit_class_label.text = str(vitals.get("status", "Wall"))


func _refresh_build_menu(unit: Node3D) -> void:
	_clear_build_buttons()
	build_menu.visible = false

	if unit == null or not MultiPlayerManager.is_local_owner(unit):
		return
	if not unit.has_method("get_buildable_buildings"):
		return

	var buildings: Array = unit.get_buildable_buildings()
	if buildings.is_empty():
		return

	build_menu.visible = true
	for def in buildings:
		var building_id := str(def.get("id", ""))
		var cost: Dictionary = def.get("cost", {})
		var cost_text := PlayerState.format_cost(cost)
		if def.has("cost_per_metre"):
			cost_text = "%s per metre" % PlayerState.format_cost(def.get("cost_per_metre", {}))
		_add_order_button(build_buttons, _label_with_cost(str(def.get("display_name", building_id)), cost_text),
			cost, str(def.get("description", "")),
			BuildingCatalog.get_place_problem.bind(building_id, MultiPlayerManager.get_local_peer_id()),
			_on_build_button_pressed.bind(building_id))


func _refresh_train_menu(building: Node3D) -> void:
	_clear_train_buttons()
	train_menu.visible = false

	if building == null or not building.has_method("get_vitals"):
		return
	var vitals: Dictionary = building.get_vitals()
	var trainable: Array = vitals.get("trainable_units", [])
	if trainable.is_empty():
		return

	var owner_id := int(vitals.get("owner_id", 0))
	if owner_id != MultiPlayerManager.get_local_peer_id():
		return

	train_menu.visible = true

	var civ_id := MultiPlayerManager.get_civilization_for_peer(owner_id)
	for unit_type in trainable:
		var type_id := str(unit_type)
		var stats := CivilizationCatalog.get_unit_stats(civ_id, type_id)
		var label := str(TechState.modify(owner_id, type_id, "unit_display_name", stats.get("unit_display_name", type_id.capitalize())))
		var cost := TechState.get_unit_cost(owner_id, civ_id, type_id)
		_add_order_button(train_buttons, _label_with_cost(label, PlayerState.format_cost(cost)), cost, "",
			TownState.get_population_problem.bind(owner_id), _on_train_button_pressed.bind(str(building.name), type_id))


# The next step of every upgrade this building offers, or progress on the current one.
func _refresh_research_menu(building: Node3D) -> void:
	for child in _research_buttons.get_children():
		_research_buttons.remove_child(child)
		child.queue_free()
	var local_id := MultiPlayerManager.get_local_peer_id()
	if not building.has_method("start_research") or not building.is_complete or int(building.owner_id) != local_id:
		return

	var busy: bool = building.research_id != ""
	_research_bar.visible = busy
	_research_buttons.visible = not busy
	if busy:
		_research_menu.visible = true
		_research_title.text = "Researching %s" % TechCatalog.get_tech(building.research_id)["name"]
		_research_bar.value = building.get_research_progress()
		return

	var offered := TechState.get_offered(local_id, str(building.building_type))
	_research_menu.visible = not offered.is_empty()
	_research_title.text = "Upgrades"
	for tech_id in offered:
		var tech := TechCatalog.get_tech(tech_id)
		var button := _add_order_button(_research_buttons, _label_with_cost(tech["name"], PlayerState.format_cost(tech["cost"])),
			tech["cost"], tech["description"], TechState.get_problem.bind(local_id, tech_id),
			_on_research_button_pressed.bind(str(building.name), tech_id))
		button.add_theme_font_size_override("font_size", 13)


func _on_research_button_pressed(building_id: String, tech_id: String) -> void:
	_send_command({
		"type": "RESEARCH",
		"building_id": building_id,
		"tech_id": tech_id,
		"owner_id": MultiPlayerManager.get_local_peer_id(),
	})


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
		"owner_id": MultiPlayerManager.get_local_peer_id(),
	}
	_send_command(cmd)


func _send_command(cmd: Dictionary) -> void:
	SimulationManager.submit_order(cmd)


func _refresh_owner_label(unit: Node3D) -> void:
	var owner_id := _resolve_owner_id(unit)
	var local_id := MultiPlayerManager.get_local_peer_id()
	var display_name := MultiPlayerManager.get_username_for_peer(owner_id)
	if owner_id == local_id:
		owner_label.text = "You — %s" % display_name
		owner_label.add_theme_color_override("font_color", own_color)
	else:
		owner_label.text = "Enemy — %s" % display_name
		owner_label.add_theme_color_override("font_color", enemy_color)


func _refresh_building_owner_label(building: Node3D) -> void:
	if building.is_in_group("resource_nodes"):
		owner_label.text = "Neutral"
		owner_label.add_theme_color_override("font_color", Color(0.8, 0.8, 0.75, 1.0))
		return
	var owner_id := int(building.owner_id) if "owner_id" in building else 0
	var local_id := MultiPlayerManager.get_local_peer_id()
	var display_name := MultiPlayerManager.get_username_for_peer(owner_id)
	if owner_id == local_id:
		owner_label.text = "You — %s" % display_name
		owner_label.add_theme_color_override("font_color", own_color)
	else:
		owner_label.text = "Enemy — %s" % display_name
		owner_label.add_theme_color_override("font_color", enemy_color)


func _resolve_owner_id(unit: Node3D) -> int:
	if "owner_id" in unit and int(unit.owner_id) != 0:
		return int(unit.owner_id)
	return unit.get_multiplayer_authority()
