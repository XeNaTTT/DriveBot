import Flutter
import UIKit
import RealityKit
import Combine
import Metal

/// Flutter may create a platform view with CGRect.zero and discard it before
/// the first layout. Never allocate a RealityKit renderer in that callback.
@preconcurrency @MainActor
final class RallySurfaceHost: UIView, FlutterPlatformView {
  typealias Builder = @MainActor (CGRect) -> FlutterPlatformView
  private var builder: Builder?
  private var content: FlutterPlatformView?
  private var scheduled = false

  static func usable(_ size: CGSize) -> Bool {
    size.width.isFinite && size.height.isFinite && size.width >= 1 && size.height >= 1
  }

  init(frame: CGRect, build: @escaping Builder) {
    builder = build
    super.init(frame: Self.usable(frame.size) ? frame : .zero)
    backgroundColor = .black
    NotificationCenter.default.addObserver(self, selector: #selector(scheduleMount),
      name: UIApplication.didBecomeActiveNotification, object: nil)
    NotificationCenter.default.addObserver(self, selector: #selector(scheduleMount),
      name: UIScene.didActivateNotification, object: nil)
  }

  required init?(coder: NSCoder) { nil }
  func view() -> UIView { self }

  override func didMoveToWindow() {
    super.didMoveToWindow()
    scheduleMount()
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    guard Self.usable(bounds.size) else { return }
    if let content { content.view().frame = bounds }
    else { scheduleMount() }
  }

  private var ready: Bool {
    guard let window, Self.usable(bounds.size), UIApplication.shared.applicationState == .active else { return false }
    return window.windowScene?.activationState == .foregroundActive
  }

  @objc private func scheduleMount() {
    guard builder != nil, !scheduled, ready else { return }
    scheduled = true
    DispatchQueue.main.async { [weak self] in
      guard let self else { return }
      self.scheduled = false
      guard self.ready, let build = self.builder else { return }
      self.builder = nil
      let child = build(self.bounds)
      self.content = child
      let surface = child.view()
      surface.frame = self.bounds
      self.addSubview(surface)
      if let race = child as? ArRacingView { race.startMountedSession() }
      if let showroom = child as? RallyShowroom { showroom.populate() }
    }
  }
}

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
    let messenger = self.messenger
    return MainActor.assumeIsolated {
      RallySurfaceHost(frame: frame) { bounds in
        RallyDiagnostics.shared.begin(session,vehicle:vehicle)
        RallyDiagnostics.shared.event("RealityKit AR init " + NSStringFromCGRect(bounds),critical:true)
        return ArRacingView(frame: bounds, viewIdentifier: viewId, messenger: messenger,
                            vehicleID:vehicle, diagnosticSession:session)
      }
    }
  }
}

/// The garage uses the race model and its wheel rig without starting an AR session.
final class RallyShowroomFactory: NSObject, FlutterPlatformViewFactory {
  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    FlutterStandardMessageCodec.sharedInstance()
  }

  func create(withFrame frame: CGRect, viewIdentifier: Int64, arguments args: Any?) -> FlutterPlatformView {
    let profile = (args as? [String: Any])?["vehicleID"] as? String ?? "compact"
    return MainActor.assumeIsolated {
      RallySurfaceHost(frame: frame) { RallyShowroom(frame: $0, profile: profile) }
    }
  }
}

private final class RallyShowroom: NSObject, FlutterPlatformView {
  private let profile: String
  private let stage: ARView
  private var rotation: Cancellable?

  @MainActor init(frame: CGRect, profile: String) {
    self.profile = profile
    stage = ARView(frame: frame, cameraMode: .nonAR, automaticallyConfigureSession: false)
    super.init()
  }

