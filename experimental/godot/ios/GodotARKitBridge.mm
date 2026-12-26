#import "GodotARKitBridge.h"

#if defined(__APPLE__) && TARGET_OS_IOS
#import <ARKit/ARKit.h>
#import <CoreGraphics/CoreGraphics.h>
#import <CoreMotion/CoreMotion.h>
#import <CoreVideo/CoreVideo.h>
#import <Metal/Metal.h>
#import <UIKit/UIKit.h>
#import <math.h>
#import <simd/simd.h>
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

static inline UIInterfaceOrientation godot_ar_active_orientation(void) {
  if (@available(iOS 13.0, *)) {
    for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
      if (scene.activationState != UISceneActivationStateForegroundActive &&
          scene.activationState != UISceneActivationStateForegroundInactive) {
        continue;
      }
      if ([scene isKindOfClass:[UIWindowScene class]]) {
        UIInterfaceOrientation o = ((UIWindowScene *)scene).interfaceOrientation;
        if (o == UIInterfaceOrientationLandscapeLeft ||
            o == UIInterfaceOrientationLandscapeRight) {
          return o;
        }
      }
    }
  }
  return UIInterfaceOrientationLandscapeRight;
}

static inline CGSize godot_ar_active_viewport(void) {
  CGSize sz = [UIScreen mainScreen].bounds.size;
  if (sz.width < sz.height) {
    // Ensure landscape dimensions match active orientation.
    return CGSizeMake(sz.height, sz.width);
  }
  return sz;
}

static int32_t godot_ar_classify_plane(ARPlaneClassification classification) {
  if (@available(iOS 12.0, *)) {
    switch (classification) {
      case ARPlaneClassificationFloor: return 1;
      case ARPlaneClassificationTable: return 2;
      case ARPlaneClassificationWall: return 3;
      case ARPlaneClassificationSeat: return 4;
      case ARPlaneClassificationCeiling: return 5;
      default: return 0;
    }
  }
  return 0;
}

@interface GodotARMeshEntry : NSObject
@property(nonatomic, strong) ARAnchor *anchor;
@property(nonatomic, assign) uint64_t version;
@end

@implementation GodotARMeshEntry
@end

@interface GodotARKitSessionOwner : NSObject <ARSessionDelegate>
@property(nonatomic, strong, nullable) ARSession *session;
@property(nonatomic, strong, nullable) CMMotionManager *motion;
@property(nonatomic, assign) CVMetalTextureCacheRef textureCache;
@property(nonatomic, assign) int texSlot;
@property(nonatomic, strong) NSMutableArray<ARPlaneAnchor *> *planes;
@property(nonatomic, strong) NSMutableArray<GodotARMeshEntry *> *meshEntries;
@property(nonatomic, assign) uint64_t frameIndex;
@property(nonatomic, assign) uint64_t nextMeshVersion;
@property(nonatomic, assign) uint32_t interruptions;
@property(nonatomic, assign) double neutralTilt;
@property(nonatomic, assign) bool hasNeutralTilt;
@property(nonatomic, assign) float filteredTilt;
@property(nonatomic, assign) float gravityX;
@property(nonatomic, assign) float gravityY;
@property(nonatomic, assign) float gravityZ;
@end

@implementation GodotARKitSessionOwner {
  CVMetalTextureRef _retainedY[2];
  CVMetalTextureRef _retainedCbCr[2];
}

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
    _meshEntries = [NSMutableArray arrayWithCapacity:GODOT_AR_MAX_MESH_ANCHORS];
    _textureCache = NULL;
    _texSlot = 0;
    _nextMeshVersion = 1;
    _retainedY[0] = NULL;
    _retainedY[1] = NULL;
    _retainedCbCr[0] = NULL;
    _retainedCbCr[1] = NULL;
  }
  return self;
}

- (void)dealloc {
  [self releaseAllTextures];
  if (_textureCache != NULL) {
    CFRelease(_textureCache);
    _textureCache = NULL;
  }
}

