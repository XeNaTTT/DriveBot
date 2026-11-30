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

  func prepareVehicle(
    at position: SIMD3<Float>, heading: Float, profile: String,
    completion: @escaping (Result<DBJoltVehicleState, Error>) -> Void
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
        let result = Self.decode(state)
        if case .failure = result { world.removeVehicle() }
        DispatchQueue.main.async { completion(result) }
      } catch {
        world.removeVehicle()
        DispatchQueue.main.async { completion(.failure(error)) }
      }
    }
  }

  func removeVehicle() { queue.async { [world] in world.removeVehicle() } }
  func wings(_ enabled: Bool) { queue.async { [world] in world.setWingsInstalled(enabled) } }
  func boost(_ enabled: Bool) { queue.async { [world] in world.setBoostEnabled(enabled) } }
  func setPaused(_ paused: Bool) { queue.async { [world] in world.setPaused(paused) } }
  func step(_ elapsed: Double, input: SIMD3<Float> = .zero, opponents: [RaceDriverInput], completion: @escaping (Result<DBJoltVehicleState, Error>) -> Void) {
    queue.async { [world] in
      world.setThrottle(input.x,brake:input.y,steering:input.z)
      for cmd in opponents {
        world.driveOpponent(cmd.id,from:cmd.spawn,heading:cmd.heading,profile:cmd.profile,throttle:cmd.throttle,steering:cmd.steer,brake:cmd.brake)
      }
      let state = RallyPerformance.measure("Jolt step and encode") { world.step(elapsed) }
      let result = Self.decode(state)
      DispatchQueue.main.async { completion(result) }
    }
  }
  static func decode(_ state: DBJoltVehicleState) -> Result<DBJoltVehicleState, Error> {
    if state.success {
      guard state.chassis?.matrix != nil, state.speedMetersPerSecond.isFinite,
            state.wheels.count == 4, state.wheels.enumerated().allSatisfy({ $0.offset == $0.element.wheelIndex && $0.element.matrix != nil }),
            state.opponents.values.allSatisfy({ $0.matrix != nil && $0.speed.isFinite }) else {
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
    guard values.allSatisfy(\.isFinite) else { return nil }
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

  static func invalidDecodedState(_ state: DBJoltVehicleState) -> PhysicsFailure {
    PhysicsFailure(code: 15, description: "Swift-Dekodierung ergab keinen vollständigen, eindeutig zugeordneten Fahrzeugzustand.",
      operation: "step.decode-state", simulationStep: state.simulationStep, timeStep: state.timeStep,
      expectedWheels: 4, outputWheels: state.wheels.count, transformsFinite: false)
  }
}
