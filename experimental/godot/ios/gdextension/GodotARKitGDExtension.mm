#include "GodotARKitBridge.h"

#include <gdextension_interface.h>
#include <godot_cpp/classes/engine.hpp>
#include <godot_cpp/classes/object.hpp>
#include <godot_cpp/classes/rendering_device.hpp>
#include <godot_cpp/classes/rendering_server.hpp>
#include <godot_cpp/classes/texture2drd.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/defs.hpp>
#include <godot_cpp/core/memory.hpp>
#include <godot_cpp/godot.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/basis.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/packed_vector3_array.hpp>
#include <godot_cpp/variant/rid.hpp>
#include <godot_cpp/variant/string.hpp>
#include <godot_cpp/variant/transform3d.hpp>
#include <godot_cpp/variant/vector2.hpp>
#include <godot_cpp/variant/vector3.hpp>
#include <godot_cpp/variant/vector4.hpp>

#include <vector>

using namespace godot;

static Transform3D simd_mat4_to_godot_transform(const float m[16]) {
  Basis basis(
      Vector3(m[0], m[1], m[2]),
      Vector3(m[4], m[5], m[6]),
      Vector3(m[8], m[9], m[10]));
  Vector3 origin(m[12], m[13], m[14]);
  return Transform3D(basis, origin);
}

class GodotARKitBridge : public Object {
  GDCLASS(GodotARKitBridge, Object);

private:
  Ref<Texture2DRD> y_tex_;
  Ref<Texture2DRD> cbcr_tex_;
  RID active_y_rid_;
  RID active_c_rid_;
  RID prev_y_rid_;
  RID prev_c_rid_;
  std::vector<float> mesh_vert_buf_;
  std::vector<uint32_t> mesh_idx_buf_;

  void release_rd_rids() {
    RenderingServer *rs = RenderingServer::get_singleton();
    RenderingDevice *rd = rs ? rs->get_rendering_device() : nullptr;
    if (y_tex_.is_valid()) {
      y_tex_->set_texture_rd_rid(RID());
    }
    if (cbcr_tex_.is_valid()) {
      cbcr_tex_->set_texture_rd_rid(RID());
    }
    if (rd) {
      if (active_y_rid_.is_valid()) rd->free_rid(active_y_rid_);
      if (active_c_rid_.is_valid()) rd->free_rid(active_c_rid_);
      if (prev_y_rid_.is_valid()) rd->free_rid(prev_y_rid_);
      if (prev_c_rid_.is_valid()) rd->free_rid(prev_c_rid_);
    }
    active_y_rid_ = RID();
    active_c_rid_ = RID();
    prev_y_rid_ = RID();
    prev_c_rid_ = RID();
  }

protected:
  static void _bind_methods() {
    ClassDB::bind_method(D_METHOD("start_session", "enable_scene_reconstruction"), &GodotARKitBridge::start_session);
    ClassDB::bind_method(D_METHOD("pause_session"), &GodotARKitBridge::pause_session);
    ClassDB::bind_method(D_METHOD("reset_tracking"), &GodotARKitBridge::reset_tracking);
    ClassDB::bind_method(D_METHOD("shutdown_session"), &GodotARKitBridge::shutdown_session);
    ClassDB::bind_method(D_METHOD("supports_scene_reconstruction"), &GodotARKitBridge::supports_scene_reconstruction);
    ClassDB::bind_method(D_METHOD("tracking_interruptions"), &GodotARKitBridge::tracking_interruptions);
    ClassDB::bind_method(D_METHOD("get_camera"), &GodotARKitBridge::get_camera);
    ClassDB::bind_method(D_METHOD("update_camera_textures"), &GodotARKitBridge::update_camera_textures);
    ClassDB::bind_method(D_METHOD("get_planes"), &GodotARKitBridge::get_planes);
    ClassDB::bind_method(D_METHOD("get_lidar_meshes"), &GodotARKitBridge::get_lidar_meshes);
    ClassDB::bind_method(D_METHOD("raycast_floor", "norm_x", "norm_y"), &GodotARKitBridge::raycast_floor);
    ClassDB::bind_method(D_METHOD("get_motion"), &GodotARKitBridge::get_motion);
  }

public:
  GodotARKitBridge() {
    y_tex_.instantiate();
    cbcr_tex_.instantiate();
    mesh_vert_buf_.reserve(4096 * 3);
    mesh_idx_buf_.reserve(8192 * 3);
  }

  ~GodotARKitBridge() override {
    release_rd_rids();
    godot_ar_shutdown_session();
  }

  bool start_session(bool enable_scene_reconstruction) {
    return godot_ar_start_session(enable_scene_reconstruction);
  }

  void pause_session() {
    release_rd_rids();
    godot_ar_pause_session();
  }

  void reset_tracking() {
    release_rd_rids();
    godot_ar_reset_tracking();
  }

