extends ColorRect

## Binds the live ARKit YCbCr camera feed textures supplied by GodotARKitBridge.
## Never creates fake camera footage; reports has_live_feed accurately for SafeModeGuard.

@onready var _shader_mat: ShaderMaterial = material as ShaderMaterial
var has_live_feed: bool = false

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	if _shader_mat != null:
		_shader_mat.set_shader_parameter("has_live_feed", false)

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
