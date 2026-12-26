class_name ARHudOverlays
extends Control

## High-contrast, driving-safe Room Rallye HUD & Modal suite:
## - Circular Speedometer (bottom-left) with speed arc, damage arc, NOS bar, & wings ring
## - Morphs to $Cash + Equipped Weapon pill when on foot
## - Wanted 5-star display + evasion/busted progress bar + banners
## - Directional edge arrow pointing toward active Race Gate, Mission Target, or unvisited Shop
## - Stunt & Combo toast bar
## - Mission Tracker pill + Context Action pill (BETRETEN / ÜBERNEHMEN / AUFTRAG)
## - Interactive Weapon Wheel, Mission Offer Card, Garage & Tuning Workshop, Personal Records

signal context_action_pressed()
signal weapon_selected(weapon_id: String)
signal mission_accept_pressed()
signal mission_decline_pressed()
signal garage_buy_vehicle(vehicle_id: String)
signal garage_select_vehicle(vehicle_id: String)
signal garage_buy_upgrade(upgrade_key: String, value, cost: int)
signal garage_repair_pressed()

var _speed_mps: float = 0.0
var _damage_pct: float = 0.0
var _nos_fraction: float = 0.0
var _wings_on: bool = false
var _on_foot: bool = false
var _cash: int = 1500
var _held_weapon: String = "blaster"

var _wanted_stars: int = 0
var _hide_progress: float = 0.0
var _in_sight: bool = false
var _wanted_banner: String = ""
var _flash_t: float = 0.0

var _stunt_label: String = ""
var _combo_count: int = 0
var _combo_mult: float = 1.0
var _combo_progress: float = 0.0

var _mission_text: String = ""
var _race_banner: String = ""
var _toast_text: String = ""
var _toast_timer: float = 0.0

var _arrow_visible: bool = false
var _arrow_pos: Vector2 = Vector2.ZERO
var _arrow_angle: float = 0.0
var _arrow_color: Color = Color(0.16, 0.94, 1.0)
var _arrow_label: String = ""

var _context_btn: Button = null
var _weapon_wheel_panel: PanelContainer = null
var _weapon_wheel_box: HBoxContainer = null
var _mission_offer_panel: PanelContainer = null
var _mission_offer_title: Label = null
var _mission_offer_desc: Label = null
var _garage_panel: PanelContainer = null
var _garage_vbox: VBoxContainer = null
var _records_panel: PanelContainer = null
var _records_label: Label = null

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_build_interactive_panels()

func _make_dark_panel_style(border_col: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.03, 0.05, 0.09, 0.90)
	sb.border_color = border_col
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(14)
	sb.content_margin_left = 18
	sb.content_margin_right = 18
	sb.content_margin_top = 14
	sb.content_margin_bottom = 14
	return sb