  void shutdown_session() {
    release_rd_rids();
    godot_ar_shutdown_session();
  }

  bool supports_scene_reconstruction() const {
    return godot_ar_supports_scene_reconstruction();
  }

  int64_t tracking_interruptions() const {
    return (int64_t)godot_ar_tracking_interruptions();
  }

  Dictionary get_camera() const {
    Dictionary out;
    GodotARCameraPacket pkt;
    if (!godot_ar_get_camera(&pkt) || !pkt.hasFrame) {
      out["has_frame"] = false;
      return out;
    }
    out["has_frame"] = true;
    out["tracking_state"] = pkt.trackingState;
    out["tracking_reason"] = pkt.trackingReason;
    out["view_transform"] = simd_mat4_to_godot_transform(pkt.cameraTransform);
    out["fov_y"] = pkt.fovYDeg;
    // Inverted displayTransform maps screen UV (0..1) -> pixelBuffer UV (0..1).
    out["uv_row0"] = Vector4(pkt.uvTransform[0], pkt.uvTransform[2], pkt.uvTransform[4], 0.0f);
    out["uv_row1"] = Vector4(pkt.uvTransform[1], pkt.uvTransform[3], pkt.uvTransform[5], 0.0f);
    out["has_light_estimate"] = pkt.hasLightEstimate;
    out["ambient_intensity"] = pkt.ambientIntensity;
    out["color_temperature"] = pkt.ambientColorTemperature;
    out["frame_index"] = (int64_t)pkt.frameIndex;
    return out;
  }

  Dictionary update_camera_textures() {
    Dictionary out;
    RenderingServer *rs = RenderingServer::get_singleton();
    RenderingDevice *rd = rs ? rs->get_rendering_device() : nullptr;
    if (!rd) {
      out["ok"] = false;
      return out;
    }

    void *y_ptr = nullptr;
    void *c_ptr = nullptr;
    int32_t w_y = 0, h_y = 0, w_c = 0, h_c = 0;
    if (!godot_ar_acquire_camera_textures_ex(&y_ptr, &c_ptr, &w_y, &h_y, &w_c, &h_c) ||
        y_ptr == nullptr || c_ptr == nullptr || w_y <= 0 || h_y <= 0 || w_c <= 0 || h_c <= 0) {
      out["ok"] = false;
      return out;
    }

    RID new_y = rd->texture_create_from_extension(
        RenderingDevice::TEXTURE_TYPE_2D,
        RenderingDevice::DATA_FORMAT_R8_UNORM,
        RenderingDevice::TEXTURE_SAMPLES_1,
        RenderingDevice::TEXTURE_USAGE_SAMPLING_BIT,
        (uint64_t)y_ptr,
        (uint64_t)w_y,
        (uint64_t)h_y,
        1,
        1,
        1);
    RID new_c = rd->texture_create_from_extension(
        RenderingDevice::TEXTURE_TYPE_2D,
        RenderingDevice::DATA_FORMAT_R8G8_UNORM,
        RenderingDevice::TEXTURE_SAMPLES_1,
        RenderingDevice::TEXTURE_USAGE_SAMPLING_BIT,
        (uint64_t)c_ptr,
        (uint64_t)w_c,
        (uint64_t)h_c,
        1,
        1,
        1);

    if (!new_y.is_valid() || !new_c.is_valid()) {
      if (new_y.is_valid()) rd->free_rid(new_y);
      if (new_c.is_valid()) rd->free_rid(new_c);
      out["ok"] = false;
      return out;
    }

    y_tex_->set_texture_rd_rid(new_y);
    cbcr_tex_->set_texture_rd_rid(new_c);

    // Free the N-2 RID while keeping the previous frame valid for any in-flight Metal command buffer.
    if (prev_y_rid_.is_valid()) rd->free_rid(prev_y_rid_);
    if (prev_c_rid_.is_valid()) rd->free_rid(prev_c_rid_);
    prev_y_rid_ = active_y_rid_;
    prev_c_rid_ = active_c_rid_;
    active_y_rid_ = new_y;
    active_c_rid_ = new_c;

    out["ok"] = true;
    out["y_texture"] = y_tex_;
    out["cbcr_texture"] = cbcr_tex_;
    out["width"] = w_y;
    out["height"] = h_y;
    return out;
  }

  Array get_planes() const {
    Array result;
    std::vector<GodotARPlanePacket> buf(GODOT_AR_MAX_PLANES);
    int32_t count = godot_ar_copy_planes(buf.data(), GODOT_AR_MAX_PLANES);
    for (int32_t i = 0; i < count; ++i) {
      const GodotARPlanePacket &p = buf[i];
      Dictionary d;
      d["identifier"] = String(p.identifier);
      d["alignment"] = p.alignment;
      d["classification"] = p.classification;
      d["center"] = Vector3(p.center[0], p.center[1], p.center[2]);
      d["extent"] = Vector2(p.extent[0], p.extent[1]);
      d["transform"] = simd_mat4_to_godot_transform(p.transform);
      result.append(d);
    }
    return result;
  }

