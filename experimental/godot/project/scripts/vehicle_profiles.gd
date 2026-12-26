class_name VehicleProfiles
extends RefCounted

## Authoritative miniature vehicle profiles aligned with Classic RallyScale (5 cm caravan length).
const MINIATURE_SCALE := 0.05 / 6.5

const PROFILES := {
	"compact": {
		"title": "Urban Camper",
		"length_m": 0.050,
		"width_m": 0.024,
		"height_m": 0.024,
		"engine_force": 0.62,
		"brake_force": 0.42,
		"max_steer_rad": 0.58,
		"suspension_rest": 0.0045,
		"price": 0,
		"body_color": Color(0.10, 0.85, 0.82),
	},
	"sport": {
		"title": "Family Cruiser",
		"length_m": 0.052,
		"width_m": 0.025,
		"height_m": 0.021,
		"engine_force": 0.78,
		"brake_force": 0.48,
		"max_steer_rad": 0.54,
		"suspension_rest": 0.0042,
		"price": 1200,
		"body_color": Color(1.0, 0.25, 0.58),
	},
	"offroad": {
		"title": "Expedition Beast",
		"length_m": 0.055,
		"width_m": 0.027,
		"height_m": 0.027,
		"engine_force": 0.70,
		"brake_force": 0.45,
		"max_steer_rad": 0.60,
		"suspension_rest": 0.0052,
		"price": 1800,
		"body_color": Color(1.0, 0.60, 0.14),
	},
	"motorcycle": {
		"title": "Sunset Moto",
		"length_m": 0.040,
		"width_m": 0.014,
		"height_m": 0.020,
		"engine_force": 0.86,
		"brake_force": 0.50,
		"max_steer_rad": 0.68,
		"suspension_rest": 0.0042,
		"price": 250,
		"body_color": Color(1.0, 0.42, 0.16),
	},
	"convertible": {
		"title": "Marina Cabrio",
		"length_m": 0.050,
		"width_m": 0.023,
		"height_m": 0.015,
		"engine_force": 0.74,
		"brake_force": 0.46,
		"max_steer_rad": 0.56,
		"suspension_rest": 0.0042,
		"price": 0,
		"body_color": Color(0.96, 0.32, 0.38),
	},
	"pickup": {
		"title": "Bay Pickup",
		"length_m": 0.056,
		"width_m": 0.024,
		"height_m": 0.018,
		"engine_force": 0.68,
		"brake_force": 0.44,
		"max_steer_rad": 0.52,
		"suspension_rest": 0.0048,
		"price": 0,
		"body_color": Color(0.12, 0.62, 0.66),
	},
	"sedan": {
		"title": "Ocean Sedan",
		"length_m": 0.048,
		"width_m": 0.022,
		"height_m": 0.016,
		"engine_force": 0.66,
		"brake_force": 0.42,
		"max_steer_rad": 0.55,
		"suspension_rest": 0.0044,
		"price": 0,
		"body_color": Color(0.46, 0.50, 0.56),
	},
}

const DEALER_IDS := ["compact", "sport", "offroad"]

static func get_profile(id: String) -> Dictionary:
	return PROFILES.get(id, PROFILES["compact"])
