class_name VehicleProfiles
extends RefCounted

## Read-only miniature vehicle profiles aligned with Classic RallyScale (5 cm caravan length).
const MINIATURE_SCALE := 0.05 / 6.5

const PROFILES := {
	"compact": {
		"title": "Urban Camper",
		"length_m": 0.050,
		"width_m": 0.024,
		"height_m": 0.024,
		"engine_force": 0.52,
		"brake_force": 0.34,
		"max_steer_rad": 0.58,
		"suspension_rest": 0.006,
		"body_color": Color(0.10, 0.85, 0.82),
	},
	"sport": {
		"title": "Family Cruiser",
		"length_m": 0.052,
		"width_m": 0.025,
		"height_m": 0.021,
		"engine_force": 0.68,
		"brake_force": 0.40,
		"max_steer_rad": 0.52,
		"suspension_rest": 0.005,
		"body_color": Color(1.0, 0.25, 0.58),
	},
	"offroad": {
		"title": "Expedition Beast",
		"length_m": 0.055,
		"width_m": 0.027,
		"height_m": 0.027,
		"engine_force": 0.58,
		"brake_force": 0.36,
		"max_steer_rad": 0.60,
		"suspension_rest": 0.008,
		"body_color": Color(1.0, 0.60, 0.14),
	},
}

static func get_profile(id: String) -> Dictionary:
	return PROFILES.get(id, PROFILES["compact"])
