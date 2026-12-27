#import <Foundation/Foundation.h>
#import <simd/simd.h>

NS_ASSUME_NONNULL_BEGIN

/// Explicit scalar transport avoids relying on NSValue's unsupported encoding
/// of simd_float4x4 (a C struct containing vector fields).
@interface DBJoltTransform : NSObject
@property(nonatomic, copy, nullable) NSArray<DBJoltTransform *> *axles;
@property(nonatomic) float speed;
@property(nonatomic) simd_float3 velocity;
@property(nonatomic) simd_float3 spin;
@property(nonatomic) float contactSpeed;
@property(nonatomic) simd_float3 contactPoint;
@property(nonatomic) BOOL grounded;
@property(nonatomic) NSInteger wheelIndex; // -1 for the chassis
@property(nonatomic) float positionX;
@property(nonatomic) float positionY;
@property(nonatomic) float positionZ;
@property(nonatomic) float rotationX;
@property(nonatomic) float rotationY;
@property(nonatomic) float rotationZ;
@property(nonatomic) float rotationW;
@end

/// Objective-C value type keeps all C++ ownership inside the pod.
@interface DBStuntEvent : NSObject
@property(nonatomic,copy) NSString *kind;
@property(nonatomic) float value;
@property(nonatomic) NSInteger points;
@end

@interface DBJoltVehicleState : NSObject
@property(nonatomic,copy,nullable) NSArray<DBStuntEvent *> *stuntEvents;
@property(nonatomic,copy,nullable) NSString *stuntActive;
@property(nonatomic) float stuntProgress;
@property(nonatomic) float stuntDistance;
@property(nonatomic) float stuntPeak;
@property(nonatomic) float stuntFactor;
@property(nonatomic) float bankedFactor;
@property(nonatomic) float stuntRemaining;
@property(nonatomic) NSInteger stuntTotal;
@property(nonatomic) NSInteger stuntChain;
@property(nonatomic) BOOL stuntInterrupted;
@property(nonatomic) BOOL success;
@property(nonatomic) NSInteger errorCode;
@property(nonatomic, copy, nullable) NSString *errorMessage;
@property(nonatomic, strong, nullable) DBJoltTransform *chassis;
@property(nonatomic, copy) NSArray<DBJoltTransform *> *wheels;
@property(nonatomic, copy) NSDictionary<NSString *, DBJoltTransform *> *opponents;
@property(nonatomic) float speedMetersPerSecond;
@property(nonatomic) float engineLimitRPM;
@property(nonatomic) float appliedThrottle;
@property(nonatomic) NSInteger driftLevel;
@property(nonatomic) NSInteger turboLevel;
@property(nonatomic) BOOL driftSliding;
@property(nonatomic) BOOL scanEdge;
@property(nonatomic) float appliedBrake;
@property(nonatomic) BOOL standstillHeld;
@property(nonatomic) float appliedSteering;
@property(nonatomic) NSInteger motionPhase;
@property(nonatomic) float landingSpeed;
@property(nonatomic) float lateralSlip;
@property(nonatomic) BOOL metalImpact;
@property(nonatomic) BOOL playerInitiated;
@property(nonatomic) BOOL collided;
@property(nonatomic) float impactSpeed;
@property(nonatomic) simd_float3 impactPoint;
@property(nonatomic, copy, nullable) NSString *impactCollider;
@property(nonatomic, copy) NSString *operation;
@property(nonatomic) NSInteger simulationStep;
@property(nonatomic) NSUInteger bodyCount;
@property(nonatomic) NSUInteger actorCount;
@property(nonatomic) NSUInteger floorCount;
@property(nonatomic) NSUInteger vehicleCount;
@property(nonatomic) double timeStep;
@property(nonatomic) NSInteger expectedWheelCount;
@property(nonatomic) NSInteger outputWheelCount;
@property(nonatomic) NSInteger groundedWheelCount;
@property(nonatomic) float supportHeight;
@property(nonatomic) BOOL transformsFinite;
@end

@interface DBJoltWorld : NSObject
/// Normal player speed target in AR metres per second, before NOS.
+ (float)normalSpeedForProfile:(NSString *)profile NS_SWIFT_NAME(normalSpeed(for:));
- (instancetype)init;
/// Confirms that the long-lived allocator, factory, jobs and physics system exist.
- (BOOL)isOperational;
/// Creates a complete vehicle transactionally. On failure no driveable body is
/// left in the world and `error` describes the failed validation/creation step.
- (BOOL)prepareVehicleAt:(simd_float3)position
                 heading:(float)heading
                 profile:(NSString *)profile
                   error:(NSError *_Nullable *_Nullable)error;
- (void)removeVehicle;
- (BOOL)isReady;
/// Signed throttle in [-1, 1]. Negative values request reverse.
- (void)setThrottle:(float)throttle brake:(float)brake steering:(float)steering;
- (void)setWingsInstalled:(BOOL)installed;
- (void)setBoostEnabled:(BOOL)enabled;
- (void)setHandbrakeEnabled:(BOOL)enabled;
- (void)setPaused:(BOOL)paused;
- (void)replaceStaticMesh:(NSUUID *)identifier
                  vertices:(NSData *)vertices
                   indices:(NSData *)indices;
- (void)updateActor:(NSUUID *)identifier center:(simd_float3)center halfSize:(simd_float3)halfSize heading:(float)heading
    NS_SWIFT_NAME(updateActor(_:center:halfSize:heading:));
- (nullable DBJoltTransform *)actorPose:(NSUUID *)identifier NS_SWIFT_NAME(actorPose(_:));
- (void)driveTraffic:(NSUUID *)identifier at:(simd_float3)position rotation:(simd_float4)rotation
            velocity:(simd_float3)velocity spin:(simd_float3)spin profile:(NSString *)profile input:(simd_float3)input
    NS_SWIFT_NAME(driveTraffic(_:at:rotation:velocity:spin:profile:input:));
- (void)driveOpponent:(NSUUID *)identifier from:(simd_float3)spawn heading:(float)heading profile:(NSString *)profile
             throttle:(float)throttle steering:(float)steering brake:(float)brake
    NS_SWIFT_NAME(driveOpponent(_:from:heading:profile:throttle:steering:brake:));
- (void)removeStaticMesh:(NSUUID *)identifier;
- (void)replaceFloorAt:(simd_float3)center
                extent:(simd_float2)extent
               heading:(float)heading
            identifier:(NSUUID *)identifier
    NS_SWIFT_NAME(replaceFloor(at:extent:heading:identifier:));
- (void)useStuntGeneration:(NSUInteger)generation NS_SWIFT_NAME(useStuntGeneration(_:));
- (DBJoltVehicleState *)step:(double)elapsedSeconds;
@end

NS_ASSUME_NONNULL_END
