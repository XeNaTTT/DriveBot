#import "GodotARKitBridge.h"

#if defined(__APPLE__) && TARGET_OS_IOS
#import <ARKit/ARKit.h>
#import <CoreMotion/CoreMotion.h>
#import <CoreVideo/CoreVideo.h>
#import <Metal/Metal.h>
#import <UIKit/UIKit.h>
#import <math.h>
#import <string.h>

static inline bool godot_ar_is_finite_f(float v) { return isfinite(v); }

static inline bool godot_ar_is_finite_vec3(simd_float3 v) {
  return isfinite(v.x) && isfinite(v.y) && isfinite(v.z);
}

static inline bool godot_ar_is_finite_mat4(simd_float4x4 m) {
  for (int c = 0; c < 4; ++c) {
    if (!isfinite(m.columns[c].x) || !isfinite(m.columns[c].y) ||
        !isfinite(m.columns[c].z) || !isfinite(m.columns[c].w)) {
      return false;
    }
  }
  return true;
}

static int32_t godot_ar_classify_plane(ARPlaneAnchorClassification classification) {
  if (@available(iOS 12.0, *)) {
    switch (classification) {
      case ARPlaneAnchorClassificationFloor: return 1;
      case ARPlaneAnchorClassificationTable: return 2;
      case ARPlaneAnchorClassificationWall: return 3;
      case ARPlaneAnchorClassificationSeat: return 4;
      case ARPlaneAnchorClassificationCeiling: return 5;
      default: return 0;
    }
  }
  return 0;
}

@interface GodotARKitSessionOwner : NSObject <ARSessionDelegate>
@property(nonatomic, strong, nullable) ARSession *session;
@property(nonatomic, strong, nullable) CMMotionManager *motion;
@property(nonatomic, assign) CVMetalTextureCacheRef textureCache;
@property(nonatomic, assign) CVMetalTextureRef retainedY;
@property(nonatomic, assign) CVMetalTextureRef retainedCbCr;
@property(nonatomic, strong) NSMutableArray<ARPlaneAnchor *> *planes;
@property(nonatomic, assign) uint64_t frameIndex;
@property(nonatomic, assign) uint32_t interruptions;
@property(nonatomic, assign) double neutralTilt;
@property(nonatomic, assign) bool hasNeutralTilt;
@property(nonatomic, assign) float filteredTilt;
@property(nonatomic, assign) float gravityX;
@property(nonatomic, assign) float gravityY;
@property(nonatomic, assign) float gravityZ;
@end

@implementation GodotARKitSessionOwner

+ (instancetype)shared {
  static GodotARKitSessionOwner *instance = nil;
  static dispatch_once_t onceToken;
  dispatch_once(&onceToken, ^{
    instance = [[GodotARKitSessionOwner alloc] init];
  });
  return instance;
}

- (instancetype)init {
  if ((self = [super init])) {
    _planes = [NSMutableArray arrayWithCapacity:GODOT_AR_MAX_PLANES];
    _textureCache = NULL;
    _retainedY = NULL;
    _retainedCbCr = NULL;
  }
  return self;
}

- (void)dealloc {
  [self releaseTextures];
  if (_textureCache != NULL) {
    CFRelease(_textureCache);
    _textureCache = NULL;
  }
}

- (void)releaseTextures {
  if (_retainedY != NULL) {
    CFRelease(_retainedY);
    _retainedY = NULL;
  }
  if (_retainedCbCr != NULL) {
    CFRelease(_retainedCbCr);
    _retainedCbCr = NULL;
  }
}

- (void)session:(ARSession *)session didUpdateFrame:(ARFrame *)frame {
  if (session != _session || frame == nil) return;
  _frameIndex += 1;
}

- (void)session:(ARSession *)session didAddAnchors:(NSArray<ARAnchor *> *)anchors {
  if (session != _session) return;
  @synchronized(_planes) {
    for (ARAnchor *anchor in anchors) {
      if (![anchor isKindOfClass:[ARPlaneAnchor class]]) continue;
      if (_planes.count >= GODOT_AR_MAX_PLANES) break;
      [_planes addObject:(ARPlaneAnchor *)anchor];
    }
  }
}

