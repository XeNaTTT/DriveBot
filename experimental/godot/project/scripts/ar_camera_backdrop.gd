extends ColorRect

## Manages the live iOS rear camera feed via Godot 4.6's native CameraServer.
## Prefers native Environment.BG_CAMERA_FEED on Metal so YCbCr/RGBA decoding,
## aspect ratio, and orientation work cleanly without white-screen bleed-through.
## Also retains external YCbCr texture binding for the optional GodotARKitBridge plugin.

signal live_camera_feed_ready(feed_id: int)

@onready var _shader_mat: ShaderMaterial = material as ShaderMaterial
var has_live_feed: bool = false
var active_feed_id: int = -1
var _camera_feed: CameraFeed = null
var _monitoring: bool = false
var _retry_timer: float = 0.0

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	visible = false
	if _shader_mat != null:
		_shader_mat.set_shader_parameter("has_live_feed", false)

func start_live_camera() -> void:
	if _monitoring:
		return
	_monitoring = true
	if not CameraServer.camera_feeds_updated.is_connected(_on_camera_feeds_updated):
		CameraServer.camera_feeds_updated.connect(_on_camera_feeds_updated)
	CameraServer.monitoring_feeds = true
	_bind_best_feed()

func _process(delta: float) -> void:
	if _monitoring and active_feed_id < 0:
		_retry_timer += delta
		if _retry_timer >= 0.5:
			_retry_timer = 0.0
			_bind_best_feed()

func _on_camera_feeds_updated() -> void:
	if _camera_feed == null:
		_bind_best_feed()

func _bind_best_feed() -> void:
	var feeds := CameraServer.feeds()
	if feeds.is_empty():
		return
	var chosen: CameraFeed = feeds[0]
	for feed in feeds:
		if feed.get_position() == CameraFeed.FEED_BACK:
			chosen = feed
			break
	_camera_feed = chosen
	_camera_feed.feed_is_active = true
	active_feed_id = _camera_feed.get_id()
	has_live_feed = true
	# Hide the CanvasItem ColorRect so Godot 4.6's native Environment.BG_CAMERA_FEED draws cleanly.
	visible = false
	emit_signal("live_camera_feed_ready", active_feed_id)

func update_uv_transform(row0: Vector4, row1: Vector4) -> void:
	if _shader_mat != null:
		_shader_mat.set_shader_parameter("uv_row0", row0)
		_shader_mat.set_shader_parameter("uv_row1", row1)

func update_camera_textures(y_tex: Texture2D, cbcr_tex: Texture2D) -> void:
	if _shader_mat == null:
		return
	if y_tex != null and cbcr_tex != null:
		visible = true
		_shader_mat.set_shader_parameter("y_texture", y_tex)
		_shader_mat.set_shader_parameter("cbcr_texture", cbcr_tex)
		_shader_mat.set_shader_parameter("has_live_feed", true)
		has_live_feed = true
	else:
		visible = false
		_shader_mat.set_shader_parameter("has_live_feed", false)
		has_live_feed = false

func _exit_tree() -> void:
	if _camera_feed != null:
		_camera_feed.feed_is_active = false
		_camera_feed = null
	active_feed_id = -1
	if _monitoring:
		CameraServer.monitoring_feeds = false
		_monitoring = false
