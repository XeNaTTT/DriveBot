import Foundation
import DriveBotJolt
import os
import simd

struct PlacementContactError: LocalizedError {
  var errorDescription: String? {
    "Kein stabiler Bodenkontakt. Bitte eine freie Bodenfläche anvisieren."
  }
}

/// Owns every Jolt call on one queue. Completions return to the main thread, so
/// the physics boundary never mutates RealityKit or UIKit objects.
final class SerializedJoltWorld {
  private let queue = DispatchQueue(label: "de.drivebot.physics", qos: .userInteractive)
  private let world = DBJoltWorld()
  private var trafficIDs = Set<UUID>() // queue only

  func prepareVehicle(
    at position: SIMD3<Float>, heading: Float, profile: String,
    completion: @escaping @MainActor (Result<RallyPhysicsFrame, Error>) -> Void
  ) {
    queue.async { [world] in
      guard world.isOperational() else {
        let error = NSError(
          domain: "de.drivebot.jolt", code: 1,
          userInfo: [NSLocalizedDescriptionKey: "Die Jolt-Welt ist nicht bereit."])
        DispatchQueue.main.async { completion(.failure(error)) }
        return
      }
      Logger(subsystem:"de.drivebot",category:"ARPlacement").notice("[Placement] 07 Jolt world ready")
      do {
        try world.prepareVehicle(at: position, heading: heading, profile: profile)
        // The zero-step snapshot cannot prove suspension contact. Let the
        // unloaded vehicle settle before handing control to the player.
        world.setPaused(false)
        let step = 1.0 / 60.0
        var state = world.step(step)
        for _ in 1..<30 where state.success && state.groundedWheelCount < 4 {
          state = world.step(step)
        }
        world.setPaused(true)
        if state.success && (state.groundedWheelCount < 4 ||
          (state.chassis?.positionY ?? -.infinity) < position.y)
        {
          throw PlacementContactError()
        }
        let result = Self.decode(state).map(RallyPhysicsFrame.init)
        if case .failure = result { world.removeVehicle() }
        DispatchQueue.main.async { completion(result) }
      } catch {
        world.removeVehicle()
        DispatchQueue.main.async { completion(.failure(error)) }
      }
    }
  }