- (void)releaseSlot:(int)slot {
  int idx = slot & 1;
  if (_retainedY[idx] != NULL) {
    CFRelease(_retainedY[idx]);
    _retainedY[idx] = NULL;
  }
  if (_retainedCbCr[idx] != NULL) {
    CFRelease(_retainedCbCr[idx]);
    _retainedCbCr[idx] = NULL;
  }
}

- (void)storeY:(CVMetalTextureRef)yTex cbCr:(CVMetalTextureRef)cTex inSlot:(int)slot {
  int idx = slot & 1;
  [self releaseSlot:idx];
  _retainedY[idx] = yTex;
  _retainedCbCr[idx] = cTex;
}

- (void)releaseAllTextures {
  [self releaseSlot:0];
  [self releaseSlot:1];
  if (_textureCache != NULL) {
    CVMetalTextureCacheFlush(_textureCache, 0);
  }
}

- (void)session:(ARSession *)session didUpdateFrame:(ARFrame *)frame {
  if (session != _session || frame == nil) return;
  _frameIndex += 1;
}

- (void)upsertMeshAnchor:(ARAnchor *)anchor {
  if (@available(iOS 13.4, *)) {
    if (![anchor isKindOfClass:[ARMeshAnchor class]]) return;
    @synchronized(_meshEntries) {
      NSUInteger idx = [_meshEntries indexOfObjectPassingTest:^BOOL(GodotARMeshEntry *e, NSUInteger i, BOOL *stop) {
        return [e.anchor.identifier isEqual:anchor.identifier];
      }];
      if (idx != NSNotFound) {
        GodotARMeshEntry *entry = _meshEntries[idx];
        entry.anchor = anchor;
        entry.version = _nextMeshVersion++;
      } else if (_meshEntries.count < GODOT_AR_MAX_MESH_ANCHORS) {
        GodotARMeshEntry *entry = [[GodotARMeshEntry alloc] init];
        entry.anchor = anchor;
        entry.version = _nextMeshVersion++;
        [_meshEntries addObject:entry];
      }
    }
  }
}

- (void)session:(ARSession *)session didAddAnchors:(NSArray<ARAnchor *> *)anchors {
  if (session != _session) return;
  for (ARAnchor *anchor in anchors) {
    if ([anchor isKindOfClass:[ARPlaneAnchor class]]) {
      @synchronized(_planes) {
        if (_planes.count < GODOT_AR_MAX_PLANES) {
          [_planes addObject:(ARPlaneAnchor *)anchor];
        }
      }
    } else {
      [self upsertMeshAnchor:anchor];
    }
  }
}

- (void)session:(ARSession *)session didUpdateAnchors:(NSArray<ARAnchor *> *)anchors {
  if (session != _session) return;
  for (ARAnchor *anchor in anchors) {
    if ([anchor isKindOfClass:[ARPlaneAnchor class]]) {
      @synchronized(_planes) {
        NSUInteger idx = [_planes indexOfObjectPassingTest:^BOOL(ARPlaneAnchor *p, NSUInteger i, BOOL *stop) {
          return [p.identifier isEqual:anchor.identifier];
        }];
        if (idx != NSNotFound) {
          _planes[idx] = (ARPlaneAnchor *)anchor;
        } else if (_planes.count < GODOT_AR_MAX_PLANES) {
          [_planes addObject:(ARPlaneAnchor *)anchor];
        }
      }
    } else {
      [self upsertMeshAnchor:anchor];
    }
  }
}