func _make_btn_style(bg: Color, border: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(10)
	sb.content_margin_left = 14
	sb.content_margin_right = 14
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	return sb

func _build_interactive_panels() -> void:
	# Context action button (center-bottom: BETRETEN / FAHRZEUG ÜBERNEHMEN / AUFTRAG ANSEHEN).
	_context_btn = Button.new()
	_context_btn.visible = false
	_context_btn.anchors_preset = Control.PRESET_CENTER_BOTTOM
	_context_btn.anchor_left = 0.5
	_context_btn.anchor_right = 0.5
	_context_btn.anchor_top = 1.0
	_context_btn.anchor_bottom = 1.0
	_context_btn.offset_left = -165.0
	_context_btn.offset_right = 165.0
	_context_btn.offset_top = -142.0
	_context_btn.offset_bottom = -94.0
	_context_btn.add_theme_font_size_override("font_size", 18)
	_context_btn.add_theme_color_override("font_color", Color(0.98, 0.99, 1.0))
	_context_btn.add_theme_stylebox_override("normal", _make_btn_style(Color(0.06, 0.44, 0.54, 0.92), Color(0.22, 0.96, 1.0)))
	_context_btn.pressed.connect(func(): emit_signal("context_action_pressed"))
	add_child(_context_btn)

	# Weapon wheel overlay (simplified driving-safe high-contrast modal row).
	_weapon_wheel_panel = PanelContainer.new()
	_weapon_wheel_panel.visible = false
	_weapon_wheel_panel.set_anchors_preset(Control.PRESET_CENTER)
	_weapon_wheel_panel.offset_left = -240.0
	_weapon_wheel_panel.offset_right = 240.0
	_weapon_wheel_panel.offset_top = -70.0
	_weapon_wheel_panel.offset_bottom = 70.0
	_weapon_wheel_panel.add_theme_stylebox_override("panel", _make_dark_panel_style(Color(0.20, 0.96, 0.86)))
	var w_vbox := VBoxContainer.new()
	var w_title := Label.new()
	w_title.text = "WAFFENRAD"
	w_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	w_title.add_theme_font_size_override("font_size", 18)
	w_vbox.add_child(w_title)
	_weapon_wheel_box = HBoxContainer.new()
	_weapon_wheel_box.alignment = BoxContainer.ALIGNMENT_CENTER
	_weapon_wheel_box.add_theme_constant_override("separation", 12)
	w_vbox.add_child(_weapon_wheel_box)
	_weapon_wheel_panel.add_child(w_vbox)
	add_child(_weapon_wheel_panel)

	# Mission Offer Card.
	_mission_offer_panel = PanelContainer.new()
	_mission_offer_panel.visible = false
	_mission_offer_panel.set_anchors_preset(Control.PRESET_CENTER)
	_mission_offer_panel.offset_left = -230.0
	_mission_offer_panel.offset_right = 230.0
	_mission_offer_panel.offset_top = -110.0
	_mission_offer_panel.offset_bottom = 110.0
	_mission_offer_panel.add_theme_stylebox_override("panel", _make_dark_panel_style(Color(1.0, 0.78, 0.24)))
	var m_vbox := VBoxContainer.new()
	m_vbox.add_theme_constant_override("separation", 10)
	_mission_offer_title = Label.new()
	_mission_offer_title.add_theme_font_size_override("font_size", 22)
	m_vbox.add_child(_mission_offer_title)
	_mission_offer_desc = Label.new()
	_mission_offer_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_mission_offer_desc.add_theme_font_size_override("font_size", 16)
	m_vbox.add_child(_mission_offer_desc)
	var m_btns := HBoxContainer.new()
	m_btns.alignment = BoxContainer.ALIGNMENT_CENTER
	m_btns.add_theme_constant_override("separation", 16)
	var btn_acc := Button.new()
	btn_acc.text = "ANNEHMEN"
	btn_acc.add_theme_font_size_override("font_size", 17)
	btn_acc.add_theme_stylebox_override("normal", _make_btn_style(Color(0.10, 0.56, 0.30), Color(0.24, 0.96, 0.56)))
	btn_acc.pressed.connect(func():
		_mission_offer_panel.visible = false
		emit_signal("mission_accept_pressed")
	)
	var btn_dec := Button.new()
	btn_dec.text = "ABLEHNEN"
	btn_dec.add_theme_font_size_override("font_size", 17)
	btn_dec.add_theme_stylebox_override("normal", _make_btn_style(Color(0.32, 0.14, 0.16), Color(1.0, 0.34, 0.42)))
	btn_dec.pressed.connect(func():
		_mission_offer_panel.visible = false
		emit_signal("mission_decline_pressed")
	)
	m_btns.add_child(btn_acc)
	m_btns.add_child(btn_dec)
	m_vbox.add_child(m_btns)
	_mission_offer_panel.add_child(m_vbox)
	add_child(_mission_offer_panel)

	# Garage & Tuning Workshop modal.
	_garage_panel = PanelContainer.new()
	_garage_panel.visible = false
	_garage_panel.set_anchors_preset(Control.PRESET_CENTER)
	_garage_panel.offset_left = -310.0
	_garage_panel.offset_right = 310.0
	_garage_panel.offset_top = -185.0
	_garage_panel.offset_bottom = 185.0
	_garage_panel.add_theme_stylebox_override("panel", _make_dark_panel_style(Color(0.18, 0.88, 1.0)))
	var g_scroll := ScrollContainer.new()
	_garage_vbox = VBoxContainer.new()
	_garage_vbox.add_theme_constant_override("separation", 8)
	_garage_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	g_scroll.add_child(_garage_vbox)
	_garage_panel.add_child(g_scroll)
	add_child(_garage_panel)

	# Personal Records modal.
	_records_panel = PanelContainer.new()
	_records_panel.visible = false
	_records_panel.set_anchors_preset(Control.PRESET_CENTER)
	_records_panel.offset_left = -250.0
	_records_panel.offset_right = 250.0
	_records_panel.offset_top = -170.0
	_records_panel.offset_bottom = 170.0
	_records_panel.add_theme_stylebox_override("panel", _make_dark_panel_style(Color(1.0, 0.72, 0.22)))
	var r_vbox := VBoxContainer.new()
	r_vbox.add_theme_constant_override("separation", 10)
	var r_title := Label.new()
	r_title.text = "PERSÖNLICHE REKORDE"
	r_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	r_title.add_theme_font_size_override("font_size", 20)
	r_vbox.add_child(r_title)
	_records_label = Label.new()
	_records_label.add_theme_font_size_override("font_size", 15)
	r_vbox.add_child(_records_label)
	var r_close := Button.new()
	r_close.text = "SCHLIESSEN"
	r_close.add_theme_stylebox_override("normal", _make_btn_style(Color(0.14, 0.20, 0.28), Color(0.22, 0.90, 1.0)))
	r_close.pressed.connect(func(): _records_panel.visible = false)
	r_vbox.add_child(r_close)
	_records_panel.add_child(r_vbox)
	add_child(_records_panel)

func set_context_action(text: String) -> void:
	if _context_btn == null:
		return
	_context_btn.visible = not text.is_empty()
	if not text.is_empty():
		_context_btn.text = text

func show_toast(text: String, duration: float = 2.8) -> void:
	_toast_text = text
	_toast_timer = duration
	queue_redraw()

func show_weapon_wheel(weapons: Array[String], active_weapon: String) -> void:
	for c in _weapon_wheel_box.get_children():
		c.queue_free()
	var titles := { "sword": "Laserschwert", "blaster": "Gewehr", "rocket": "Raketenwerfer" }
	for w in weapons:
		var btn := Button.new()
		btn.text = titles.get(w, w.to_upper())
		var sel := (w == active_weapon)
		btn.add_theme_stylebox_override("normal", _make_btn_style(
			Color(0.08, 0.42, 0.44) if sel else Color(0.10, 0.14, 0.20),
			Color(0.20, 0.98, 0.88) if sel else Color(0.65, 0.72, 0.80)
		))
		btn.pressed.connect(func():
			_weapon_wheel_panel.visible = false
			emit_signal("weapon_selected", w)
		)
		_weapon_wheel_box.add_child(btn)
	var close_btn := Button.new()
	close_btn.text = "X"
	close_btn.pressed.connect(func(): _weapon_wheel_panel.visible = false)
	_weapon_wheel_box.add_child(close_btn)
	_weapon_wheel_panel.visible = true

func show_mission_offer(offer: Dictionary) -> void:
	if offer.is_empty():
		_mission_offer_panel.visible = false
		return
	_mission_offer_title.text = "%s (%s) · $%d" % [String(offer.get("mission_title", "")), String(offer.get("name", "")), int(offer.get("payout", 0))]
	_mission_offer_desc.text = String(offer.get("desc", ""))
	_mission_offer_panel.visible = true

func toggle_garage(active_vehicle_id: String, damage_pct: float) -> void:
	if _garage_panel.visible:
		_garage_panel.visible = false
		return
	_refresh_garage(active_vehicle_id, damage_pct)
	_garage_panel.visible = true

func _refresh_garage(active_id: String, damage_pct: float) -> void:
	for c in _garage_vbox.get_children():
		c.queue_free()

	var hdr := Label.new()
	hdr.text = "GARAGE & TUNING  ·  GUTHABEN: $%d" % SaveIsolation.get_cash()
	hdr.add_theme_font_size_override("font_size", 19)
	_garage_vbox.add_child(hdr)

	var veh_row := HBoxContainer.new()
	veh_row.add_theme_constant_override("separation", 10)
	for vid in VehicleProfiles.DEALER_IDS:
		var cfg := VehicleProfiles.get_profile(vid)
		var owned := SaveIsolation.is_vehicle_owned(vid)
		var btn := Button.new()
		var price := int(cfg["price"])
		if vid == active_id:
			btn.text = "%s (AKTIV)" % String(cfg["title"])
		elif owned:
			btn.text = "%s (WÄHLEN)" % String(cfg["title"])
		else:
			btn.text = "%s ($%d)" % [String(cfg["title"]), price]
		btn.pressed.connect(func():
			if owned:
				emit_signal("garage_select_vehicle", vid)
			else:
				emit_signal("garage_buy_vehicle", vid)
			_garage_panel.visible = false
		)
		veh_row.add_child(btn)
	_garage_vbox.add_child(veh_row)

	var up := SaveIsolation.get_upgrades(active_id)
	var eng_lv := int(up["engine"])
	var has_turbo := bool(up["turbo"])
	var up_defs := [
		{ "label": "Motor Lv %d → %d ($%d)" % [eng_lv, mini(eng_lv + 1, 3), 250 * (eng_lv + 1)], "key": "engine", "val": mini(eng_lv + 1, 3), "cost": 250 * (eng_lv + 1), "disabled": eng_lv >= 3 },
		{ "label": "Turbo %s ($450)" % ("AKTIV" if has_turbo else "KAUFEN"), "key": "turbo", "val": true, "cost": 450, "disabled": has_turbo },
		{ "label": "Sport-Fahrwerk ($300)", "key": "suspension", "val": "sport", "cost": 300, "disabled": String(up["suspension"]) == "sport" },
		{ "label": "Offroad-Fahrwerk ($300)", "key": "suspension", "val": "offroad", "cost": 300, "disabled": String(up["suspension"]) == "offroad" },
		{ "label": "Sport-Reifen ($280)", "key": "tires", "val": "sport", "cost": 280, "disabled": String(up["tires"]) == "sport" },
		{ "label": "Drift-Reifen ($280)", "key": "tires", "val": "drift", "cost": 280, "disabled": String(up["tires"]) == "drift" },
	]
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 8)
	for ud in up_defs:
		var b := Button.new()
		b.text = ud["label"]
		b.disabled = bool(ud["disabled"])
		b.pressed.connect(func():
			emit_signal("garage_buy_upgrade", ud["key"], ud["val"], int(ud["cost"]))
			_garage_panel.visible = false
		)
		grid.add_child(b)
	_garage_vbox.add_child(grid)

	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 12)
	var rep := Button.new()
	var rep_cost := int(ceil(damage_pct * 2.0))
	rep.text = "REPARIEREN (%d%% Schaden · $%d)" % [int(damage_pct), rep_cost]
	rep.disabled = damage_pct < 1.0
	rep.pressed.connect(func():
		emit_signal("garage_repair_pressed")
		_garage_panel.visible = false
	)
	var close_btn := Button.new()
	close_btn.text = "SCHLIESSEN"
	close_btn.pressed.connect(func(): _garage_panel.visible = false)
	foot.add_child(rep)
	foot.add_child(close_btn)
	_garage_vbox.add_child(foot)