  func releaseTraffic() {
    queue.async { [self] in
      for id in trafficIDs { world.removeStaticMesh(id) }
      trafficIDs.removeAll()
    }
  }
  func removeVehicle() {
    releaseTraffic()
    queue.async { [world] in world.removeVehicle() }
  }
  func wings(_ enabled: Bool) { queue.async { [world] in world.setWingsInstalled(enabled) } }
  func boost(_ enabled: Bool) { queue.async { [world] in world.setBoostEnabled(enabled) } }
  func setPaused(_ paused: Bool) { queue.async { [world] in world.setPaused(paused) } }
  func step(_ elapsed: Double, input: SIMD3<Float> = .zero, opponents: [RaceDriverInput], traffic:[RallyTrafficInput] = [], stuntGeneration:UInt = 0, handbrake:Bool = false, completion: @escaping @MainActor (Result<RallyPhysicsFrame, Error>) -> Void) {
    queue.async { [world] in
      world.useStuntGeneration(stuntGeneration)
      let next = Set(traffic.map(\.id))
      for id in self.trafficIDs.subtracting(next) { world.removeStaticMesh(id) }
      self.trafficIDs = next
      for cmd in traffic {
        world.driveTraffic(cmd.id,at:cmd.position,rotation:cmd.rotation,velocity:cmd.velocity,
                           spin:cmd.spin,profile:cmd.profile,input:cmd.input)
      }
      world.setThrottle(input.x,brake:input.y,steering:input.z)
      world.setHandbrakeEnabled(handbrake)
      for cmd in opponents {
        world.driveOpponent(cmd.id,from:cmd.spawn,heading:cmd.heading,profile:cmd.profile,throttle:cmd.throttle,steering:cmd.steer,brake:cmd.brake)
      }
      let state = RallyPerformance.measure("Jolt step and encode") { world.step(elapsed) }
      let result = Self.decode(state).map(RallyPhysicsFrame.init)
      DispatchQueue.main.async { completion(result) }
    }
  }
  static func decode(_ state: DBJoltVehicleState) -> Result<DBJoltVehicleState, Error> {
    if state.success {
      guard state.chassis?.matrix != nil, state.speedMetersPerSecond.isFinite,
            state.speedMetersPerSecond >= 0, (0...4).contains(state.groundedWheelCount),
            state.landingSpeed.isFinite, state.lateralSlip.isFinite,
            state.timeStep.isFinite, state.timeStep >= 0, state.supportHeight.isFinite,
            !state.collided || (state.impactSpeed.isFinite && simd_length(state.impactPoint).isFinite),
            state.wheels.count == 4, state.wheels.enumerated().allSatisfy({ $0.offset == $0.element.wheelIndex && $0.element.matrix != nil }),
            state.opponents.values.allSatisfy({ $0.matrix != nil && $0.speed.isFinite && simd_length($0.velocity).isFinite && simd_length($0.spin).isFinite && $0.contactSpeed.isFinite && simd_length($0.contactPoint).isFinite }) else {
        return .failure(PhysicsFailure.invalidDecodedState(state))
      }
      return .success(state)
    }
    return .failure(PhysicsFailure(
      code: state.errorCode, description: state.errorMessage ?? "Jolt lieferte keine Fehlerbeschreibung.",
      operation: state.operation, simulationStep: state.simulationStep, timeStep: state.timeStep,
      expectedWheels: state.expectedWheelCount, outputWheels: state.outputWheelCount,
      transformsFinite: state.transformsFinite))
  }
  func updateActors(_ actors: [(UUID,SIMD3<Float>,SIMD3<Float>,Float)], completion: @escaping () -> Void) {
    queue.async { [world] in
      for (id,center,half,yaw) in actors { world.updateActor(id,center: center,halfSize: half,heading: yaw) }
      DispatchQueue.main.async(execute: completion)
    }
  }

  func afterPendingOperations(_ completion: @escaping () -> Void) {
    queue.async { DispatchQueue.main.async(execute: completion) }
  }
  func replaceStaticMesh(_ id: UUID, vertices: Data, indices: Data) {
    queue.async { [world] in world.replaceStaticMesh(id, vertices: vertices, indices: indices) }
  }
  func replaceFloor(at center: SIMD3<Float>, extent: SIMD2<Float>, heading: Float, identifier: UUID) {
    queue.async { [world] in
      world.replaceFloor(at: center, extent: extent, heading: heading, identifier: identifier)
    }
  }
  func removeStaticMesh(_ id: UUID) {
    queue.async { [world] in world.removeStaticMesh(id) }
  }
}

func isFiniteTransform(_ transform: simd_float4x4) -> Bool {
  (0..<4).allSatisfy { column in
    (0..<4).allSatisfy { row in transform[column][row].isFinite }
  }
}

extension DBJoltTransform {
  var matrix: simd_float4x4? {
    let values = [positionX, positionY, positionZ, rotationX, rotationY, rotationZ, rotationW]
    guard values.allSatisfy(\.isFinite), max(abs(positionX),abs(positionY),abs(positionZ)) <= 1000 else { return nil }
    let length = sqrt(rotationX * rotationX + rotationY * rotationY + rotationZ * rotationZ + rotationW * rotationW)
    guard length > 0.999, length < 1.001 else { return nil }
    var value = simd_float4x4(simd_quatf(ix: rotationX, iy: rotationY, iz: rotationZ, r: rotationW))
    value.columns.3 = SIMD4(positionX, positionY, positionZ, 1)
    return isFiniteTransform(value) ? value : nil
  }
}