- (void)session:(ARSession *)session didUpdateAnchors:(NSArray<ARAnchor *> *)anchors {
  if (session != _session) return;
  @synchronized(_planes) {
    for (ARAnchor *anchor in anchors) {
      if (![anchor isKindOfClass:[ARPlaneAnchor class]]) continue;
      NSUInteger idx = [_planes indexOfObjectPassingTest:^BOOL(ARPlaneAnchor *p, NSUInteger i, BOOL *stop) {
        return [p.identifier isEqual:anchor.identifier];
      }];
      if (idx != NSNotFound) {
        _planes[idx] = (ARPlaneAnchor *)anchor;
      } else if (_planes.count < GODOT_AR_MAX_PLANES) {
        [_planes addObject:(ARPlaneAnchor *)anchor];
      }
    }
  }
}

- (void)session:(ARSession *)session didRemoveAnchors:(NSArray<ARAnchor *> *)anchors {
  if (session != _session) return;
  @synchronized(_planes) {
    for (ARAnchor *anchor in anchors) {
      NSUInteger idx = [_planes indexOfObjectPassingTest:^BOOL(ARPlaneAnchor *p, NSUInteger i, BOOL *stop) {
        return [p.identifier isEqual:anchor.identifier];
      }];
      if (idx != NSNotFound) {
        [_planes removeObjectAtIndex:idx];
      }
    }
  }
}

- (void)sessionWasInterrupted:(ARSession *)session {
  if (session != _session) return;
  _interruptions += 1;
}

- (void)session:(ARSession *)session didFailWithError:(NSError *)error {
  if (session != _session) return;
  _interruptions += 1;
}

@end

bool godot_ar_validate_mesh_counts(int32_t vertexCount, int32_t faceCount,
                                   int32_t vertexBytes, int32_t indexBytes,
                                   int32_t bytesPerIndex) {
  if (vertexCount <= 0 || vertexCount > GODOT_AR_MAX_MESH_VERTICES) return false;
  if (faceCount <= 0 || faceCount * 3 > GODOT_AR_MAX_MESH_INDICES) return false;
  if (vertexBytes <= 0 || vertexBytes > GODOT_AR_MAX_BUFFER_BYTES) return false;
  if (indexBytes <= 0 || indexBytes > GODOT_AR_MAX_BUFFER_BYTES) return false;
  if (bytesPerIndex != 2 && bytesPerIndex != 4) return false;
  int64_t expectedIndexBytes = (int64_t)faceCount * 3 * (int64_t)bytesPerIndex;
  return expectedIndexBytes <= (int64_t)indexBytes;
}

bool godot_ar_supports_scene_reconstruction(void) {
  if (@available(iOS 13.4, *)) {
    return [ARWorldTrackingConfiguration supportsSceneReconstruction:ARSceneReconstructionMeshWithClassification];
  }
  return false;
}