func toggle_records() -> void:
	if _records_panel.visible:
		_records_panel.visible = false
		return
	var r := SaveIsolation.get_records()
	_records_label.text = (
		"Bestes Tempo:      %.1f km/h\n"
		+ "Beste Flugzeit:    %.2f s\n"
		+ "Weitester Sprung:  %.1f cm\n"
		+ "Höchster Sprung:   %.1f cm\n"
		+ "Längster Drift:    %.1f cm\n"
		+ "Beste Combo:       %d Pkt\n"
		+ "Stunt-Gesamt:      %d Pkt\n"
		+ "Fahrstrecke:       %.1f m\n"
		+ "Rennen gewonnen:   %d\n"
		+ "Polizei-Fluchten:  %d\n"
		+ "Missionen gelöst:  %d"
	) % [
		float(r.get("best_speed_mps", 0.0)) * 130.0 * 0.25,
		float(r.get("best_airtime_sec", 0.0)),
		float(r.get("best_long_jump_m", 0.0)) * 100.0,
		float(r.get("best_high_jump_m", 0.0)) * 100.0,
		float(r.get("best_drift_m", 0.0)) * 100.0,
		int(r.get("best_combo_score", 0)),
		int(r.get("total_stunt_points", 0)),
		float(r.get("total_distance_m", 0.0)),
		int(r.get("races_won", 0)),
		int(r.get("police_escapes", 0)),
		int(r.get("missions_completed", 0)),
	]
	_records_panel.visible = true

