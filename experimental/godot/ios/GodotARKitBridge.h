#pragma once
#include <stdbool.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

// Hard safety caps mirroring Classic's RallyMeshSnapshot / RallyFloorColliders budgets.
enum {
  GODOT_AR_MAX_PLANES = 48,
  GODOT_AR_MAX_MESH_ANCHORS = 48,
  GODOT_AR_MAX_MESH_VERTICES = 65536,
  GODOT_AR_MAX_MESH_INDICES = 393216,
  GODOT_AR_MAX_BUFFER_BYTES = 2 * 1024 * 1024
};

typedef struct {
  int32_t trackingState;   // 0=notAvailable, 1=limited, 2=normal
  int32_t trackingReason;  // ARCamera.TrackingState.Reason raw value
  bool hasFrame;
  bool hasLightEstimate;
  float viewMatrix[16];
  float projectionMatrix[16];
  float cameraTransform[16]; // World-space 6-DoF pose = inverse(viewMatrix)
  float cameraPosition[3];
  float fovYDeg;             // Vertical FOV in degrees matching ARCamera.projectionMatrix
  float uvTransform[6];      // Inverted displayTransform (a, b, c, d, tx, ty) for UV -> pixelBuffer UV
  float ambientIntensity;    // Lumens (~1000 = neutral)
  float ambientColorTemperature; // Kelvin (~6500 = neutral)
  double timestamp;
  uint64_t frameIndex;
} GodotARCameraPacket;

typedef struct {
  char identifier[40];
  int32_t alignment;       // 0=horizontal, 1=vertical
  int32_t classification;  // 0=other, 1=floor, 2=table, 3=wall, 4=seat, 5=ceiling
  float center[3];
  float extent[2];
  float transform[16];
} GodotARPlanePacket;

typedef struct {
  char identifier[40];
  int32_t vertexCount;
  int32_t indexCount;
  const float *vertices;       // 3 floats per vertex (world space, validated finite)
  const uint32_t *indices;     // 3 uint32 per triangle (bounds-checked)
  const uint8_t *classes;      // optional per-face classification (length = indexCount / 3)
  int32_t classCount;
} GodotARMeshSnapshot;

typedef struct {
  float tiltSteer;     // Normalized [-1, 1] landscape tilt steering
  float gravity[3];
  bool available;
} GodotMotionPacket;

// Lifecycle API (single active ARSession owned by this bridge).
bool godot_ar_start_session(bool enableSceneReconstruction);
void godot_ar_pause_session(void);
void godot_ar_reset_tracking(void);
void godot_ar_shutdown_session(void);

// Per-frame read-only snapshots (no raw ARMeshGeometry pointers exposed to Godot).
bool godot_ar_get_camera(GodotARCameraPacket *outPacket);
int32_t godot_ar_copy_planes(GodotARPlanePacket *outPlanes, int32_t maxCount);
bool godot_ar_raycast_floor(float normX, float normY, float outWorldPos[3], float outNormal[3]);
bool godot_ar_get_motion(GodotMotionPacket *outMotion);

// Bounded validated LiDAR ARMeshAnchor copy API (no raw ARMeshGeometry pointers leaked).
int32_t godot_ar_get_mesh_anchor_count(void);
bool godot_ar_copy_mesh_anchor(int32_t index, char outId[40], uint64_t *outVersion,
                               float *outWorldVertices, int32_t maxVertices, int32_t *outVertexCount,
                               uint32_t *outIndices, int32_t maxIndices, int32_t *outIndexCount);

// Safe double-buffered YCbCr camera texture handles (CVPixelBuffer -> Metal texture planes Y & CbCr).
bool godot_ar_acquire_camera_textures_ex(void **outYTexture, void **outCbCrTexture,
                                         int32_t *outYWidth, int32_t *outYHeight,
                                         int32_t *outCWidth, int32_t *outCHeight);
bool godot_ar_acquire_camera_textures(void **outYTexture, void **outCbCrTexture,
                                      int32_t *outWidth, int32_t *outHeight);
void godot_ar_release_camera_textures(void);

// Diagnostics counters
uint32_t godot_ar_tracking_interruptions(void);
bool godot_ar_supports_scene_reconstruction(void);

// Bounded validated mesh snapshot helper (prevents EXC_BAD_ACCESS).
bool godot_ar_validate_mesh_counts(int32_t vertexCount, int32_t faceCount,
                                   int32_t vertexBytes, int32_t indexBytes,
                                   int32_t bytesPerIndex);

#ifdef __cplusplus
}
#endif