bool godot_ar_start_session(bool enableSceneReconstruction) {
  if (![ARWorldTrackingConfiguration isSupported]) return false;
  GodotARKitSessionOwner *owner = [GodotARKitSessionOwner shared];
  if (owner.session == nil) {
    owner.session = [[ARSession alloc] init];
    owner.session.delegateQueue = dispatch_get_main_queue();
    owner.session.delegate = owner;
  }
  ARWorldTrackingConfiguration *config = [[ARWorldTrackingConfiguration alloc] init];
  config.worldAlignment = ARWorldAlignmentGravity;
  config.planeDetection = ARPlaneDetectionHorizontal | ARPlaneDetectionVertical;
  config.environmentTexturing = AREnvironmentTexturingAutomatic;
  if (enableSceneReconstruction && godot_ar_supports_scene_reconstruction()) {
    if (@available(iOS 13.4, *)) {
      config.sceneReconstruction = ARSceneReconstructionMeshWithClassification;
    }
  }
  if (owner.textureCache == NULL) {
    id<MTLDevice> device = MTLCreateSystemDefaultDevice();
    if (device != nil) {
      CVMetalTextureCacheCreate(kCFAllocatorDefault, NULL, device, NULL, &owner.textureCache);
    }
  }
  [owner.session runWithConfiguration:config options:ARSessionRunOptionResetTracking | ARSessionRunOptionRemoveExistingAnchors];

  if (owner.motion == nil) {
    owner.motion = [[CMMotionManager alloc] init];
  }
  if (owner.motion.isDeviceMotionAvailable && !owner.motion.isDeviceMotionActive) {
    owner.hasNeutralTilt = false;
    owner.filteredTilt = 0.0f;
    owner.motion.deviceMotionUpdateInterval = 1.0 / 60.0;
    [owner.motion startDeviceMotionUpdatesToQueue:[NSOperationQueue mainQueue]
                                      withHandler:^(CMDeviceMotion *sample, NSError *err) {
      if (sample == nil || err != nil) return;
      double rawTilt = -sample.gravity.y; // Default landscape-left gravity axis
      if (!owner.hasNeutralTilt) {
        owner.neutralTilt = rawTilt;
        owner.hasNeutralTilt = true;
      }
      double delta = rawTilt - owner.neutralTilt;
      double deadZone = sin(3.0 * M_PI / 180.0);
      double mag = fabs(delta);
      float target = 0.0f;
      if (mag > deadZone) {
        double norm = (mag - deadZone) / (sin(35.0 * M_PI / 180.0) - deadZone);
        if (norm > 1.0) norm = 1.0;
        target = (float)(delta < 0 ? -norm : norm);
      }
      owner.filteredTilt += (target - owner.filteredTilt) * 0.28f;
      owner.gravityX = (float)sample.gravity.x;
      owner.gravityY = (float)sample.gravity.y;
      owner.gravityZ = (float)sample.gravity.z;
    }];
  }
  return true;
}

void godot_ar_pause_session(void) {
  GodotARKitSessionOwner *owner = [GodotARKitSessionOwner shared];
  [owner.session pause];
  [owner.motion stopDeviceMotionUpdates];
  [owner releaseTextures];
}

void godot_ar_reset_tracking(void) {
  GodotARKitSessionOwner *owner = [GodotARKitSessionOwner shared];
  if (owner.session == nil) return;
  @synchronized(owner.planes) { [owner.planes removeAllObjects]; }
  owner.hasNeutralTilt = false;
  godot_ar_start_session(godot_ar_supports_scene_reconstruction());
}

void godot_ar_shutdown_session(void) {
  godot_ar_pause_session();
  GodotARKitSessionOwner *owner = [GodotARKitSessionOwner shared];
  owner.session.delegate = nil;
  owner.session = nil;
  @synchronized(owner.planes) { [owner.planes removeAllObjects]; }
}

bool godot_ar_get_camera(GodotARCameraPacket *outPacket) {
  if (outPacket == NULL) return false;
  memset(outPacket, 0, sizeof(*outPacket));
  ARFrame *frame = [GodotARKitSessionOwner shared].session.currentFrame;
  if (frame == nil || frame.camera == nil) return false;
  ARCamera *camera = frame.camera;
  switch (camera.trackingState) {
    case ARTrackingStateNormal: outPacket->trackingState = 2; break;
    case ARTrackingStateLimited: outPacket->trackingState = 1; break;
    default: outPacket->trackingState = 0; break;
  }
  outPacket->trackingReason = (int32_t)camera.trackingStateReason;
  outPacket->timestamp = frame.timestamp;
  outPacket->frameIndex = [GodotARKitSessionOwner shared].frameIndex;

  CGSize viewport = [UIScreen mainScreen].bounds.size;
  if (viewport.width < 1 || viewport.height < 1) return false;
  simd_float4x4 view = [camera viewMatrixForOrientation:UIInterfaceOrientationLandscapeRight];
  simd_float4x4 proj = [camera projectionMatrixForOrientation:UIInterfaceOrientationLandscapeRight
                                                viewportSize:viewport
                                                       zNear:0.01f
                                                        zFar:25.0f];
  if (!godot_ar_is_finite_mat4(view) || !godot_ar_is_finite_mat4(proj)) return false;
  memcpy(outPacket->viewMatrix, &view, sizeof(float) * 16);
  memcpy(outPacket->projectionMatrix, &proj, sizeof(float) * 16);
  simd_float3 pos = camera.transform.columns[3].xyz;
  if (!godot_ar_is_finite_vec3(pos)) return false;
  outPacket->cameraPosition[0] = pos.x;
  outPacket->cameraPosition[1] = pos.y;
  outPacket->cameraPosition[2] = pos.z;
  outPacket->hasFrame = true;
  return true;
}