  @MainActor func populate() {
    stage.environment.background = .color(UIColor(red: 0.04, green: 0.08, blue: 0.14, alpha: 1))
    let anchor = AnchorEntity(world: SIMD3<Float>.zero)
    let model = RallyVehicleVisual.build(profile: profile).root
    model.orientation = simd_quatf(angle: 0.35, axis: [0, 1, 0])
    anchor.addChild(model)
    if let url = Bundle.main.url(forResource:"CoastalBay", withExtension:"usdz", subdirectory:"RallyAssets"),
       let bay = try? Entity.load(contentsOf:url) {
      let floor = model.visualBounds(relativeTo:model).min.y
      bay.position.y = floor.isFinite ? floor - 0.002 : -0.24
      bay.orientation = simd_quatf(angle:atan2(Float(1.18),Float(0.92)),axis:[0,1,0])
      anchor.addChild(bay)
    }
    let camera = PerspectiveCamera()
    camera.camera.fieldOfViewInDegrees = 35
    camera.look(at: [0, 0.08, 0], from: [1.18, 0.56, 0.92], relativeTo: nil)
    anchor.addChild(camera)
    let key = DirectionalLight()
    key.light.color = UIColor(red: 1, green: 0.69, blue: 0.4, alpha: 1)
    key.light.intensity = 4200
    key.look(at: .zero, from: [-2.4, 1.4, 0.75], relativeTo: nil)
    key.shadow = DirectionalLightComponent.Shadow(maximumDistance: 4, depthBias: 0.8)
    anchor.addChild(key)
    let fill = DirectionalLight()
    fill.light.color = UIColor(red: 0.40, green: 0.85, blue: 1.0, alpha: 1)
    fill.light.intensity = 1900
    fill.look(at: .zero, from: [2, 1.5, 1], relativeTo: nil)
    anchor.addChild(fill)
    stage.scene.addAnchor(anchor)
    if !ProcessInfo.processInfo.isLowPowerModeEnabled {
      Self.installFinish(on: stage)
    }
    rotation = stage.scene.subscribe(to: SceneEvents.Update.self) { [weak model, weak anchor] tick in
      guard Thread.isMainThread, tick.deltaTime.isFinite, tick.deltaTime > 0 else { return }
      MainActor.assumeIsolated {
        guard !UIAccessibility.isReduceMotionEnabled, tick.deltaTime < 1,
              let model, model.parent === anchor, model.scene != nil else { return }
        model.orientation = (model.orientation * simd_quatf(
          angle: Float(min(tick.deltaTime, 0.1)) * 0.38, axis: [0, 1, 0])).normalized
      }
    }
  }

  @MainActor private static func installFinish(on view: ARView) {
    guard let device = MTLCreateSystemDefaultDevice(),
          let function = device.makeDefaultLibrary()?.makeFunction(name:"rallyShowroomFinish"),
          let pipeline = try? device.makeComputePipelineState(function:function) else { return }
    let motion = !UIAccessibility.isReduceMotionEnabled
    view.renderCallbacks.postProcess = { context in
      let source = context.sourceColorTexture
      let target = context.targetColorTexture
      let thermal = ProcessInfo.processInfo.thermalState
      let bypass = thermal == .serious || thermal == .critical || ProcessInfo.processInfo.isLowPowerModeEnabled
      guard let encoder = context.commandBuffer.makeComputeCommandEncoder() else { return }
      var time = motion ? Float(CACurrentMediaTime().truncatingRemainder(dividingBy:120)) : 0
      if bypass { time = -1 }
      encoder.setComputePipelineState(pipeline)
      encoder.setTexture(source,index:0)
      encoder.setTexture(target,index:1)
      encoder.setBytes(&time,length:MemoryLayout<Float>.size,index:0)
      let groups = MTLSize(width:(target.width+7)/8,height:(target.height+7)/8,depth:1)
      encoder.dispatchThreadgroups(groups,threadsPerThreadgroup:MTLSize(width:8,height:8,depth:1))
      encoder.endEncoding()
    }
  }

  deinit { rotation?.cancel() }
  func view() -> UIView { stage }
}