struct PhysicsFailure: LocalizedError {
  let code: Int
  let description: String
  let operation: String
  let simulationStep: Int
  let timeStep: Double
  let expectedWheels: Int
  let outputWheels: Int
  let transformsFinite: Bool
  var errorDescription: String? { description }

  static func invalidDecodedState(_ state:RallyPhysicsFrame) -> PhysicsFailure {
    PhysicsFailure(code:15,description:"Ungültige Darstellung des Fahrzeugzustands",
      operation:"render.validate",simulationStep:state.simulationStep,timeStep:state.timeStep,
      expectedWheels:4,outputWheels:state.wheels.count,transformsFinite:false)
  }

  static func invalidDecodedState(_ state: DBJoltVehicleState) -> PhysicsFailure {
    PhysicsFailure(code: 15, description: "Swift-Dekodierung ergab keinen vollständigen, eindeutig zugeordneten Fahrzeugzustand.",
      operation: "step.decode-state", simulationStep: state.simulationStep, timeStep: state.timeStep,
      expectedWheels: 4, outputWheels: state.wheels.count, transformsFinite: false)
  }
}

// Copy bridge objects on the Jolt queue. No mutable Objective-C pose crosses into a scene.
struct RallyPose: Sendable {
  let matrix: simd_float4x4?
  let wheelIndex: Int
  let grounded: Bool
  let positionX,positionY,positionZ,speed,contactSpeed: Float
  let axles:[simd_float4x4]
  let velocity,spin,contactPoint: SIMD3<Float>
  init(_ value:DBJoltTransform) {
    axles = value.axles?.compactMap(\.matrix) ?? []
    matrix = value.matrix
    wheelIndex = value.wheelIndex
    grounded = value.grounded
    positionX = value.positionX
    positionY = value.positionY
    positionZ = value.positionZ
    speed = value.speed
    velocity = value.velocity; spin = value.spin
    contactSpeed = value.contactSpeed; contactPoint = value.contactPoint
  }
}

struct RallyPhysicsFrame: Sendable {
  let stunts: RallyStuntFrame
  let chassis: RallyPose?
  let wheels: [RallyPose]
  let opponents: [String:RallyPose]
  let speedMetersPerSecond, supportHeight, impactSpeed: Float
  let motionPhase: Int
  let driftLevel, turboLevel: Int
  let driftSliding, scanEdge: Bool
  let landingSpeed,lateralSlip: Float
  let impactPoint: SIMD3<Float>
  let impactCollider: String?
  let operation: String
  let simulationStep, groundedWheelCount, bodyCount, vehicleCount, floorCount, actorCount: Int
  let metalImpact: Bool
  let playerInitiated: Bool
  let collided, standstillHeld: Bool
  let timeStep: Double

  init(_ state:DBJoltVehicleState) {
    stunts = RallyStuntFrame(state)
    chassis = state.chassis.map(RallyPose.init)
    wheels = state.wheels.map(RallyPose.init)
    opponents = state.opponents.mapValues(RallyPose.init)
    speedMetersPerSecond = state.speedMetersPerSecond
    supportHeight = state.supportHeight
    motionPhase = state.motionPhase
    driftLevel = state.driftLevel
    turboLevel = state.turboLevel
    driftSliding = state.driftSliding
    scanEdge = state.scanEdge
    landingSpeed = state.landingSpeed; lateralSlip = state.lateralSlip
    impactSpeed = state.impactSpeed
    impactPoint = state.impactPoint
    impactCollider = state.impactCollider
    operation = state.operation
    simulationStep = state.simulationStep
    groundedWheelCount = state.groundedWheelCount
    bodyCount = Int(state.bodyCount)
    vehicleCount = Int(state.vehicleCount)
    floorCount = Int(state.floorCount)
    actorCount = Int(state.actorCount)
    metalImpact = state.metalImpact
    playerInitiated = state.playerInitiated
    collided = state.collided
    standstillHeld = state.standstillHeld
    timeStep = state.timeStep
  }
}
