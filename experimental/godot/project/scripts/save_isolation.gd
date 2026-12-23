extends Node

## Strictly isolated storage for the experimental Godot prototype.
## NEVER touches or overwrites Classic Room Rallye UserDefaults / SharedPreferences keys.

const SAVE_PATH := "user://room_rallye_godot_exp_v1.json"
const SCHEMA_VERSION := 1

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
	data = _default_state()
	for k in parsed.keys():
		if data.has(k):
			data[k] = parsed[k]

func save_state() -> void:
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify(data))
	f.close()

func record_airtime(seconds: float) -> void:
	if seconds > float(data.get("best_airtime_sec", 0.0)):
		data["best_airtime_sec"] = seconds
		save_state()

func increment_resets() -> void:
	data["session_resets"] = int(data.get("session_resets", 0)) + 1
	save_state()
