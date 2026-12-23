import Flutter
import UIKit
import RealityKit
import Combine

final class ArRacingViewFactory: NSObject, FlutterPlatformViewFactory {
  let messenger: FlutterBinaryMessenger
  init(messenger: FlutterBinaryMessenger) { self.messenger = messenger }

  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    FlutterStandardMessageCodec.sharedInstance()
  }

  func create(
    withFrame frame: CGRect,
    viewIdentifier viewId: Int64,
    arguments args: Any?
  ) -> FlutterPlatformView {
    let parameters = args as? [String: Any]
    let session = UUID()
    let vehicle = parameters?["vehicleID"] as? String ?? "compact"
    RallyDiagnostics.shared.begin(session,vehicle:vehicle)
    return MainActor.assumeIsolated { ArRacingView(
      frame: frame,
      viewIdentifier: viewId, messenger: messenger,
      vehicleID:vehicle, diagnosticSession:session) }
  }
}

/// The garage uses the race model and its wheel rig without starting an AR session.
final class RallyShowroomFactory: NSObject, FlutterPlatformViewFactory {
  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    FlutterStandardMessageCodec.sharedInstance()
  }

  func create(withFrame frame: CGRect, viewIdentifier: Int64, arguments args: Any?) -> FlutterPlatformView {
    let profile = (args as? [String: Any])?["vehicleID"] as? String ?? "compact"
    return MainActor.assumeIsolated { RallyShowroom(frame: frame, profile: profile) }
  }
}

private final class RallyShowroom: NSObject, FlutterPlatformView {
  private let stage: ARView
  private var rotation: Cancellable?

  @MainActor init(frame: CGRect, profile: String) {
    stage = ARView(frame: frame, cameraMode: .nonAR, automaticallyConfigureSession: false)
    super.init()
    stage.environment.background = .color(UIColor(red: 0.09, green: 0.13, blue: 0.16, alpha: 1))
    let anchor = AnchorEntity(world: SIMD3<Float>.zero)
    let model = RallyVehicleVisual.build(profile: profile).root
    model.orientation = simd_quatf(angle: 0.35, axis: [0, 1, 0])
    anchor.addChild(model)
    let camera = PerspectiveCamera()
    camera.camera.fieldOfViewInDegrees = 35
    camera.look(at: [0, 0.08, 0], from: [1.18, 0.56, 0.92], relativeTo: nil)
    anchor.addChild(camera)
    let key = DirectionalLight()
    key.light.color = UIColor(red: 1, green: 0.85, blue: 0.70, alpha: 1)
    key.light.intensity = 4200
    key.look(at: .zero, from: [2, 3, 2], relativeTo: nil)
    anchor.addChild(key)
    let fill = DirectionalLight()
    fill.light.color = UIColor(red: 0.72, green: 0.88, blue: 1.0, alpha: 1)
    fill.light.intensity = 1400
    fill.look(at: .zero, from: [-2, 1.5, -2], relativeTo: nil)
    anchor.addChild(fill)
    stage.scene.addAnchor(anchor)
    rotation = stage.scene.subscribe(to: SceneEvents.Update.self) { [weak model, weak anchor] tick in
      guard Thread.isMainThread, tick.deltaTime.isFinite, tick.deltaTime > 0 else { return }
      MainActor.assumeIsolated {
        guard !UIAccessibility.isReduceMotionEnabled,
              let model, model.parent === anchor, model.scene != nil else { return }
        model.orientation = (model.orientation * simd_quatf(
          angle: Float(min(tick.deltaTime, 0.1)) * 0.38, axis: [0, 1, 0])).normalized
      }
    }
  }

  deinit { rotation?.cancel() }
  func view() -> UIView { stage }
}
