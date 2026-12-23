extends ColorRect

## Binds the live camera feed supplied either by GodotARKitBridge or Godot's built-in
## CameraServer (iOS AVFoundation YCbCr). Never creates fake camera footage.

@onready var _shader_mat: ShaderMaterial = material as ShaderMaterial
var has_live_feed: bool = false
var _camera_feed: CameraFeed = null
var _y_tex: CameraTexture = null
var _cbcr_tex: CameraTexture = null
var _monitoring: bool = false

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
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
	_y_tex = CameraTexture.new()
	_y_tex.camera_feed_id = _camera_feed.get_id()
	_y_tex.which_feed = CameraServer.FEED_Y_IMAGE
	_y_tex.camera_is_active = true
	_cbcr_tex = CameraTexture.new()
	_cbcr_tex.camera_feed_id = _camera_feed.get_id()
	_cbcr_tex.which_feed = CameraServer.FEED_CBCR_IMAGE
	_cbcr_tex.camera_is_active = true
	update_camera_textures(_y_tex, _cbcr_tex)

func update_camera_textures(y_tex: Texture2D, cbcr_tex: Texture2D) -> void:
	if _shader_mat == null:
		return
	if y_tex != null and cbcr_tex != null:
		_shader_mat.set_shader_parameter("y_texture", y_tex)
		_shader_mat.set_shader_parameter("cbcr_texture", cbcr_tex)
		_shader_mat.set_shader_parameter("has_live_feed", true)
		has_live_feed = true
	else:
		_shader_mat.set_shader_parameter("has_live_feed", false)
		has_live_feed = false

func _exit_tree() -> void:
	if _camera_feed != null:
		_camera_feed.feed_is_active = false
		_camera_feed = null
	if _monitoring:
		CameraServer.monitoring_feeds = false
		_monitoring = false