int32_t godot_ar_copy_planes(GodotARPlanePacket *outPlanes, int32_t maxCount) {
  if (outPlanes == NULL || maxCount <= 0) return 0;
  GodotARKitSessionOwner *owner = [GodotARKitSessionOwner shared];
  int32_t limit = maxCount < GODOT_AR_MAX_PLANES ? maxCount : GODOT_AR_MAX_PLANES;
  int32_t copied = 0;
  @synchronized(owner.planes) {
    for (ARPlaneAnchor *plane in owner.planes) {
      if (copied >= limit) break;
      if (!godot_ar_is_finite_mat4(plane.transform)) continue;
      if (!godot_ar_is_finite_f(plane.extent.x) || !godot_ar_is_finite_f(plane.extent.z)) continue;
      GodotARPlanePacket *dst = &outPlanes[copied];
      memset(dst, 0, sizeof(*dst));
      strlcpy(dst->identifier, plane.identifier.UUIDString.UTF8String ?: "", sizeof(dst->identifier));
      dst->alignment = plane.alignment == ARPlaneAnchorAlignmentHorizontal ? 0 : 1;
      dst->classification = godot_ar_classify_plane(plane.classification);
      dst->center[0] = plane.center.x;
      dst->center[1] = plane.center.y;
      dst->center[2] = plane.center.z;
      dst->extent[0] = plane.extent.x;
      dst->extent[1] = plane.extent.z;
      memcpy(dst->transform, &plane.transform, sizeof(float) * 16);
      copied += 1;
    }
  }
  return copied;
}

bool godot_ar_raycast_floor(float screenX, float screenY, float outWorldPos[3], float outNormal[3]) {
  if (outWorldPos == NULL || outNormal == NULL) return false;
  if (!isfinite(screenX) || !isfinite(screenY)) return false;
  ARSession *session = [GodotARKitSessionOwner shared].session;
  ARFrame *frame = session.currentFrame;
  if (frame == nil) return false;
  ARRaycastQuery *query = [frame raycastQueryFromPoint:CGPointMake(screenX, screenY)
                                      allowingTarget:ARRaycastTargetExistingPlaneGeometry
                                           alignment:ARRaycastTargetAlignmentHorizontal];
  if (query == nil) return false;
  NSArray<ARRaycastResult *> *results = [session raycast:query];
  ARRaycastResult *first = results.firstObject;
  if (first == nil || !godot_ar_is_finite_mat4(first.worldTransform)) return false;
  simd_float3 pos = first.worldTransform.columns[3].xyz;
  simd_float3 up = first.worldTransform.columns[1].xyz;
  if (!godot_ar_is_finite_vec3(pos) || !godot_ar_is_finite_vec3(up)) return false;
  outWorldPos[0] = pos.x; outWorldPos[1] = pos.y; outWorldPos[2] = pos.z;
  outNormal[0] = up.x; outNormal[1] = up.y; outNormal[2] = up.z;
  return true;
}

bool godot_ar_get_motion(GodotMotionPacket *outMotion) {
  if (outMotion == NULL) return false;
  GodotARKitSessionOwner *owner = [GodotARKitSessionOwner shared];
  outMotion->available = owner.motion != nil && owner.motion.isDeviceMotionActive;
  outMotion->tiltSteer = owner.filteredTilt;
  outMotion->gravity[0] = owner.gravityX;
  outMotion->gravity[1] = owner.gravityY;
  outMotion->gravity[2] = owner.gravityZ;
  return outMotion->available;
}