  Array get_lidar_meshes() {
    Array result;
    int32_t count = godot_ar_get_mesh_anchor_count();
    if (count > GODOT_AR_MAX_MESH_ANCHORS) count = GODOT_AR_MAX_MESH_ANCHORS;

    if ((int32_t)mesh_vert_buf_.size() < GODOT_AR_MAX_MESH_VERTICES * 3) {
      mesh_vert_buf_.resize(GODOT_AR_MAX_MESH_VERTICES * 3);
    }
    if ((int32_t)mesh_idx_buf_.size() < GODOT_AR_MAX_MESH_INDICES) {
      mesh_idx_buf_.resize(GODOT_AR_MAX_MESH_INDICES);
    }

    for (int32_t i = 0; i < count; ++i) {
      char id_buf[40] = {0};
      uint64_t version = 0;
      int32_t v_count = 0;
      int32_t i_count = 0;
      if (!godot_ar_copy_mesh_anchor(
              i, id_buf, &version,
              mesh_vert_buf_.data(), GODOT_AR_MAX_MESH_VERTICES, &v_count,
              mesh_idx_buf_.data(), GODOT_AR_MAX_MESH_INDICES, &i_count)) {
        continue;
      }
      if (v_count <= 0 || i_count <= 0) continue;

      PackedVector3Array verts;
      verts.resize(v_count);
      Vector3 *v_ptr = verts.ptrw();
      for (int32_t v = 0; v < v_count; ++v) {
        v_ptr[v] = Vector3(
            mesh_vert_buf_[v * 3 + 0],
            mesh_vert_buf_[v * 3 + 1],
            mesh_vert_buf_[v * 3 + 2]);
      }

      PackedInt32Array indices;
      indices.resize(i_count);
      int32_t *i_ptr = indices.ptrw();
      for (int32_t idx = 0; idx < i_count; ++idx) {
        i_ptr[idx] = (int32_t)mesh_idx_buf_[idx];
      }

      Dictionary d;
      d["identifier"] = String(id_buf);
      d["version"] = (int64_t)version;
      d["vertices"] = verts;
      d["indices"] = indices;
      result.append(d);
    }
    return result;
  }

  Dictionary raycast_floor(double norm_x, double norm_y) const {
    Dictionary out;
    float pos[3] = {0.0f, 0.0f, 0.0f};
    float normal[3] = {0.0f, 1.0f, 0.0f};
    if (!godot_ar_raycast_floor((float)norm_x, (float)norm_y, pos, normal)) {
      out["hit"] = false;
      return out;
    }
    out["hit"] = true;
    out["position"] = Vector3(pos[0], pos[1], pos[2]);
    out["normal"] = Vector3(normal[0], normal[1], normal[2]);
    return out;
  }

  Dictionary get_motion() const {
    Dictionary out;
    GodotMotionPacket m;
    if (!godot_ar_get_motion(&m)) {
      out["available"] = false;
      return out;
    }
    out["available"] = true;
    out["tilt_steer"] = m.tiltSteer;
    out["gravity"] = Vector3(m.gravity[0], m.gravity[1], m.gravity[2]);
    return out;
  }
};

static GodotARKitBridge *g_arkit_singleton = nullptr;

static void initialize_godot_arkit_module(ModuleInitializationLevel p_level) {
  if (p_level != MODULE_INITIALIZATION_LEVEL_SCENE) {
    return;
  }
  GDREGISTER_CLASS(GodotARKitBridge);
  if (g_arkit_singleton == nullptr) {
    g_arkit_singleton = memnew(GodotARKitBridge);
    Engine::get_singleton()->register_singleton("GodotARKitBridge", g_arkit_singleton);
  }
}

static void uninitialize_godot_arkit_module(ModuleInitializationLevel p_level) {
  if (p_level != MODULE_INITIALIZATION_LEVEL_SCENE) {
    return;
  }
  if (g_arkit_singleton != nullptr) {
    Engine::get_singleton()->unregister_singleton("GodotARKitBridge");
    memdelete(g_arkit_singleton);
    g_arkit_singleton = nullptr;
  }
}

extern "C" {
GDExtensionBool GDE_EXPORT godot_arkit_bridge_init(
    GDExtensionInterfaceGetProcAddress p_get_proc_address,
    const GDExtensionClassLibraryPtr p_library,
    GDExtensionInitialization *r_initialization) {
  godot::GDExtensionBinding::InitObject init_obj(p_get_proc_address, p_library, r_initialization);
  init_obj.register_initializer(initialize_godot_arkit_module);
  init_obj.register_terminator(uninitialize_godot_arkit_module);
  init_obj.set_minimum_library_initialization_level(MODULE_INITIALIZATION_LEVEL_SCENE);
  return init_obj.init();
}
}