func update_hud_state(state: Dictionary, delta: float) -> void:
	_flash_t += delta
	if _toast_timer > 0.0:
		_toast_timer = maxf(0.0, _toast_timer - delta)
		if _toast_timer <= 0.0:
			_toast_text = ""

	_speed_mps = float(state.get("speed_mps", 0.0))
	_damage_pct = float(state.get("damage_pct", 0.0))
	_nos_fraction = float(state.get("nos_fraction", 0.0))
	_wings_on = bool(state.get("wings", false))
	_on_foot = bool(state.get("on_foot", false))
	_cash = int(state.get("cash", 1500))
	_held_weapon = String(state.get("held_weapon", "blaster"))
	_wanted_stars = int(state.get("wanted_stars", 0))
	_hide_progress = float(state.get("hide_progress", 0.0))
	_in_sight = bool(state.get("in_sight", false))
	_wanted_banner = String(state.get("wanted_banner", ""))
	_stunt_label = String(state.get("stunt_label", ""))
	_combo_count = int(state.get("combo_count", 0))
	_combo_mult = float(state.get("combo_mult", 1.0))
	_combo_progress = float(state.get("combo_progress", 0.0))
	_mission_text = String(state.get("mission_text", ""))
	_race_banner = String(state.get("race_banner", ""))
	_arrow_visible = bool(state.get("arrow_visible", false))
	_arrow_pos = state.get("arrow_pos", Vector2.ZERO)
	_arrow_angle = float(state.get("arrow_angle", 0.0))
	_arrow_color = state.get("arrow_color", Color(0.16, 0.94, 1.0))
	_arrow_label = String(state.get("arrow_label", ""))
	queue_redraw()