bool godot_ar_acquire_camera_textures(void **outYTexture, void **outCbCrTexture,
                                      int32_t *outWidth, int32_t *outHeight) {
  if (outYTexture == NULL || outCbCrTexture == NULL) return false;
  GodotARKitSessionOwner *owner = [GodotARKitSessionOwner shared];
  [owner releaseTextures];
  ARFrame *frame = owner.session.currentFrame;
  if (frame == nil || owner.textureCache == NULL) return false;
  CVPixelBufferRef pixelBuffer = frame.capturedImage;
  if (pixelBuffer == NULL) return false;
  size_t wY = CVPixelBufferGetWidthOfPlane(pixelBuffer, 0);
  size_t hY = CVPixelBufferGetHeightOfPlane(pixelBuffer, 0);
  size_t wC = CVPixelBufferGetWidthOfPlane(pixelBuffer, 1);
  size_t hC = CVPixelBufferGetHeightOfPlane(pixelBuffer, 1);
  if (wY == 0 || hY == 0 || wC == 0 || hC == 0) return false;
  CVReturn rY = CVMetalTextureCacheCreateTextureFromImage(
      kCFAllocatorDefault, owner.textureCache, pixelBuffer, NULL,
      MTLPixelFormatR8Unorm, wY, hY, 0, &owner.retainedY);
  CVReturn rC = CVMetalTextureCacheCreateTextureFromImage(
      kCFAllocatorDefault, owner.textureCache, pixelBuffer, NULL,
      MTLPixelFormatRG8Unorm, wC, hC, 1, &owner.retainedCbCr);
  if (rY != kCVReturnSuccess || rC != kCVReturnSuccess ||
      owner.retainedY == NULL || owner.retainedCbCr == NULL) {
    [owner releaseTextures];
    return false;
  }
  *outYTexture = (__bridge void *)CVMetalTextureGetTexture(owner.retainedY);
  *outCbCrTexture = (__bridge void *)CVMetalTextureGetTexture(owner.retainedCbCr);
  if (outWidth) *outWidth = (int32_t)wY;
  if (outHeight) *outHeight = (int32_t)hY;
  return true;
}

void godot_ar_release_camera_textures(void) {
  [[GodotARKitSessionOwner shared] releaseTextures];
}

uint32_t godot_ar_tracking_interruptions(void) {
  return [GodotARKitSessionOwner shared].interruptions;
}

#else
// Non-iOS stub compilation contract
bool godot_ar_validate_mesh_counts(int32_t vertexCount, int32_t faceCount,
                                   int32_t vertexBytes, int32_t indexBytes,
                                   int32_t bytesPerIndex) {
  if (vertexCount <= 0 || vertexCount > GODOT_AR_MAX_MESH_VERTICES) return false;
  if (faceCount <= 0 || faceCount * 3 > GODOT_AR_MAX_MESH_INDICES) return false;
  if (vertexBytes <= 0 || vertexBytes > GODOT_AR_MAX_BUFFER_BYTES) return false;
  if (indexBytes <= 0 || indexBytes > GODOT_AR_MAX_BUFFER_BYTES) return false;
  if (bytesPerIndex != 2 && bytesPerIndex != 4) return false;
  return (int64_t)faceCount * 3 * (int64_t)bytesPerIndex <= (int64_t)indexBytes;
}
bool godot_ar_supports_scene_reconstruction(void) { return false; }
bool godot_ar_start_session(bool enableSceneReconstruction) { (void)enableSceneReconstruction; return false; }
void godot_ar_pause_session(void) {}
void godot_ar_reset_tracking(void) {}
void godot_ar_shutdown_session(void) {}
bool godot_ar_get_camera(GodotARCameraPacket *outPacket) { (void)outPacket; return false; }
int32_t godot_ar_copy_planes(GodotARPlanePacket *outPlanes, int32_t maxCount) { (void)outPlanes; (void)maxCount; return 0; }
bool godot_ar_raycast_floor(float screenX, float screenY, float outWorldPos[3], float outNormal[3]) {
  (void)screenX; (void)screenY; (void)outWorldPos; (void)outNormal; return false;
}
bool godot_ar_get_motion(GodotMotionPacket *outMotion) { (void)outMotion; return false; }
bool godot_ar_acquire_camera_textures(void **outYTexture, void **outCbCrTexture, int32_t *outWidth, int32_t *outHeight) {
  (void)outYTexture; (void)outCbCrTexture; (void)outWidth; (void)outHeight; return false;
}
void godot_ar_release_camera_textures(void) {}
uint32_t godot_ar_tracking_interruptions(void) { return 0; }
#endif
