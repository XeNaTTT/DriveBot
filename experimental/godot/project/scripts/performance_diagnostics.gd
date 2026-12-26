extends Node

## Comparable performance telemetry matching Classic's RallyDiagnostics fields.
## Tracks FPS, frame time mean/p95/max, static memory, physics bodies, visible objects,
## tracking interruptions and init duration without unbounded history growth.

const MAX_SAMPLES := 240
const EXPORT_PATH := "user://godot_exp_perf_report.json"

var boot_start_msec: int = 0
var init_duration_ms: float = 0.0
var tracking_interruptions: int = 0
var physics_body_count: int = 0
var visible_object_count: int = 0
var thermal_state_label: String = "unknown"
var _frame_times_ms: Array[float] = []
var _last_report_msec: int = 0

func _enter_tree() -> void:
	boot_start_msec = Time.get_ticks_msec()

func mark_boot_complete() -> void:
	if init_duration_ms <= 0.0:
		init_duration_ms = float(Time.get_ticks_msec() - boot_start_msec)

func _process(delta: float) -> void:
	var ms := clampf(delta * 1000.0, 0.0, 1000.0)
	_frame_times_ms.append(ms)
	if _frame_times_ms.size() > MAX_SAMPLES:
		_frame_times_ms.pop_front()

func get_summary() -> Dictionary:
	var count := _frame_times_ms.size()
	var mean_ms := 0.0
	var max_ms := 0.0
	var p95_ms := 0.0
	if count > 0:
		var sorted := _frame_times_ms.duplicate()
		sorted.sort()
		for v in sorted:
			mean_ms += v
			if v > max_ms:
				max_ms = v
		mean_ms /= float(count)
		p95_ms = sorted[int(clampi(int(count * 0.95), 0, count - 1))]
	var fps := Engine.get_frames_per_second()
	var mem_mib := float(OS.get_static_memory_usage()) / 1048576.0
	var peak_mib := float(OS.get_static_memory_peak_usage()) / 1048576.0
	return {
		"engine": "godot-arkit-exp",
		"timestamp": Time.get_unix_time_from_system(),
		"fps": fps,
		"frame_mean_ms": snappedf(mean_ms, 0.01),
		"frame_p95_ms": snappedf(p95_ms, 0.01),
		"frame_max_ms": snappedf(max_ms, 0.01),
		"static_mem_mib": snappedf(mem_mib, 0.1),
		"static_peak_mib": snappedf(peak_mib, 0.1),
		"physics_bodies": physics_body_count,
		"visible_objects": visible_object_count,
		"thermal_state": thermal_state_label,
		"tracking_interruptions": tracking_interruptions,
		"init_duration_ms": snappedf(init_duration_ms, 0.1),
	}

func format_compact() -> String:
	var s := get_summary()
	return "Godot | %d FPS | %.1f ms (p95 %.1f / max %.1f) | %.1f MiB | Bodies %d | AR-Unterbr. %d" % [
		s["fps"], s["frame_mean_ms"], s["frame_p95_ms"], s["frame_max_ms"],
		s["static_mem_mib"], s["physics_bodies"], s["tracking_interruptions"]
	]

func export_report() -> void:
	var f := FileAccess.open(EXPORT_PATH, FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify(get_summary(), "\t"))
	f.close()