func _draw() -> void:
	var font := ThemeDB.fallback_font
	var sz := size

	# 1. Bottom-left circular Speedometer OR on-foot Cash/Weapon badge.
	if _on_foot:
		var badge := Rect2(20.0, sz.y - 84.0, 176.0, 64.0)
		draw_rect(badge, Color(0.03, 0.06, 0.10, 0.88), true)
		draw_rect(badge, Color(0.20, 0.96, 0.86, 0.85), false, 2.0)
		var w_label := "Schwert" if _held_weapon == "sword" else ("Rakete" if _held_weapon == "rocket" else "Gewehr")
		draw_string(font, Vector2(34.0, sz.y - 56.0), "$%d" % _cash, HORIZONTAL_ALIGNMENT_LEFT, -1, 20, Color(0.22, 0.98, 0.54))
		draw_string(font, Vector2(34.0, sz.y - 34.0), w_label, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color(0.95, 0.98, 1.0))
	else:
		var center := Vector2(76.0, sz.y - 76.0)
		var r := 52.0
		draw_circle(center, r + 3.0, Color(0.025, 0.055, 0.09, 0.90))
		draw_arc(center, r + 3.0, 0.0, TAU, 40, Color(0.20, 0.96, 0.82) if _wings_on else Color(1, 1, 1, 0.28), 2.5 if _wings_on else 1.5)
		var a0 := deg_to_rad(145.0)
		var sweep := deg_to_rad(250.0)
		draw_arc(center, r - 6.0, a0, a0 + sweep, 32, Color(1, 1, 1, 0.18), 6.0)
		var frac := clampf(_speed_mps / 0.85, 0.0, 1.0)
		draw_arc(center, r - 6.0, a0, a0 + sweep * frac, 32, Color(0.18, 0.94, 0.98) if _damage_pct < 60.0 else Color(1.0, 0.34, 0.40), 6.0)
		# Damage bar inner arc.
		if _damage_pct > 1.0:
			draw_arc(center, r - 14.0, a0, a0 + sweep * (_damage_pct / 100.0), 20, Color(1.0, 0.32, 0.36, 0.9), 3.0)
		var kmh := int(round(_speed_mps * 130.0 * 0.25))
		draw_string(font, center + Vector2(-26.0, 6.0), "%d" % kmh, HORIZONTAL_ALIGNMENT_CENTER, 52.0, 24, Color.WHITE)
		draw_string(font, center + Vector2(-26.0, 22.0), "km/h", HORIZONTAL_ALIGNMENT_CENTER, 52.0, 12, Color(0.75, 0.85, 0.92))
		# NOS bar under speedometer.
		if _nos_fraction > 0.001:
			draw_rect(Rect2(26.0, sz.y - 16.0, 100.0, 7.0), Color(0.05, 0.08, 0.12, 0.9))
			draw_rect(Rect2(26.0, sz.y - 16.0, 100.0 * clampf(_nos_fraction, 0.0, 1.0), 7.0), Color(0.18, 0.90, 1.0))

	# 2. Wanted 5-Star HUD (top-center).
	if _wanted_stars > 0:
		var sx := sz.x * 0.5 - 64.0
		var sy := 34.0
		var blink := sin(_flash_t * 10.0) > 0.0
		for i in range(5):
			var filled := i < _wanted_stars
			var col := Color(1.0, 0.24, 0.28) if (filled and _in_sight and blink) else (Color(0.24, 0.68, 1.0) if (filled and not _in_sight) else (Color(1.0, 0.86, 0.24) if filled else Color(1, 1, 1, 0.22)))
			draw_string(font, Vector2(sx + float(i) * 26.0, sy), "★", HORIZONTAL_ALIGNMENT_LEFT, -1, 24, col)
		if not _in_sight:
			draw_rect(Rect2(sz.x * 0.5 - 62.0, sy + 6.0, 124.0, 6.0), Color(0.05, 0.08, 0.12, 0.85))
			draw_rect(Rect2(sz.x * 0.5 - 62.0, sy + 6.0, 124.0 * _hide_progress, 6.0), Color(0.20, 0.82, 1.0))

	# 3. Banners (Wanted / Race Countdown / Stunt / Toast / Mission Tracker).
	if not _wanted_banner.is_empty():
		draw_string(font, Vector2(0.0, 96.0), _wanted_banner, HORIZONTAL_ALIGNMENT_CENTER, sz.x, 28, Color(1.0, 0.84, 0.24))
	elif not _race_banner.is_empty():
		draw_string(font, Vector2(0.0, 96.0), _race_banner, HORIZONTAL_ALIGNMENT_CENTER, sz.x, 26, Color(0.18, 0.96, 0.90))
	elif not _stunt_label.is_empty():
		var st_txt := "%s  (×%.1f)" % [_stunt_label, _combo_mult] if _combo_count > 1 else _stunt_label
		draw_string(font, Vector2(0.0, 98.0), st_txt, HORIZONTAL_ALIGNMENT_CENTER, sz.x, 22, Color(1.0, 0.86, 0.28))
		if _combo_count > 0:
			draw_rect(Rect2(sz.x * 0.5 - 80.0, 106.0, 160.0, 5.0), Color(0, 0, 0, 0.5))
			draw_rect(Rect2(sz.x * 0.5 - 80.0, 106.0, 160.0 * _combo_progress, 5.0), Color(1.0, 0.72, 0.20))

	if not _toast_text.is_empty():
		draw_string(font, Vector2(0.0, sz.y - 160.0), _toast_text, HORIZONTAL_ALIGNMENT_CENTER, sz.x, 19, Color(0.95, 0.99, 1.0))

	if not _mission_text.is_empty():
		draw_rect(Rect2(18.0, 82.0, 290.0, 32.0), Color(0.04, 0.06, 0.11, 0.82))
		draw_rect(Rect2(18.0, 82.0, 290.0, 32.0), Color(1.0, 0.78, 0.24, 0.8), false, 1.5)
		draw_string(font, Vector2(28.0, 104.0), _mission_text, HORIZONTAL_ALIGNMENT_LEFT, 272.0, 14, Color(1.0, 0.94, 0.76))

	# 4. Directional off-screen edge arrow.
	if _arrow_visible:
		var fwd := Vector2(cos(_arrow_angle), sin(_arrow_angle))
		var side := Vector2(-fwd.y, fwd.x)
		var pts := PackedVector2Array([
			_arrow_pos + fwd * 14.0,
			_arrow_pos - fwd * 10.0 + side * 9.0,
			_arrow_pos - fwd * 10.0 - side * 9.0,
		])
		draw_colored_polygon(pts, _arrow_color)
		if not _arrow_label.is_empty():
			draw_string(font, _arrow_pos + Vector2(-40.0, 24.0), _arrow_label, HORIZONTAL_ALIGNMENT_CENTER, 80.0, 12, Color.WHITE)
