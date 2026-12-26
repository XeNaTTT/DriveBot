extends Node

## Strictly isolated storage for the experimental Godot prototype.
## NEVER touches or overwrites Classic Room Rallye UserDefaults / SharedPreferences keys.

const SAVE_PATH := "user://room_rallye_godot_exp_v1.json"
const SCHEMA_VERSION := 1
const MAX_PAID_REWARDS := 256

# Documented read-only list of forbidden Classic keys (must never be written here).
const FORBIDDEN_CLASSIC_KEYS := [
	"room_rallye.native.cash.v1",
	"room_rallye.garage.economy.v4",
	"room_rallye.missions.progress.v1",
	"rally.personal.v1",
	"rally.inverted",
	"rally.sensitivity",
]

var data: Dictionary = _default_state()

func _ready() -> void:
	load_state()

func _default_records() -> Dictionary:
	return {
		"best_airtime_sec": 0.0,
		"best_long_jump_m": 0.0,
		"best_high_jump_m": 0.0,
		"best_drift_m": 0.0,
		"best_speed_mps": 0.0,
		"best_combo_score": 0,
		"total_stunt_points": 0,
		"total_distance_m": 0.0,
		"races_won": 0,
		"police_escapes": 0,
		"missions_completed": 0,
	}

func _default_state() -> Dictionary:
	return {
		"schema_version": SCHEMA_VERSION,
		"engine": "godot-arkit-exp",
		"selected_vehicle": "compact",
		"steering_inverted": false,
		"steering_sensitivity": 1.0,
		"session_resets": 0,
		"best_airtime_sec": 0.0,
		"total_distance_m": 0.0,
		"cash": 1500,
		"owned_vehicles": ["compact"],
		"vehicle_upgrades": {},
		"records": _default_records(),
		"paid_reward_ids": [],
	}

func load_state() -> void:
	if not FileAccess.file_exists(SAVE_PATH):
		data = _default_state()
		return
	var f := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if f == null:
		data = _default_state()
		return
	var parsed = JSON.parse_string(f.get_as_text())
	f.close()
	if typeof(parsed) != TYPE_DICTIONARY or int(parsed.get("schema_version", 0)) != SCHEMA_VERSION:
		data = _default_state()
		return
	var defaults := _default_state()
	for k in parsed.keys():
		if not defaults.has(k):
			continue
		if k == "records" and typeof(parsed[k]) == TYPE_DICTIONARY:
			var merged_rec: Dictionary = _default_records()
			for rk in parsed[k].keys():
				if merged_rec.has(rk):
					merged_rec[rk] = parsed[k][rk]
			defaults["records"] = merged_rec
		else:
			defaults[k] = parsed[k]
	data = defaults

func save_state() -> void:
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify(data))
	f.close()

func get_cash() -> int:
	return maxi(0, int(data.get("cash", 1500)))

func add_cash(amount: int) -> void:
	if amount <= 0:
		return
	data["cash"] = get_cash() + amount
	save_state()

func spend_cash(amount: int) -> bool:
	if amount < 0 or get_cash() < amount:
		return false
	data["cash"] = get_cash() - amount
	save_state()
	return true

func award_once(reward_id: String, amount: int) -> bool:
	if reward_id.is_empty() or amount <= 0:
		return false
	var paid: Array = data.get("paid_reward_ids", [])
	if paid.has(reward_id):
		return false
	paid.append(reward_id)
	while paid.size() > MAX_PAID_REWARDS:
		paid.pop_front()
	data["paid_reward_ids"] = paid
	data["cash"] = get_cash() + amount
	save_state()
	return true

func is_vehicle_owned(id: String) -> bool:
	var owned: Array = data.get("owned_vehicles", ["compact"])
	return owned.has(id)

func own_vehicle(id: String) -> void:
	var owned: Array = data.get("owned_vehicles", ["compact"])
	if not owned.has(id):
		owned.append(id)
		data["owned_vehicles"] = owned
		save_state()

func get_upgrades(id: String) -> Dictionary:
	var all_up: Dictionary = data.get("vehicle_upgrades", {})
	var cur = all_up.get(id, {})
	if typeof(cur) != TYPE_DICTIONARY:
		cur = {}
	return {
		"engine": int(cur.get("engine", 0)),
		"turbo": bool(cur.get("turbo", false)),
		"suspension": String(cur.get("suspension", "stock")),
		"tires": String(cur.get("tires", "stock")),
	}

func set_upgrade(id: String, key: String, val) -> void:
	var all_up: Dictionary = data.get("vehicle_upgrades", {})
	var cur := get_upgrades(id)
	cur[key] = val
	all_up[id] = cur
	data["vehicle_upgrades"] = all_up
	save_state()

func get_records() -> Dictionary:
	var rec = data.get("records", null)
	if typeof(rec) != TYPE_DICTIONARY:
		rec = _default_records()
		data["records"] = rec
	return rec

func record_stat_max(key: String, val: float) -> bool:
	var rec := get_records()
	var prev := float(rec.get(key, 0.0))
	if val > prev:
		rec[key] = val
		data["records"] = rec
		if key == "best_airtime_sec":
			data["best_airtime_sec"] = val
		save_state()
		return true
	return false

func add_stat_total(key: String, delta: float) -> void:
	if delta <= 0.0:
		return
	var rec := get_records()
	rec[key] = float(rec.get(key, 0.0)) + delta
	data["records"] = rec
	if key == "total_distance_m":
		data["total_distance_m"] = float(rec[key])
	save_state()

func record_airtime(seconds: float) -> void:
	record_stat_max("best_airtime_sec", seconds)

func increment_resets() -> void:
	data["session_resets"] = int(data.get("session_resets", 0)) + 1
	save_state()