- (void)session:(ARSession *)session didRemoveAnchors:(NSArray<ARAnchor *> *)anchors {
  if (session != _session) return;
  for (ARAnchor *anchor in anchors) {
    if ([anchor isKindOfClass:[ARPlaneAnchor class]]) {
      @synchronized(_planes) {
        NSUInteger idx = [_planes indexOfObjectPassingTest:^BOOL(ARPlaneAnchor *p, NSUInteger i, BOOL *stop) {
          return [p.identifier isEqual:anchor.identifier];
        }];
        if (idx != NSNotFound) {
          [_planes removeObjectAtIndex:idx];
        }
      }
    } else {
      @synchronized(_meshEntries) {
        NSUInteger idx = [_meshEntries indexOfObjectPassingTest:^BOOL(GodotARMeshEntry *e, NSUInteger i, BOOL *stop) {
          return [e.anchor.identifier isEqual:anchor.identifier];
        }];
        if (idx != NSNotFound) {
          [_meshEntries removeObjectAtIndex:idx];
        }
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
  config.lightEstimationEnabled = YES;
  if (enableSceneReconstruction && godot_ar_supports_scene_reconstruction()) {
    if (@available(iOS 13.4, *)) {
      config.sceneReconstruction = ARSceneReconstructionMeshWithClassification;
    }
  }
  if (owner.textureCache == NULL) {
    id<MTLDevice> device = MTLCreateSystemDefaultDevice();
    if (device != nil) {
      CVMetalTextureCacheRef cache = NULL;
      if (CVMetalTextureCacheCreate(kCFAllocatorDefault, NULL, device, NULL, &cache) == kCVReturnSuccess) {
        owner.textureCache = cache;
      }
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
      UIInterfaceOrientation orient = godot_ar_active_orientation();
      double tiltSign = (orient == UIInterfaceOrientationLandscapeLeft) ? 1.0 : -1.0;
      double rawTilt = tiltSign * sample.gravity.y;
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
  [owner releaseAllTextures];
}

void godot_ar_reset_tracking(void) {
  GodotARKitSessionOwner *owner = [GodotARKitSessionOwner shared];
  if (owner.session == nil) return;
  @synchronized(owner.planes) { [owner.planes removeAllObjects]; }
  @synchronized(owner.meshEntries) { [owner.meshEntries removeAllObjects]; }
  owner.hasNeutralTilt = false;
  godot_ar_start_session(godot_ar_supports_scene_reconstruction());
}

void godot_ar_shutdown_session(void) {
  godot_ar_pause_session();
  GodotARKitSessionOwner *owner = [GodotARKitSessionOwner shared];
  owner.session.delegate = nil;
  owner.session = nil;
  @synchronized(owner.planes) { [owner.planes removeAllObjects]; }
  @synchronized(owner.meshEntries) { [owner.meshEntries removeAllObjects]; }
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

  UIInterfaceOrientation orient = godot_ar_active_orientation();
  CGSize viewport = godot_ar_active_viewport();
  if (viewport.width < 1 || viewport.height < 1) return false;

  simd_float4x4 view = [camera viewMatrixForOrientation:orient];
  simd_float4x4 proj = [camera projectionMatrixForOrientation:orient
                                                viewportSize:viewport
                                                       zNear:0.01f
                                                        zFar:25.0f];
  if (!godot_ar_is_finite_mat4(view) || !godot_ar_is_finite_mat4(proj)) return false;

  simd_float4x4 camXform = simd_inverse(view);
  if (!godot_ar_is_finite_mat4(camXform)) return false;

  memcpy(outPacket->viewMatrix, &view, sizeof(float) * 16);
  memcpy(outPacket->projectionMatrix, &proj, sizeof(float) * 16);
  memcpy(outPacket->cameraTransform, &camXform, sizeof(float) * 16);

  simd_float3 pos = camXform.columns[3].xyz;
  if (!godot_ar_is_finite_vec3(pos)) return false;
  outPacket->cameraPosition[0] = pos.x;
  outPacket->cameraPosition[1] = pos.y;
  outPacket->cameraPosition[2] = pos.z;

  float p11 = fabsf(proj.columns[1].y);
  if (p11 > 0.0001f && isfinite(p11)) {
    outPacket->fovYDeg = (float)(2.0 * atan(1.0 / (double)p11) * (180.0 / M_PI));
  } else {
    outPacket->fovYDeg = 50.0f;
  }

  CGAffineTransform disp = [frame displayTransformForOrientation:orient viewportSize:viewport];
  CGAffineTransform invDisp = CGAffineTransformInvert(disp);
  outPacket->uvTransform[0] = (float)invDisp.a;
  outPacket->uvTransform[1] = (float)invDisp.b;
  outPacket->uvTransform[2] = (float)invDisp.c;
  outPacket->uvTransform[3] = (float)invDisp.d;
  outPacket->uvTransform[4] = (float)invDisp.tx;
  outPacket->uvTransform[5] = (float)invDisp.ty;

  if (frame.lightEstimate != nil) {
    float intensity = (float)frame.lightEstimate.ambientIntensity;
    float kelvin = (float)frame.lightEstimate.ambientColorTemperature;
    if (isfinite(intensity) && isfinite(kelvin)) {
      outPacket->ambientIntensity = intensity;
      outPacket->ambientColorTemperature = kelvin;
      outPacket->hasLightEstimate = true;
    }
  } else {
    outPacket->ambientIntensity = 1000.0f;
    outPacket->ambientColorTemperature = 6500.0f;
  }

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
      simd_float4x4 planeXform = plane.transform;
      memcpy(dst->transform, &planeXform, sizeof(float) * 16);
      copied += 1;
    }
  }
  return copied;
}

int32_t godot_ar_get_mesh_anchor_count(void) {
  GodotARKitSessionOwner *owner = [GodotARKitSessionOwner shared];
  @synchronized(owner.meshEntries) {
    return (int32_t)owner.meshEntries.count;
  }
}

bool godot_ar_copy_mesh_anchor(int32_t index, char outId[40], uint64_t *outVersion,
                               float *outWorldVertices, int32_t maxVertices, int32_t *outVertexCount,
                               uint32_t *outIndices, int32_t maxIndices, int32_t *outIndexCount) {
  if (index < 0 || outId == NULL || outVersion == NULL ||
      outWorldVertices == NULL || outVertexCount == NULL ||
      outIndices == NULL || outIndexCount == NULL) {
    return false;
  }
  *outVertexCount = 0;
  *outIndexCount = 0;

  if (@available(iOS 13.4, *)) {
    GodotARKitSessionOwner *owner = [GodotARKitSessionOwner shared];
    ARMeshAnchor *meshAnchor = nil;
    uint64_t version = 0;
    @synchronized(owner.meshEntries) {
      if (index >= (int32_t)owner.meshEntries.count) return false;
      GodotARMeshEntry *entry = owner.meshEntries[(NSUInteger)index];
      if (![entry.anchor isKindOfClass:[ARMeshAnchor class]]) return false;
      meshAnchor = (ARMeshAnchor *)entry.anchor;
      version = entry.version;
    }
    if (meshAnchor == nil || !godot_ar_is_finite_mat4(meshAnchor.transform)) return false;

    ARMeshGeometry *geo = meshAnchor.geometry;
    if (geo == nil || geo.vertices == nil || geo.faces == nil) return false;
    int32_t vCount = (int32_t)geo.vertices.count;
    int32_t fCount = (int32_t)geo.faces.count;
    int32_t vBytes = (int32_t)geo.vertices.buffer.length;
    int32_t iBytes = (int32_t)geo.faces.buffer.length;
    int32_t bpi = (int32_t)geo.faces.bytesPerIndex;
    if (!godot_ar_validate_mesh_counts(vCount, fCount, vBytes, iBytes, bpi)) return false;
    if (vCount > maxVertices || fCount * 3 > maxIndices) return false;

    const uint8_t *vBase = (const uint8_t *)geo.vertices.buffer.contents;
    const uint8_t *iBase = (const uint8_t *)geo.faces.buffer.contents;
    if (vBase == NULL || iBase == NULL) return false;

    size_t vOffset = (size_t)geo.vertices.offset;
    size_t vStride = (size_t)geo.vertices.stride;
    if (vOffset + (size_t)(vCount - 1) * vStride + sizeof(float) * 3 > (size_t)vBytes) {
      return false;
    }

    simd_float4x4 xform = meshAnchor.transform;
    for (int32_t v = 0; v < vCount; ++v) {
      float raw[3] = {0.0f, 0.0f, 0.0f};
      memcpy(raw, vBase + vOffset + (size_t)v * vStride, sizeof(raw));
      simd_float4 lp = simd_make_float4(raw[0], raw[1], raw[2], 1.0f);
      simd_float4 wp = simd_mul(xform, lp);
      if (!godot_ar_is_finite_vec3(wp.xyz)) return false;
      outWorldVertices[v * 3 + 0] = wp.x;
      outWorldVertices[v * 3 + 1] = wp.y;
      outWorldVertices[v * 3 + 2] = wp.z;
    }

    int32_t totalIndices = fCount * 3;
    for (int32_t idx = 0; idx < totalIndices; ++idx) {
      uint32_t val = 0;
      if (bpi == 4) {
        memcpy(&val, iBase + (size_t)idx * 4, 4);
      } else {
        uint16_t val16 = 0;
        memcpy(&val16, iBase + (size_t)idx * 2, 2);
        val = (uint32_t)val16;
      }
      if (val >= (uint32_t)vCount) return false;
      outIndices[idx] = val;
    }

    strlcpy(outId, meshAnchor.identifier.UUIDString.UTF8String ?: "", 40);
    *outVersion = version;
    *outVertexCount = vCount;
    *outIndexCount = totalIndices;
    return true;
  }
  return false;
}

bool godot_ar_raycast_floor(float normX, float normY, float outWorldPos[3], float outNormal[3]) {
  if (outWorldPos == NULL || outNormal == NULL) return false;
  if (!isfinite(normX) || !isfinite(normY)) return false;
  ARSession *session = [GodotARKitSessionOwner shared].session;
  ARFrame *frame = session.currentFrame;
  if (frame == nil) return false;

  UIInterfaceOrientation orient = godot_ar_active_orientation();
  CGSize viewport = godot_ar_active_viewport();
  CGFloat nx = (normX <= 1.0f && normX >= 0.0f) ? (CGFloat)normX : (CGFloat)normX / fmax(viewport.width, 1.0);
  CGFloat ny = (normY <= 1.0f && normY >= 0.0f) ? (CGFloat)normY : (CGFloat)normY / fmax(viewport.height, 1.0);
  CGAffineTransform disp = [frame displayTransformForOrientation:orient viewportSize:viewport];
  CGAffineTransform invDisp = CGAffineTransformInvert(disp);
  CGPoint screenPt = CGPointApplyAffineTransform(CGPointMake(nx, ny), invDisp);

  ARRaycastTarget targets[3] = {
    ARRaycastTargetExistingPlaneGeometry,
    ARRaycastTargetExistingPlaneInfinite,
    ARRaycastTargetEstimatedPlane,
  };
  for (int t = 0; t < 3; ++t) {
    ARRaycastQuery *query = [frame raycastQueryFromPoint:screenPt
                                          allowingTarget:targets[t]
                                               alignment:ARRaycastTargetAlignmentHorizontal];
    if (query == nil) continue;
    NSArray<ARRaycastResult *> *results = [session raycast:query];
    ARRaycastResult *first = results.firstObject;
    if (first != nil && godot_ar_is_finite_mat4(first.worldTransform)) {
      simd_float3 pos = first.worldTransform.columns[3].xyz;
      simd_float3 up = first.worldTransform.columns[1].xyz;
      if (godot_ar_is_finite_vec3(pos) && godot_ar_is_finite_vec3(up)) {
        outWorldPos[0] = pos.x; outWorldPos[1] = pos.y; outWorldPos[2] = pos.z;
        outNormal[0] = up.x; outNormal[1] = up.y; outNormal[2] = up.z;
        return true;
      }
    }
  }
  return false;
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

bool godot_ar_acquire_camera_textures_ex(void **outYTexture, void **outCbCrTexture,
                                         int32_t *outYWidth, int32_t *outYHeight,
                                         int32_t *outCWidth, int32_t *outCHeight) {
  if (outYTexture == NULL || outCbCrTexture == NULL) return false;
  GodotARKitSessionOwner *owner = [GodotARKitSessionOwner shared];
  ARFrame *frame = owner.session.currentFrame;
  if (frame == nil || owner.textureCache == NULL) return false;
  CVPixelBufferRef pixelBuffer = frame.capturedImage;
  if (pixelBuffer == NULL) return false;
  size_t wY = CVPixelBufferGetWidthOfPlane(pixelBuffer, 0);
  size_t hY = CVPixelBufferGetHeightOfPlane(pixelBuffer, 0);
  size_t wC = CVPixelBufferGetWidthOfPlane(pixelBuffer, 1);
  size_t hC = CVPixelBufferGetHeightOfPlane(pixelBuffer, 1);
  if (wY == 0 || hY == 0 || wC == 0 || hC == 0) return false;

  int nextSlot = (owner.texSlot + 1) & 1;
  CVMetalTextureRef newY = NULL;
  CVMetalTextureRef newC = NULL;
  CVReturn rY = CVMetalTextureCacheCreateTextureFromImage(
      kCFAllocatorDefault, owner.textureCache, pixelBuffer, NULL,
      MTLPixelFormatR8Unorm, wY, hY, 0, &newY);
  CVReturn rC = CVMetalTextureCacheCreateTextureFromImage(
      kCFAllocatorDefault, owner.textureCache, pixelBuffer, NULL,
      MTLPixelFormatRG8Unorm, wC, hC, 1, &newC);
  if (rY != kCVReturnSuccess || rC != kCVReturnSuccess || newY == NULL || newC == NULL) {
    if (newY != NULL) CFRelease(newY);
    if (newC != NULL) CFRelease(newC);
    return false;
  }

  [owner storeY:newY cbCr:newC inSlot:nextSlot];
  owner.texSlot = nextSlot;
  CVMetalTextureCacheFlush(owner.textureCache, 0);

  *outYTexture = (__bridge void *)CVMetalTextureGetTexture(newY);
  *outCbCrTexture = (__bridge void *)CVMetalTextureGetTexture(newC);
  if (outYWidth) *outYWidth = (int32_t)wY;
  if (outYHeight) *outYHeight = (int32_t)hY;
  if (outCWidth) *outCWidth = (int32_t)wC;
  if (outCHeight) *outCHeight = (int32_t)hC;
  return true;
}

bool godot_ar_acquire_camera_textures(void **outYTexture, void **outCbCrTexture,
                                      int32_t *outWidth, int32_t *outHeight) {
  return godot_ar_acquire_camera_textures_ex(outYTexture, outCbCrTexture, outWidth, outHeight, NULL, NULL);
}

void godot_ar_release_camera_textures(void) {
  [[GodotARKitSessionOwner shared] releaseAllTextures];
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
int32_t godot_ar_get_mesh_anchor_count(void) { return 0; }
bool godot_ar_copy_mesh_anchor(int32_t index, char outId[40], uint64_t *outVersion,
                               float *outWorldVertices, int32_t maxVertices, int32_t *outVertexCount,
                               uint32_t *outIndices, int32_t maxIndices, int32_t *outIndexCount) {
  (void)index; (void)outId; (void)outVersion; (void)outWorldVertices; (void)maxVertices;
  (void)outVertexCount; (void)outIndices; (void)maxIndices; (void)outIndexCount;
  return false;
}
bool godot_ar_raycast_floor(float normX, float normY, float outWorldPos[3], float outNormal[3]) {
  (void)normX; (void)normY; (void)outWorldPos; (void)outNormal; return false;
}
bool godot_ar_get_motion(GodotMotionPacket *outMotion) { (void)outMotion; return false; }
bool godot_ar_acquire_camera_textures_ex(void **outYTexture, void **outCbCrTexture,
                                         int32_t *outYWidth, int32_t *outYHeight,
                                         int32_t *outCWidth, int32_t *outCHeight) {
  (void)outYTexture; (void)outCbCrTexture; (void)outYWidth; (void)outYHeight;
  (void)outCWidth; (void)outCHeight; return false;
}
bool godot_ar_acquire_camera_textures(void **outYTexture, void **outCbCrTexture, int32_t *outWidth, int32_t *outHeight) {
  (void)outYTexture; (void)outCbCrTexture; (void)outWidth; (void)outHeight; return false;
}
void godot_ar_release_camera_textures(void) {}
uint32_t godot_ar_tracking_interruptions(void) { return 0; }
#endif
