# scripts/ui/unit_inspector.gd
class_name UnitInspector
extends PanelContainer

## Selected-unit inspector mirroring BuildingInspector: shows the lead
## selected unit's portrait, HP and combat stats, plus stance buttons
## (Hold / Stop / Patrol / Guard) that emit stance_requested for the
## game scene to route through the normal command pipeline.

signal stance_requested(stance: String)

var icon_rect: TextureRect
var name_label: Label
var hp_label: Label
var stats_label: Label
var selection_label: Label

func _ready() -> void:
	name = "UnitInspector"
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	offset_left = -430.0
	offset_top = -236.0
	offset_right = -20.0
	offset_bottom = -16.0
	custom_minimum_size = Vector2(410.0, 220.0)

	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.03, 0.05, 0.08, 0.90)
	style.border_width_left = 2
	style.border_width_top = 2
	style.border_width_right = 2
	style.border_width_bottom = 2
	style.border_color = Color(0.28, 0.78, 0.95, 0.85)
	style.corner_radius_top_left = 6
	style.corner_radius_top_right = 6
	style.corner_radius_bottom_right = 6
	style.corner_radius_bottom_left = 6
	style.content_margin_left = 10.0
	style.content_margin_top = 8.0
	style.content_margin_right = 10.0
	style.content_margin_bottom = 8.0
	add_theme_stylebox_override("panel", style)

	var vbox := VBoxContainer.new()
	vbox.name = "VBox"
	vbox.add_theme_constant_override("separation", 5)
	add_child(vbox)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 8)
	vbox.add_child(header)

	icon_rect = TextureRect.new()
	icon_rect.name = "IconRect"
	icon_rect.custom_minimum_size = Vector2(40, 40)
	icon_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	header.add_child(icon_rect)

	var title_box := VBoxContainer.new()
	title_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title_box)

	name_label = Label.new()
	name_label.name = "NameLabel"
	name_label.text = "Unit"
	title_box.add_child(name_label)

	hp_label = Label.new()
	hp_label.name = "HpLabel"
	hp_label.text = "HP: 0 / 0"
	title_box.add_child(hp_label)

	selection_label = Label.new()
	selection_label.name = "SelectionLabel"
	selection_label.text = ""
	title_box.add_child(selection_label)

	stats_label = Label.new()
	stats_label.name = "StatsLabel"
	stats_label.text = ""
	stats_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(stats_label)

	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 6)
	vbox.add_child(actions)
	for stance in ["hold", "stop", "patrol", "guard"]:
		var btn := Button.new()
		btn.name = "Stance_%s" % stance
		btn.text = stance.capitalize()
		var chosen: String = stance
		btn.pressed.connect(func(): stance_requested.emit(chosen))
		actions.add_child(btn)

func inspect(unit: Node2D, selection_count: int = 1) -> void:
	if unit == null or not is_instance_valid(unit) or ("is_exploding" in unit and unit.is_exploding):
		visible = false
		return
	var s: UnitStats = unit.get("stats") as UnitStats
	if s == null:
		visible = false
		return
	visible = true
	var fac_id: int = int(unit.get("faction")) if unit.get("faction") != null else GameManager.faction_for_team(int(unit.get("team")))
	var col := Faction.colorblind_color_of(fac_id, SettingsManager.colorblind_palette(), 0)
	icon_rect.texture = UnitVisual.get_cached_unit_texture(s.unit_class, UnitVisual.AnimState.IDLE, 0, col, 48, s.id)
	name_label.text = s.display_name
	var max_hp: int = int(unit.call("effective_max_hp")) if unit.has_method("effective_max_hp") else int(s.hp)
	hp_label.text = "HP: %d / %d" % [int(unit.get("hp")), max_hp]
	selection_label.text = "Selected: %d unit%s" % [maxi(1, selection_count), "s" if selection_count != 1 else ""]
	stats_label.text = "Damage %d (%s) | Range %.0f | Sight %.0f | Speed %.0f | Pop %d" % [
		int(s.base_damage),
		["Kinetic", "Explosive", "Energy", "EMP", "Thermal", "Toxic"][clampi(int(s.damage_type), 0, 5)],
		float(s.range_px),
		float(unit.call("effective_sight")) if unit.has_method("effective_sight") else float(s.sight),
		float(unit.call("effective_speed")) if unit.has_method("effective_speed") else float(s.speed),
		int(s.pop_cost),
	]
