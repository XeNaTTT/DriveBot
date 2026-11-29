import ARKit
import AVFoundation
import CoreMotion
import DriveBotJolt
import Flutter
import GameController
import RealityKit
import UIKit
import os

/// Entire simulation stays native: Flutter only creates/disposes this view.
/// ARKit/RealityKit use metres and Jolt receives the same world coordinates.
final class ArRacingView: NSObject, FlutterPlatformView, ARSessionDelegate {
  private final class DisplayLinkTarget: NSObject {
    weak var view: ArRacingView?

    @MainActor @objc func tick(_ link: CADisplayLink) {
      guard let view else {
        link.invalidate()
        return
      }
      view.frame(link)
    }
  }

  private enum Phase { case scanning, aiming, placing, building, ready, interrupted }
  private enum PlacementPhysicsMode { case fullJolt, visualOnly }
  fileprivate static let logger = Logger(subsystem: "de.drivebot", category: "ARPlacement")
  private let root = UIView()
  private let arView: ARView
  private let physics = SerializedJoltWorld()
  #if DEBUG
    /// Set `DRIVEBOT_VISUAL_ONLY_PLACEMENT=1` in the scheme to isolate RealityKit placement.
    private let placementPhysicsMode: PlacementPhysicsMode =
      ProcessInfo.processInfo.environment["DRIVEBOT_VISUAL_ONLY_PLACEMENT"] == "1"
      ? .visualOnly : .fullJolt
  #else
    private let placementPhysicsMode: PlacementPhysicsMode = .fullJolt
  #endif
  private let message = UILabel()
  private let speed = UILabel()
  private let raceEvents: FlutterMethodChannel
  private var damage = RallyCarDamage()
  private var smokeTime: TimeInterval = 0
  private var smoke: [(entity: ModelEntity, born: TimeInterval)] = []
  private var damageText: String { "Schaden " + String(damage.percent) + " %" }
  private let inputDiagnostics = UILabel()
  private let resetButton = UIButton(type: .system)
  private let diagnosisButton = UIButton(type: .system)
  private let debugButton = UIButton(type: .system)
  private let scanButton = UIButton(type: .system)
  private let steeringPad = UIView()
  private var walkingArrows: [UIImageView] = []
  private let steeringKnob = UIView()
  private let throttleButton = UIButton(type: .system)
  private let brakeButton = UIButton(type: .system)
  private lazy var checkpointRace = RallyRace(root: root, telemetry: speed)
  private var trackingGrace: DispatchWorkItem?
  private let diagnosticSession: UUID
  private var diagnosticFrameStart = 0.0
  private var diagnosticFrames = 0
  private var previousFrameStamp = 0.0
  private var longestFrame = 0.0
  private var previousCPU = clock()
  private static let frameLog = OSLog(subsystem:"de.drivebot",category:.pointsOfInterest)
  private var physicsRequest = 0
  private var nextMetrics = 0.0
  private var nextScanReport = 0.0
  @MainActor private lazy var directionHUD = RallyDirectionHUD(root: root)
  private var carModelCenter = SIMD3<Float>.zero
  private var carRadius: Float = 0
  private var carAnchor: AnchorEntity?
  private var vehiclePose: Entity?
  private var vehicleVisualRoot: Entity?
  private var wheels: [Entity] = []
  private var vehicleTrim: [Entity] = []
  private var trimVisible = true
  private var phase: Phase = .scanning { didSet { updateMessage() } }
  private var displayLink: CADisplayLink?
  private var previousTime: CFTimeInterval = 0
  private var physicsStepPending = false
  private var physicsFailed = false
  private var trackingInterrupted = false
  private var pedals = RacingPedals()
  private var steering: Float = 0
  private enum PlayMode { case driving, exiting, onFoot, entering, visiting, takingOver }
  private var mode: PlayMode = .driving { didSet { if oldValue != mode { RallyLog.record("Spieler " + String(describing:mode)) } } }
  private let interaction = UIButton(type: .system)
  private var avatar: RallyWalker?
  private var inventory = RallyInventory()
  private let equipmentButton = UIButton(type: .system)
  private let cycleButton = UIButton(type: .system)
  private lazy var pulseEffects = MainActor.assumeIsolated { RallyPulseEffects() }
  private var walkingRight = SIMD3<Float>(1,0,0)
  private var wingModel: Entity?
  private var deployed = false
  private var sounds: [String: AVAudioPlayer] = [:]
  private var stripes: Entity?
  private var plume: Entity?
  private let boostButton = UIButton(type: .system)
  private lazy var district = MainActor.assumeIsolated { RallyDistrict() }
  @MainActor private lazy var walkingSurface = RallyWalkingSurface(view: arView)
  private var currentCar: StreetCar?
  private var targetCar: StreetCar?
  private var nearbyCar: StreetCar?
  private var displacedDriver: RallyWalker?
  private var preparingSwitch = false
  private var displayedEntry: Int?
  private var visit: RallyVisit?
  private var walkInput = SIMD2<Float>.zero
  private var outsideDoor = SIMD3<Float>.zero
  private var transitionTime: Float = 0
  private var lastSpeed = Float.infinity
  private let controls = RallySteeringPreferences()
  private lazy var settingsPanel = MainActor.assumeIsolated {
    RallySteeringPanel(controls: controls, export: { _ in RallyDiagnosticUI.settings() }) { [weak self] in self?.toggleDebug() }
  }
  private var actorBatchPending = false
  private var lastActorBatch: TimeInterval = 0
  private var localMeshes: Set<UUID> = []
  private var meshSignatures: [UUID:Int] = [:]
  private var meshLastAttempt: [UUID:TimeInterval] = [:]
  private var meshUpdates = 0
  private var dirtyMeshes: Set<UUID> = []
  private var nextMeshSelection: TimeInterval = 0
  private var meshRevisions: [UUID: UUID] = [:]
  private var meshWork: [UUID: DispatchWorkItem] = [:]
  private let meshQueue = DispatchQueue(label: "de.drivebot.mesh", qos: .utility)
  private var debugVisible = false
  private var debugEntities: [UUID: Entity] = [:]
  private var hasFloor = false
  private var hasSceneReconstruction = false
  private var placementCandidate: SIMD3<Float>?
  private var placementPlane: ARPlaneAnchor?
  private var placementFloorY: Float?
  private var placementMarker: ModelEntity?
  private var floorEntities: [UUID: ModelEntity] = [:]
  private var installedPlanes: [UUID:(SIMD3<Float>,SIMD2<Float>,Float)] = [:]
  private var floorAnchors: [UUID: AnchorEntity] = [:]
  private let motion = CMMotionManager()
  private var neutralTilt: Double?
  private let vehicleID: String
  private var placementGeneration = 0
  private let previousPlacement = UserDefaults.standard.string(forKey: "DriveBot.placementStage")
  private var awaitingFirstStep = false
  private func placementStage(_ stage: String) {
    let build = Bundle.main.object(forInfoDictionaryKey:"CFBundleVersion") as? String ?? "?"
    RallyDiagnostics.shared.event("Platzierung "+stage,critical:true)
    UserDefaults.standard.set("Build " + build + " · " + vehicleID + " · " + stage, forKey:"DriveBot.placementStage")
  }
  private var lastSuccessfulOperation = "initialization"

  init(frame: CGRect, viewIdentifier: Int64, messenger: FlutterBinaryMessenger, vehicleID: String, diagnosticSession: UUID) {
    self.diagnosticSession = diagnosticSession
    raceEvents = FlutterMethodChannel(name: "drivebot/race/\(viewIdentifier)", binaryMessenger: messenger)
    self.vehicleID = vehicleID
    arView = ARView(frame: frame, cameraMode: .ar, automaticallyConfigureSession: false)
    super.init()
    root.backgroundColor = .black
    root.addSubview(arView)
    arView.translatesAutoresizingMaskIntoConstraints = false
    NSLayoutConstraint.activate([
      arView.leadingAnchor.constraint(equalTo: root.leadingAnchor),
      arView.trailingAnchor.constraint(equalTo: root.trailingAnchor),
      arView.topAnchor.constraint(equalTo: root.topAnchor),
      arView.bottomAnchor.constraint(equalTo: root.bottomAnchor),
    ])
    RallyLog.record("Room Rallye gestartet")
    if let previousPlacement { RallyLog.record("Vorherige Platzierung: "+previousPlacement) }
    RallyPressureMonitor.shared.register(self)
    configureHUD()
    arView.session.delegateQueue = .main
    arView.session.delegate = self
    NotificationCenter.default.addObserver(
      self, selector: #selector(interrupted), name: UIApplication.willResignActiveNotification,
      object: nil)
    NotificationCenter.default.addObserver(
      self, selector: #selector(resumeIfTracked), name: UIApplication.didBecomeActiveNotification,
      object: nil)
    requestCameraAndStart()
    startMotionSteering()
  }

  deinit {
    RallyDiagnostics.shared.end(diagnosticSession)
    displayLink?.invalidate()
    NotificationCenter.default.removeObserver(self)
    arView.session.pause()
    motion.stopDeviceMotionUpdates()
    physics.removeVehicle()
  }
  func view() -> UIView { root }

  private func requestCameraAndStart() {
    switch AVCaptureDevice.authorizationStatus(for: .video) {
    case .authorized: startSession()
    case .notDetermined:
      AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
        DispatchQueue.main.async { granted ? self?.startSession() : self?.showCameraDenied() }
      }
    default: showCameraDenied()
    }
  }

  private func showCameraDenied() {
    phase = .interrupted
    message.text = "Kamerazugriff in Einstellungen erlauben"
  }

  private func startSession() {
    guard ARWorldTrackingConfiguration.isSupported else {
      message.text = "AR World Tracking nicht unterstützt"
      return
    }
    let config = ARWorldTrackingConfiguration()
    config.worldAlignment = .gravity
    config.planeDetection = [.horizontal, .vertical]
    config.environmentTexturing = .automatic
    if #available(iOS 13.4, *),
      ARWorldTrackingConfiguration.supportsSceneReconstruction(.meshWithClassification)
    {
      config.sceneReconstruction = .meshWithClassification
      hasSceneReconstruction = true
      arView.environment.sceneUnderstanding.options = [.occlusion, .receivesLighting, .collision]
    }
    arView.session.run(config, options: [.resetTracking, .removeExistingAnchors])
    setScanVisible(true)
    phase = .scanning
    startDisplayLink()
  }

  private func configureHUD() {
    func style(_ button: UIButton, title: String) {
      button.setTitle(title, for: .normal)
      button.titleLabel?.font = .systemFont(ofSize: 16, weight: .bold)
      button.tintColor = .white
      button.setTitleColor(.white, for: .normal)
      button.backgroundColor = UIColor.black.withAlphaComponent(0.55)
      button.layer.cornerRadius = 14
      button.layer.borderWidth = 1
      button.layer.borderColor = UIColor.white.withAlphaComponent(0.3).cgColor
      button.translatesAutoresizingMaskIntoConstraints = false
      root.addSubview(button)
    }
    message.font = .systemFont(ofSize: 14, weight: .semibold)
    message.textColor = .white
    message.textAlignment = .center
    message.backgroundColor = UIColor.black.withAlphaComponent(0.5)
    message.layer.cornerRadius = 12
    message.clipsToBounds = true
    message.translatesAutoresizingMaskIntoConstraints = false
    root.addSubview(message)
    speed.font = .monospacedDigitSystemFont(ofSize: 18, weight: .bold)
    speed.textColor = .white
    speed.text = "0.0 m/s"
    speed.backgroundColor = UIColor.black.withAlphaComponent(0.55)
    speed.numberOfLines = 2
    speed.adjustsFontSizeToFitWidth = true
    speed.textAlignment = .center
    speed.layer.cornerRadius = 14
    speed.clipsToBounds = true
    speed.translatesAutoresizingMaskIntoConstraints = false
    root.addSubview(speed)
    inputDiagnostics.numberOfLines = 0
    inputDiagnostics.font = .monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
    inputDiagnostics.textColor = .white
    inputDiagnostics.backgroundColor = UIColor.black.withAlphaComponent(0.55)
    inputDiagnostics.textAlignment = .center
    inputDiagnostics.layer.cornerRadius = 8
    inputDiagnostics.clipsToBounds = true
    inputDiagnostics.translatesAutoresizingMaskIntoConstraints = false
    root.addSubview(inputDiagnostics)
    style(resetButton, title: "")
    resetButton.setImage(UIImage(systemName: "arrow.counterclockwise"), for: .normal)
    resetButton.accessibilityLabel = "Fahrzeug zurücksetzen"
    style(diagnosisButton, title: "Diagnosebericht exportieren")
    style(debugButton, title: "")
    debugButton.setImage(UIImage(systemName: "gearshape.fill"), for: .normal)
    debugButton.accessibilityLabel = "Steuerung einstellen"
    style(scanButton, title: "")
    scanButton.setImage(UIImage(systemName: "viewfinder"), for: .normal)
    root.isMultipleTouchEnabled = true
    steeringPad.isExclusiveTouch = false
    equipmentButton.isExclusiveTouch = false
    style(equipmentButton, title: "")
    equipmentButton.setImage(UIImage(systemName: "scope"), for: .normal)
    equipmentButton.accessibilityLabel = "Energieimpuls"
    equipmentButton.addTarget(self, action: #selector(firePulse), for: .touchUpInside)
    style(cycleButton, title: "")
    cycleButton.setImage(UIImage(systemName: "arrow.triangle.2.circlepath"), for: .normal)
    cycleButton.accessibilityLabel = "Ausrüstung wechseln"
    cycleButton.addTarget(self, action: #selector(cycleEquipment), for: .touchUpInside)
    style(boostButton, title: "NOS")
    boostButton.backgroundColor = UIColor.systemPurple.withAlphaComponent(0.82)
    boostButton.addTarget(self, action: #selector(toggleBoost), for: .touchUpInside)
    style(interaction, title: "Aussteigen")
    interaction.addTarget(self, action: #selector(interact), for: .touchUpInside)
    style(throttleButton, title: "GAS")
    throttleButton.backgroundColor = UIColor(red: 0.13, green: 0.80, blue: 0.70, alpha: 0.96)
    throttleButton.setTitleColor(.black, for: .normal)
    style(brakeButton, title: "BREMSE")
    NSLayoutConstraint.activate([
      equipmentButton.trailingAnchor.constraint(equalTo: throttleButton.trailingAnchor),
      equipmentButton.bottomAnchor.constraint(equalTo: throttleButton.bottomAnchor),
      equipmentButton.widthAnchor.constraint(equalToConstant: 54), equipmentButton.heightAnchor.constraint(equalToConstant: 48),
      cycleButton.trailingAnchor.constraint(equalTo: equipmentButton.leadingAnchor, constant: -8),
      cycleButton.bottomAnchor.constraint(equalTo: equipmentButton.bottomAnchor),
      cycleButton.widthAnchor.constraint(equalToConstant: 48), cycleButton.heightAnchor.constraint(equalToConstant: 48),
      boostButton.trailingAnchor.constraint(equalTo: interaction.leadingAnchor, constant: -8),
      boostButton.bottomAnchor.constraint(equalTo: throttleButton.topAnchor, constant: -8),
      boostButton.widthAnchor.constraint(equalToConstant: 105), boostButton.heightAnchor.constraint(equalToConstant: 44)
    ])
    resetButton.addTarget(self, action: #selector(resetCar), for: .touchUpInside)
    diagnosisButton.addTarget(self, action: #selector(shareDiagnosis(_:)), for: .touchUpInside)
    debugButton.addTarget(self, action: #selector(toggleDebug), for: .touchUpInside)
    scanButton.addTarget(self, action: #selector(toggleScan), for: .touchUpInside)
    throttleButton.addTarget(
      self, action: #selector(throttleDown), for: [.touchDown, .touchDragEnter])
    throttleButton.addTarget(
      self, action: #selector(throttleUp),
      for: [.touchUpInside, .touchUpOutside, .touchCancel, .touchDragExit])
    brakeButton.addTarget(self, action: #selector(brakeDown), for: .touchDown)
    brakeButton.addTarget(self, action: #selector(brakeUp), for: .touchUpInside)
    brakeButton.addTarget(
      self, action: #selector(brakeCancelled),
      for: [.touchUpOutside, .touchCancel, .touchDragExit])
    steeringPad.backgroundColor = UIColor.black.withAlphaComponent(0.45)
    steeringPad.layer.cornerRadius = 44
    steeringPad.layer.borderWidth = 1.5
    steeringPad.layer.borderColor = UIColor.systemTeal.withAlphaComponent(0.65).cgColor
    steeringPad.isAccessibilityElement = true
    steeringPad.accessibilityTraits = [.allowsDirectInteraction]
    steeringPad.translatesAutoresizingMaskIntoConstraints = false
    root.addSubview(steeringPad)
    for (symbol, dx, dy) in [("chevron.left", -46, 0), ("chevron.right", 46, 0),
                             ("chevron.up", 0, -32), ("chevron.down", 0, 32)] {
      let arrow = UIImageView(image: UIImage(systemName: symbol))
      arrow.tintColor = .white
      arrow.contentMode = .scaleAspectFit
      arrow.translatesAutoresizingMaskIntoConstraints = false
      steeringPad.addSubview(arrow)
      NSLayoutConstraint.activate([
        arrow.widthAnchor.constraint(equalToConstant: 12),
        arrow.heightAnchor.constraint(equalToConstant: 12),
        arrow.centerXAnchor.constraint(equalTo: steeringPad.centerXAnchor, constant: CGFloat(dx)),
        arrow.centerYAnchor.constraint(equalTo: steeringPad.centerYAnchor, constant: CGFloat(dy))
      ])
      if dy != 0 { walkingArrows.append(arrow) }
    }
    steeringKnob.backgroundColor = UIColor.white.withAlphaComponent(0.8)
    steeringKnob.layer.cornerRadius = 21
    steeringKnob.isUserInteractionEnabled = false
    steeringKnob.translatesAutoresizingMaskIntoConstraints = false
    steeringPad.addSubview(steeringKnob)
    let stickTouch = UILongPressGestureRecognizer(target: self, action: #selector(steer(_:)))
    stickTouch.minimumPressDuration = 0
    stickTouch.allowableMovement = .greatestFiniteMagnitude
    steeringPad.addGestureRecognizer(stickTouch)
    arView.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(place(_:))))
    let guide = root.safeAreaLayoutGuide
    NSLayoutConstraint.activate([
      message.topAnchor.constraint(equalTo: guide.topAnchor, constant: 8),
      message.leadingAnchor.constraint(greaterThanOrEqualTo: guide.leadingAnchor, constant: 64),
      message.trailingAnchor.constraint(lessThanOrEqualTo: speed.leadingAnchor, constant: -12),
      message.centerXAnchor.constraint(equalTo: guide.centerXAnchor),
      message.heightAnchor.constraint(equalToConstant: 34),
      message.widthAnchor.constraint(lessThanOrEqualToConstant: 330),
      debugButton.topAnchor.constraint(equalTo: guide.topAnchor, constant: 8),
      debugButton.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -8),
      debugButton.widthAnchor.constraint(equalToConstant: 44),
      debugButton.heightAnchor.constraint(equalToConstant: 44),
      scanButton.topAnchor.constraint(equalTo: debugButton.bottomAnchor, constant: 8),
      scanButton.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -8),
      scanButton.widthAnchor.constraint(equalToConstant: 44),
      scanButton.heightAnchor.constraint(equalToConstant: 44),
      resetButton.centerYAnchor.constraint(equalTo: scanButton.centerYAnchor),
      resetButton.trailingAnchor.constraint(equalTo: scanButton.leadingAnchor, constant: -8),
      resetButton.widthAnchor.constraint(equalToConstant: 44),
      resetButton.heightAnchor.constraint(equalToConstant: 44),
      diagnosisButton.topAnchor.constraint(equalTo: resetButton.bottomAnchor, constant: 8),
      diagnosisButton.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -8),
      diagnosisButton.widthAnchor.constraint(equalToConstant: 190),
      diagnosisButton.heightAnchor.constraint(equalToConstant: 44),
      speed.centerYAnchor.constraint(equalTo: debugButton.centerYAnchor),
      speed.trailingAnchor.constraint(equalTo: debugButton.leadingAnchor, constant: -8),
      speed.widthAnchor.constraint(equalToConstant: 112),
      speed.heightAnchor.constraint(equalToConstant: 46),
      inputDiagnostics.topAnchor.constraint(equalTo: guide.topAnchor, constant: 60),
      inputDiagnostics.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: 8),
      inputDiagnostics.widthAnchor.constraint(equalTo: guide.widthAnchor, multiplier: 0.28),
      inputDiagnostics.heightAnchor.constraint(greaterThanOrEqualToConstant: 88),
      steeringPad.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: 20),
      steeringPad.bottomAnchor.constraint(equalTo: guide.bottomAnchor, constant: -16),
      steeringPad.widthAnchor.constraint(equalToConstant: 120),
      steeringPad.heightAnchor.constraint(equalToConstant: 88),
      steeringKnob.centerXAnchor.constraint(equalTo: steeringPad.centerXAnchor),
      steeringKnob.centerYAnchor.constraint(equalTo: steeringPad.centerYAnchor),
      steeringKnob.widthAnchor.constraint(equalToConstant: 42),
      steeringKnob.heightAnchor.constraint(equalToConstant: 42),
      interaction.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -20),
      interaction.bottomAnchor.constraint(equalTo: throttleButton.topAnchor, constant: -8),
      interaction.widthAnchor.constraint(equalToConstant: 128),
      interaction.heightAnchor.constraint(equalToConstant: 44),
      throttleButton.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -20),
      throttleButton.bottomAnchor.constraint(equalTo: guide.bottomAnchor, constant: -16),
      throttleButton.widthAnchor.constraint(equalToConstant: 92),
      throttleButton.heightAnchor.constraint(equalToConstant: 58),
      brakeButton.trailingAnchor.constraint(equalTo: throttleButton.leadingAnchor, constant: -12),
      brakeButton.centerYAnchor.constraint(equalTo: throttleButton.centerYAnchor),
      brakeButton.widthAnchor.constraint(equalToConstant: 92),
      brakeButton.heightAnchor.constraint(equalToConstant: 58),
    ])
    root.addSubview(settingsPanel)
    NSLayoutConstraint.activate([
      settingsPanel.centerXAnchor.constraint(equalTo: guide.centerXAnchor),
      settingsPanel.centerYAnchor.constraint(equalTo: guide.centerYAnchor),
      settingsPanel.widthAnchor.constraint(equalToConstant: 280)
    ])
    updateMessage()
  }

  private func updateMessage() {
    switch phase {
    case .scanning:
      message.text =
        hasSceneReconstruction
        ? "iPhone langsam über Boden und Umgebung bewegen"
        : "Eingeschränkter Modus: nur Flächenerkennung"
    case .aiming:
      message.text = placementCandidate == nil
        ? "Gültigen Boden anvisieren" : "Zum Platzieren auf die Markierung tippen"
    case .placing: message.text = "Auto wird platziert …"
    case .building: message.text = "Fahrzeug wird erstellt …"
    case .ready: message.text = ""
    case .interrupted: message.text = "Tracking eingeschränkt – Fahrt pausiert"
    }
    message.isHidden = phase == .ready
    speed.isHidden = phase != .ready
    let playing = phase == .ready && placementPhysicsMode == .fullJolt && settingsPanel.isHidden
    throttleButton.isHidden = !playing || mode != .driving
    brakeButton.isHidden = throttleButton.isHidden
    steeringPad.isHidden = !playing || mode != .onFoot
    equipmentButton.isHidden = !playing || mode != .onFoot || inventory.held != .blaster
    cycleButton.isHidden = !playing || mode != .onFoot || !inventory.collected.isSuperset(of: [.sword,.blaster])
    boostButton.isHidden = !playing || mode != .driving || inventory.remaining <= 0
    speed.accessibilityValue = inventory.wings ? "Glider Wings installiert" : nil
    if mode == .driving && inventory.wings {
      speed.layer.borderWidth = 1
      speed.layer.borderColor = UIColor.systemTeal.cgColor
    } else { speed.layer.borderWidth = 0 }

    let shop = avatar.flatMap { district.entry(at: $0.root.position(relativeTo: nil)) }
    let canReturnToCar = mode == .onFoot && nearDoor
    nearbyCar = mode == .onFoot ? avatar.flatMap { district.fleet.nearby($0.root.position(relativeTo: nil)) } : nil
    let canUseShop = mode == .onFoot && shop != nil
    displayedEntry = canUseShop ? shop : nil
    district.highlight(displayedEntry)
    interaction.isHidden = !playing || !(mode == .driving || canReturnToCar || canUseShop || nearbyCar != nil)
    interaction.isEnabled = mode == .onFoot || lastSpeed <= 0.01
    interaction.alpha = interaction.isEnabled ? 1 : 0.45
    for arrow in walkingArrows { arrow.isHidden = mode != .onFoot }
    steeringPad.accessibilityLabel = "Gehen"
    interaction.setTitle(mode == .onFoot ? (canUseShop ? "Betreten" : nearbyCar != nil ? "Fahrzeug übernehmen" : "Einsteigen") : "Aussteigen", for: .normal)

    if mode != .driving { speed.text = "ZU FUSS" }
    else if phase == .ready && lastSpeed.isFinite { speed.text = String(format: "%.2f m/s", lastSpeed) + "\n" + damageText }
    scanButton.isHidden = phase == .building || phase == .placing
    resetButton.isHidden = phase != .ready && !physicsFailed
    diagnosisButton.isHidden = !settingsPanel.isHidden || (!physicsFailed && previousPlacement == nil)
    inputDiagnostics.isHidden = !debugVisible
  }

  @MainActor @objc private func place(_ gesture: UITapGestureRecognizer) {
    Self.logger.notice("[Placement] 01 tap received")
    guard phase == .aiming, let candidate = placementCandidate,
      let plane = placementPlane else { return }
    guard district.permits(candidate) else { return }
    guard candidate.x.isFinite, candidate.y.isFinite, candidate.z.isFinite else {
      Self.logger.error("placement.reject invalid-transform")
      showPlacementFailure("Ungültiger Bodentreffer – bitte erneut anvisieren")
      return
    }
    Self.logger.notice("[Placement] 02 raycast valid")
    placementGeneration += 1
    phase = .placing
    placementCandidate = nil
    placementPlane = nil
    placementMarker?.isEnabled = false
    Self.logger.notice("[Placement] 03 placement locked")
    // Both operations are queued in order on the same Jolt world.
    installPlaneCollider(plane)
    installCar(at: candidate, generation: placementGeneration)
  }

  @MainActor private func installCar(at p: SIMD3<Float>, generation: Int) {
    guard carAnchor == nil, phase == .placing else { return }
    phase = .building
    let profile = ["sport", "offroad"].contains(vehicleID) ? vehicleID : "compact"
    placementFloorY = p.y
    Self.logger.notice("[Placement] 04 vehicle configuration found")

    placementStage("Fahrzeugmodell laden")
    let vehicle = RallyVehicleVisual.build(profile: profile)
    let visualRoot = vehicle.root
    let builtWheels = vehicle.wheels
    let bounds = visualRoot.visualBounds(relativeTo: visualRoot)
    let modelLength = bounds.extents.z
    guard modelLength.isFinite, modelLength > 0, builtWheels.count == 4 else {
      showPlacementFailure("Das Fahrzeugmodell enthält ungültige Geometrie.")
      return
    }
    let uniformScale = RallyScale.metres(6.5) / modelLength
    visualRoot.scale = SIMD3(repeating: uniformScale)
    carModelCenter = bounds.center
    carRadius = simd_length(bounds.extents) * uniformScale / 2
    Self.logger.notice("[Placement] 05 visual model loaded")

    let anchor = AnchorEntity(world: p)
    anchor.name = "diag.player"
    let pose = Entity()
    pose.position.y = 0.011
    pose.addChild(visualRoot)
    anchor.addChild(pose)
    arView.scene.addAnchor(anchor)
    carAnchor = anchor
    vehiclePose = pose
    vehicleVisualRoot = visualRoot
    let original = StreetCar(pose: pose, visual: vehicle, model: nil, profile: profile, floorY: p.y)
    original.goal = -1
    original.control = .player
    district.fleet.cars.append(original)
    currentCar = original
    wheels = builtWheels
    let trimNames: Set<String> = ["door handle","grille insert","roof rack crossbar","roof floodlight","rock slider"]
    vehicleTrim = visualRoot.children.filter { trimNames.contains($0.name) }
    trimVisible = true
    Self.logger.notice("[Placement] 06 model attached")

    if placementPhysicsMode == .visualOnly {
      setScanVisible(false)
      phase = .ready
      UserDefaults.standard.removeObject(forKey:"DriveBot.placementStage")
      Self.logger.notice("[Placement] visual-only ready (Jolt intentionally skipped)")
      return
    }
    placementStage("Jolt-Fahrzeug und erster Bodenkontakt")
    physics.prepareVehicle(at: p, heading: 0, profile: profile) {
      [weak self] result in
      guard let self else { return }
      guard generation == self.placementGeneration, self.phase == .building else {
        return
      }
      switch result {
      case .failure(let error):
        Self.logger.error("[Placement] failed: \(error.localizedDescription, privacy: .public)")
        if error is PlacementContactError {
          self.showPlacementFailure(error.localizedDescription)
        } else {
          self.stopAfterPhysicsFailure(error)
        }
      case .success(let state):
        Self.logger.notice("[Placement] 08 Jolt vehicle created")
        guard let transform = state.chassis?.matrix, isFiniteTransform(transform) else {
          self.showPlacementFailure("Jolt lieferte eine ungültige Fahrzeugtransformation.")
          return
        }
        self.placementStage("Erste Radtransformationen und Fahransicht")
        self.rememberSupport(state,transform:transform)
        self.awaitingFirstStep = true
        self.applyVehicleTransforms(state, chassisTransform: transform, pose: pose,
                                    visualRoot: visualRoot)
        self.lastSuccessfulOperation = state.operation
        Self.logger.notice("[Placement] 09 initial transform applied")
        self.physics.setPaused(self.trackingInterrupted)
        self.physicsFailed = false
        self.setScanVisible(false)
        self.phase = self.trackingInterrupted ? .interrupted : .ready
        Self.logger.notice("[Placement] 10 driving started")
      }
    }
  }

  private func showPlacementFailure(_ text: String) {
    if let currentCar { district.fleet.cars.removeAll { $0 === currentCar } }
    currentCar = nil
    safeSupport = nil; lastValidState = nil; recoveryBudget = RallyRecoveryBudget(); recovering = false
    awaitingFirstStep = false
    UserDefaults.standard.removeObject(forKey:"DriveBot.placementStage")
    Self.logger.error("Placement rejected: \(text, privacy: .public)")
    physics.removeVehicle()
    if let carAnchor { arView.scene.removeAnchor(carAnchor) }
    carAnchor = nil
    vehiclePose = nil
    vehicleVisualRoot = nil
    placementFloorY = nil
    wheels.removeAll()
    vehicleTrim.removeAll()
    setScanVisible(true)
    phase = hasFloor ? .aiming : .scanning
    message.text = text
    message.isHidden = false
  }

  @objc private func resetCar() {
    safeSupport = nil; lastValidState = nil; recoveryBudget = RallyRecoveryBudget(); recovering = false
    awaitingFirstStep = false
    UserDefaults.standard.removeObject(forKey:"DriveBot.placementStage")
    pulseEffects.reset()

    wingModel = nil
    stripes = nil
    plume = nil
    deployed = false
    visit = nil
    for id in district.actorIDs { physics.removeStaticMesh(id) }
    damage = RallyCarDamage()
    smoke.forEach { $0.entity.removeFromParent() }
    smoke.removeAll()
    for id in district.colliderIDs { physics.removeStaticMesh(id) }
    checkpointRace.reset()
    for id in checkpointRace.drainRemoved() { physics.removeStaticMesh(id) }
    district.reset()
    targetCar = nil
    currentCar = nil
    nearbyCar = nil
    displacedDriver?.root.removeFromParent()
    displacedDriver = nil
    preparingSwitch = false
    inventory = RallyInventory()
    placementGeneration += 1
    avatar?.root.removeFromParent()
    avatar = nil
    mode = .driving
    lastSpeed = .infinity
    releaseInputs()
    physics.setPaused(true)
    physics.removeVehicle()
    physicsFailed = false
    physicsStepPending = false
    previousTime = 0
    displayLink?.isPaused = false
    if let carAnchor { arView.scene.removeAnchor(carAnchor) }
    carAnchor = nil
    vehiclePose = nil
    vehicleVisualRoot = nil
    placementFloorY = nil
    wheels.removeAll()
    vehicleTrim.removeAll()
    setScanVisible(true)
    phase = hasFloor ? .aiming : .scanning
  }
  var hasActiveDisplayLink: Bool { displayLink?.isPaused == false }
  var hasMotionLoop: Bool { motion.isDeviceMotionActive }
  var hasTrackingTimer: Bool { trackingGrace != nil }
  private var pressureUntil: TimeInterval = 0

  @MainActor func memoryWarning() {
    let now = CACurrentMediaTime()
    let first = now >= pressureUntil
    pressureUntil = now + 30
    district.pressureUntil = pressureUntil
    checkpointRace.reduceResources(until:pressureUntil)
    guard first else { return }
    previousTime = 0
    setScanVisible(false)
    district.releaseUnusedResources()
    let protected = [currentCar,targetCar,nearbyCar].compactMap { $0 }
    for id in district.fleet.trimDistant(from:arView.cameraTransform.translation,keeping:protected) {
      physics.removeStaticMesh(id)
    }
    smoke.forEach { $0.entity.removeFromParent() }
    smoke.removeAll()
  }

  @objc private func shareDiagnosis(_ sender: UIButton) {
    RallyPressureMonitor.shared.flush()
    RallyDiagnosticUI.export(nil)
  }
  @objc private func toggleDebug() {
    releaseInputs()
    settingsPanel.isHidden.toggle()
    RallyLog.record(settingsPanel.isHidden ? "Spiel fortgesetzt" : "Pause Einstellungen")
    root.bringSubviewToFront(settingsPanel)
    updateMessage()
    calibrateSteering()
  }
  @objc private func toggleScan() { setScanVisible(!debugVisible) }
  private func setScanVisible(_ visible: Bool) {
    debugVisible = visible
    if !visible { district.hideSamples() }
    if hasSceneReconstruction {
      if visible { arView.debugOptions.insert(.showSceneUnderstanding) }
      else { arView.debugOptions.remove(.showSceneUnderstanding) }
    }
    if visible {
      for case let plane as ARPlaneAnchor in arView.session.currentFrame?.anchors ?? [] where plane.alignment == .horizontal { visualizeFloor(plane) }
    }
    for entity in debugEntities.values { entity.isEnabled = debugVisible }
    for entity in floorEntities.values { entity.isEnabled = debugVisible }
    inputDiagnostics.isHidden = !visible
    scanButton.accessibilityLabel = visible ? "Scan ausblenden" : "Scan anzeigen"
    scanButton.tintColor = visible ? .systemTeal : .white
  }

  private func startMotionSteering() {
    guard motion.isDeviceMotionAvailable else { return }
    motion.deviceMotionUpdateInterval = 1.0 / 60.0
    motion.startDeviceMotionUpdates(to: .main) { [weak self] sample, _ in
      guard let self, let sample, self.phase == .ready, self.settingsPanel.isHidden, self.mode == .driving else { return }
      let rawTilt = self.landscapeTilt(gravity: sample.gravity)
      if self.neutralTilt == nil { self.neutralTilt = rawTilt }
      let target = SteeringInput.normalizedTilt(rawTilt - (self.neutralTilt ?? rawTilt))
      self.steering += (target - self.steering) * 0.28
      self.sendInput()
    }
  }
  @objc private func throttleDown() {
    guard phase == .ready, mode == .driving, settingsPanel.isHidden else { return }
    pedals.setGas(pressed: true)
    sendInput()
  }

  @objc private func throttleUp() {
    pedals.setGas(pressed: false)
    sendInput()
  }

  @objc private func brakeDown() {
    guard phase == .ready, mode == .driving, settingsPanel.isHidden else { return }
    pedals.pressBrake()
    updateBrakeButton()
    sendInput()
  }

  @objc private func brakeUp() {
    pedals.releaseBrake()
    updateBrakeButton()
    sendInput()
  }

  @objc private func brakeCancelled() {
    pedals.releaseBrake(cancelled: true)
    updateBrakeButton()
    sendInput()
  }

  private func updateBrakeButton() {
    let reversing = pedals.isReversing
    brakeButton.setTitle(reversing ? "R" : "BREMSE", for: .normal)
    brakeButton.accessibilityLabel = reversing ? "Rückwärtsfahren" : "Bremse"
    brakeButton.backgroundColor = reversing
      ? UIColor(red: 0.76, green: 0.07, blue: 0.11, alpha: 1)
      : UIColor.black.withAlphaComponent(0.55)
  }
  @objc private func steer(_ pan: UILongPressGestureRecognizer) {
    let point = pan.location(in: steeringPad)
    let active = pan.state == .began || pan.state == .changed
    var input = SIMD2(Float(point.x / steeringPad.bounds.width * 2 - 1),
                      Float(point.y / steeringPad.bounds.height * 2 - 1))
    input /= max(1, simd_length(input))
    if !active { input = .zero }
    steeringKnob.transform = CGAffineTransform(translationX: CGFloat(input.x) * 32,
                                               y: CGFloat(input.y) * 24)
    if mode == .onFoot { walkInput = input }
  }
  private func sendInput() {
    let requestedAngle = SteeringInput.angle(steering, sensitivity: controls.sensitivity,
                                             inverted: controls.inverted)
    physics.setThrottle(pedals.throttle, brake: pedals.brake, steering: requestedAngle)

  }
  private func calibrateSteering() { neutralTilt = nil }
  private func landscapeTilt(gravity: CMAcceleration) -> Double {
    switch root.window?.windowScene?.interfaceOrientation {
    case .landscapeLeft: return -gravity.y
    case .landscapeRight: return gravity.y
    default: return gravity.x
    }
  }
  private func releaseInputs() {
    if inventory.boosting { inventory.stopBoost(); physics.boost(false); plume?.isEnabled = false }
    pedals = RacingPedals()
    updateBrakeButton()
    steering = 0
    walkInput = .zero
    steeringKnob.transform = .identity
    sendInput()
  }
  @objc private func interrupted() {
    trackingGrace?.cancel()
    trackingGrace = nil
    if let visit, let avatar {
      avatar.root.setPosition(visit.start, relativeTo: nil)
      avatar.root.isEnabled = true
      self.visit = nil
      mode = .onFoot
    }
    if mode == .takingOver && !preparingSwitch { cancelSwitch() }
    trackingInterrupted = true
    checkpointRace.pause()
    releaseInputs()
    physics.setPaused(true)
    previousTime = 0
    if phase != .building { phase = .interrupted }
  }

  private var door: SIMD3<Float>? {
    vehiclePose?.convert(position: currentCar?.door ?? [-0.017, 0, 0.008], to: nil)
  }
  private var nearDoor: Bool {
    guard let door, let avatar else { return false }
    let local = avatar.root.position(relativeTo: vehiclePose)
    if let car = currentCar, car.model != nil { return local.x < -car.half.x && simd_distance(door,avatar.root.position(relativeTo: nil)) < 0.025 }
    return RallyWalking.canEnter(distance: simd_distance(door, avatar.root.position(relativeTo: nil)),
                                 localX: local.x)
  }

  @MainActor @objc private func cycleEquipment() {
    guard let avatar, mode == .onFoot else { return }
    inventory.cycle()
    equip(avatar)
    updateMessage()
  }

  private func play(_ name: String) {
    if sounds[name] == nil, let url = Bundle.main.url(forResource: name, withExtension: "wav", subdirectory: "RallyAssets") {
      sounds[name] = try? AVAudioPlayer(contentsOf: url)
    }
    sounds[name]?.currentTime = 0
    sounds[name]?.play()
  }

  @MainActor private func refreshBoostVisuals() {
    guard let pose = vehiclePose else { return }
    if inventory.remaining <= 0 {
      stripes?.removeFromParent()
      stripes = nil
      plume?.removeFromParent()
      plume = nil
      return
    }
    if stripes == nil {
      let group = Entity()
      for sign: Float in [-1,1] {
        let strip = ModelEntity(mesh: .generateBox(size: [0.0004,0.001,0.024], cornerRadius: 0.00015),
                                materials: [UnlitMaterial(color: .systemPurple)])
        strip.position = [sign * (vehicleID == "compact" ? 0.0106 : 0.0119),0.006,-0.008]
        group.addChild(strip)
      }
      pose.addChild(group)
      stripes = group
      var material = UnlitMaterial(color: .systemPurple)
      material.blending = .transparent(opacity: .init(floatLiteral: 0.42))
      let trail = ModelEntity(mesh: .generateSphere(radius: 0.002), materials: [material])
      trail.scale = [1.6,0.5,4]
      trail.position = [0,0,-0.031]
      pose.addChild(trail)
      plume = trail
    }
    plume?.isEnabled = inventory.boosting
  }

  @MainActor @objc private func firePulse() {
    guard mode == .onFoot, inventory.held == .blaster, phase == .ready, settingsPanel.isHidden,
          let avatar, let prop = avatar.root.findEntity(named: "held item"),
          let stage = carAnchor, pulseEffects.acceptShot(at: CACurrentMediaTime()) else { return }
    let emitter = prop.findEntity(named: "Silhouette") ?? prop
    let muzzle = emitter.visualBounds(relativeTo: prop)
    let origin = prop.convert(position: [muzzle.center.x, muzzle.center.y, muzzle.max.z], to: nil)
    let facing = avatar.root.transformMatrix(relativeTo: nil).columns.2
    guard let heading = RallyPulseEffects.heading([facing.x,facing.y,facing.z]),
          [origin.x,origin.y,origin.z].allSatisfy({ $0.isFinite }) else { return }
    play("pulse")
    pulseEffects.emit(from: origin, heading: heading, stage: stage, session: arView.session)
  }
  @MainActor @objc private func toggleBoost() {
    guard phase == .ready, mode == .driving, inventory.remaining > 0 else { return }
    if inventory.boosting { inventory.stopBoost() } else { inventory.boosting = true }
    if inventory.boosting { play("boost") }
    refreshBoostVisuals()
    physics.boost(inventory.boosting)
  }

  @MainActor private func equip(_ walker: RallyWalker) {
    walker.root.findEntity(named: "held item")?.removeFromParent()
    if let held = inventory.held, let model = held.model() {
      model.name = "held item"
      model.position = .zero
      walker.handAnchor.addChild(model)
    }
  }

  @MainActor @objc private func interact() {
    guard !recovering, phase == .ready, settingsPanel.isHidden, let pose = vehiclePose else { return }
    switch mode {
    case .driving:
      guard lastSpeed <= 0.01, pedals.throttle == 0, let door,
            let anchor = carAnchor else { return }
      let query = ARRaycastQuery(origin: door + SIMD3(0, 0.015, 0), direction: [0,-1,0],
                                 allowing: .existingPlaneGeometry, alignment: .horizontal)
      guard let floor = arView.session.raycast(query).first else { return }
      let y = floor.worldTransform.columns.3.y
      currentCar?.floorY = y
      guard abs(y - door.y) < 0.018 else { return }
      let start = SIMD3(door.x, y, door.z)
      for z: Float in [0.008, -0.002, 0.018] {
        let side = pose.convert(position: [-0.023, 0, z], to: nil)
        guard let spot = walkingSurface.position([side.x, y, side.z], from: start,
          vehiclePose: pose, hasSceneReconstruction: hasSceneReconstruction), district.permits(spot) else { continue }
        releaseInputs()
        physics.setPaused(true)
        let walker = RallyWalker()
        anchor.addChild(walker.root)
        outsideDoor = spot
        walker.root.setPosition(door, relativeTo: nil)
        equip(walker)
        avatar = walker
        mode = .exiting
        transitionTime = 0
        updateMessage()
        return
      }
      message.text = "Neben der Fahrertür ist kein freier Boden erkannt."
      message.isHidden = false
    case .onFoot:
      if let avatar {
        let position = avatar.root.position(relativeTo: nil)
        if let shop = district.entry(at: position),
           let route = district.visit(shop, from: position, now: CACurrentMediaTime()) {
          releaseInputs()
          visit = route
          mode = .visiting
          updateMessage()
          return
        }
        if let target = district.fleet.nearby(position), let anchor = carAnchor {
          releaseInputs()
          targetCar = target
          target.previousControl = target.control
          target.control = .reserved
          outsideDoor = position
          transitionTime = 0
          mode = .takingOver
          if let driver = target.driver, driver.isEnabled {
            let walker = RallyWalker()
            anchor.addChild(walker.root)
            walker.root.setPosition(driver.position(relativeTo: nil), relativeTo: nil)
            driver.isEnabled = false
            displacedDriver = walker
          }
          updateMessage()
          return
        }

      }
      guard nearDoor, let avatar else { return }
      releaseInputs()
      outsideDoor = avatar.root.position(relativeTo: nil)
      mode = .entering
      transitionTime = 0
      updateMessage()
    default: break
    }
  }

  @MainActor private func switchVehicle(to target: StreetCar) {
    RallyLog.record("Fahrzeugwechsel " + target.profile)
    guard let old = currentCar else { return }
    preparingSwitch = true
    let generation = placementGeneration
    let p = target.position
    let floor = ARRaycastQuery(origin: p + [0,0.03,0], direction: [0,-1,0], allowing: .existingPlaneGeometry, alignment: .horizontal)
    guard let hit = arView.session.raycast(floor).first else { cancelSwitch(); return }
    let ground = SIMD3(p.x,hit.worldTransform.columns.3.y,p.z)
    physics.removeStaticMesh(target.id)
    physics.prepareVehicle(at: ground,heading: target.yaw,profile: target.profile) { [weak self] result in
      guard let self, self.placementGeneration == generation else { return }
      guard case .success(let state) = result, let transform = state.chassis?.matrix else {
        self.cancelSwitch()
        let previous = old.position
        self.preparingSwitch = true
        self.mode = .takingOver
        self.physics.prepareVehicle(at: [previous.x,old.floorY,previous.z], heading: old.yaw, profile: old.profile) { restored in
          guard generation == self.placementGeneration else { return }
          self.preparingSwitch = false
          self.mode = .onFoot
          if case .failure(let error) = restored { self.stopAfterPhysicsFailure(error); return }
          self.physics.wings(self.inventory.wings)
          self.updateMessage()
        }
        return
      }
      old.goal = -1
      old.control = .vacant
      old.damage = self.damage
      old.gear = self.inventory.switchGear(to: target.gear)
      self.damage = target.damage
      self.stripes?.removeFromParent()
      self.plume?.removeFromParent()
      self.wingModel?.removeFromParent()
      self.wingModel = nil
      self.stripes = nil
      self.plume = nil
      self.deployed = false
      target.floorY = ground.y
      target.control = .player
      self.currentCar = target
      self.rememberSupport(state,transform:transform)
      self.vehiclePose = target.pose
      self.vehicleVisualRoot = target.visual.root
      self.wheels = target.visual.wheels
      self.vehicleTrim = []
      self.placementFloorY = ground.y
      self.carModelCenter = target.visual.root.visualBounds(relativeTo: target.visual.root).center
      self.carRadius = simd_length(target.half)
      self.applyVehicleTransforms(state,chassisTransform: transform,pose: target.pose,visualRoot: target.visual.root)
      if let walker = self.displacedDriver {
        walker.animate(dt: 0,velocity: .zero)
        target.departed = walker
        target.awayDirection = target.pose.orientation(relativeTo: nil).act([0,0,-1])
        target.walkingAway = 3
      }
      self.displacedDriver = nil
      self.targetCar = nil
      self.preparingSwitch = false
      self.outsideDoor = target.pose.convert(position: target.door,to: nil)
      self.mode = .entering
      self.transitionTime = 0.24
      self.lastSpeed = 0
      self.updateMessage()
      let notice = target.title + (target.model.map { String(format: " · max. %.2f m/s",$0.topSpeed) } ?? "")
      self.message.text = notice
      self.message.isHidden = false
      UIAccessibility.post(notification: .announcement, argument: notice)
    }
  }

  @preconcurrency @MainActor private func cancelSwitch() {
    if let targetCar { targetCar.control = targetCar.previousControl }
    if displacedDriver != nil { targetCar?.driver?.isEnabled = true }
    displacedDriver?.root.removeFromParent()
    displacedDriver = nil
    targetCar = nil
    preparingSwitch = false
    avatar?.root.setPosition(outsideDoor,relativeTo: nil)
    mode = .onFoot
    updateMessage()
  }

  @MainActor private func tickWalking(_ dt: Float) {
    guard let avatar, !preparingSwitch else { return }
    if mode == .takingOver, let target = targetCar {
      transitionTime += dt
      let threshold = target.pose.convert(position: target.door, to: nil)
      let side = target.pose.convert(position: target.door + [-0.013,-0.008,0], to: nil)
      let seat = target.pose.convert(position: [-0.004,0.002,0.002], to: nil)
      let approach = min(1,transitionTime / 0.8)
      let enter = min(1,max(0,(transitionTime-1.55)/0.85))
      let previous = avatar.root.position(relativeTo: nil)
      let next = outsideDoor + (threshold-outsideDoor)*approach + (seat-threshold)*enter
      avatar.root.setPosition(next,relativeTo: nil)
      avatar.animate(dt: dt,velocity: (next-previous)/max(dt,0.001))
      if let walker = displacedDriver {
        let step = min(1,max(0,(transitionTime-0.5)/0.9))
        let walk = max(0,transitionTime-1.4)
        let away = target.pose.orientation(relativeTo: nil).act(SIMD3<Float>(0,0,-0.012))
        let p = seat + (side-seat)*step + away*walk
        walker.root.setPosition(p,relativeTo: nil)
        walker.root.orientation = simd_quatf(angle: target.yaw + .pi,axis: [0,1,0])
        walker.animate(dt: dt,velocity: walk > 0 ? away : .zero)
      }
      if transitionTime >= 2.4 { switchVehicle(to: target) }
      return
    }
    if var route = visit {
      let step = route.sample(at: CACurrentMediaTime())
      visit = route
      let previous = avatar.root.position(relativeTo: nil)
      avatar.root.isEnabled = !step.hidden
      avatar.root.setPosition(step.position, relativeTo: nil)
      avatar.animate(dt: dt, velocity: (step.position - previous) / max(dt,0.001))
      if step.done {
        visit = nil
        mode = .onFoot
        let safeExit = walkingSurface.position(route.exit, from: route.start, vehiclePose: vehiclePose,
          hasSceneReconstruction: hasSceneReconstruction) ?? route.start
        avatar.root.setPosition(safeExit, relativeTo: nil)
        district.finish(route.index)
        if let item = district.reward(route.index), inventory.pick(item) {
          equip(avatar)
          play("pickup")
          updateMessage()
          let confirmation = item.title + " erhalten"
          message.text = confirmation
          message.isHidden = false
          DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            if self?.message.text == confirmation { self?.updateMessage() }
          }
        } else { updateMessage() }
      }
      return
    }
    guard settingsPanel.isHidden else { return }
    if mode == .entering || mode == .exiting {
      transitionTime += dt
      let t = min(1, transitionTime / 0.24)
      if let door {
        let progress = mode == .entering ? 1 - t : t
        avatar.root.setPosition(door + (outsideDoor - door) * progress, relativeTo: nil)
        avatar.animate(dt: dt, velocity: (outsideDoor - door) * (mode == .entering ? -4 : 4))
      }
      guard t >= 1 else { return }
      if mode == .entering {
        avatar.root.removeFromParent()
        self.avatar = nil
        inventory.enterVehicle()
        refreshBoostVisuals()
        if inventory.wings, wingModel == nil, let wing = RallyItem.wings.model(), let pose = vehiclePose {
          wing.scale *= 2
          wing.position = [0,0.02,-0.006]
          pose.addChild(wing)
          wingModel = wing
          physics.wings(true)
        }
        mode = .driving
        if let model = currentCar?.model { speed.accessibilityValue = model.title + String(format: ", %.2f m/s",model.topSpeed) }
        calibrateSteering()
        physics.setPaused(false)
      } else { mode = .onFoot }
      updateMessage()
      return
    }
    // ARKit's raw camera X axis is sensor-oriented. In landscape it can
    // become vertical, leaving the walking controller with no horizontal axis.
    if let camera = arView.session.currentFrame?.camera,
       let orientation = root.window?.windowScene?.interfaceOrientation {
      let right = camera.viewMatrix(for: orientation).inverse.columns.0
      walkingRight = RallyWalking.horizontalRight([right.x,right.y,right.z], previous: walkingRight)
    }
    let velocity = RallyWalking.velocity(input: walkInput, cameraRight: walkingRight)
    let start = avatar.root.position(relativeTo: nil)


    let wasNear = nearDoor
    if dt > 0, simd_length(velocity) > 0.001,
      let next = walkingSurface.position(start + velocity * dt, from: start,
        vehiclePose: vehiclePose, hasSceneReconstruction: hasSceneReconstruction) {
      guard district.permits(next) else { return }
      avatar.root.setPosition(next, relativeTo: nil)
      avatar.animate(dt: dt, velocity: velocity)
    } else { avatar.animate(dt: dt, velocity: .zero) }
    if nearbyCar !== district.fleet.nearby(avatar.root.position(relativeTo: nil)) || displayedEntry != district.entry(at: avatar.root.position(relativeTo: nil)) || wasNear != nearDoor { updateMessage() }
  }

  private func startDisplayLink() {
    displayLink?.invalidate()
    let target = DisplayLinkTarget()
    target.view = self
    let link = CADisplayLink(target: target, selector: #selector(DisplayLinkTarget.tick(_:)))
    link.add(to: .main, forMode: .common)
    displayLink = link
  }
  @MainActor private func frame(_ link: CADisplayLink) {
    os_signpost(.begin,log:Self.frameLog,name:"Room Rallye frame")
    defer { os_signpost(.end,log:Self.frameLog,name:"Room Rallye frame") }
    if previousFrameStamp > 0 { longestFrame = max(longestFrame,link.timestamp-previousFrameStamp) }
    previousFrameStamp = link.timestamp
    diagnosticFrames += 1
    if diagnosticFrameStart == 0 { diagnosticFrameStart = link.timestamp }
    let interval = link.timestamp-diagnosticFrameStart
    if interval >= 1 {
      let running = phase == .ready && !trackingInterrupted && settingsPanel.isHidden
      var jobs = checkpointRace.diagnosticJobs
      if physicsStepPending { jobs.insert("Jolt-\(physicsRequest)") }
      for id in meshWork.keys { if let revision = meshRevisions[id] { jobs.insert("Mesh-\(revision)") } }
      let tracking = arView.session.currentFrame.map { String(describing:$0.camera.trackingState) } ?? "kein Frame"
      let fps = Int(Double(diagnosticFrames)/interval)
      let cpu = clock()
      let load = 100 * Double(cpu-previousCPU) / Double(CLOCKS_PER_SEC) / interval
      previousCPU = cpu
      let timing = String(format:"frameMeanMs=%.2f frameMaxMs=%.2f processCPUPercent=%.1f",
                          interval*1000/Double(diagnosticFrames),longestFrame*1000,load)
      longestFrame = 0
      RallyDiagnostics.shared.sample("\(timing) fps=\(fps) phase=\(phase) mode=\(mode) vehicle=\(currentCar?.profile ?? vehicleID) tracking=\(tracking) \(checkpointRace.diagnosticProgress) jobs=\(jobs.count)",
                                    session:diagnosticSession,playing:running,jobs:jobs)
      diagnosticFrames = 0
      diagnosticFrameStart = link.timestamp
    }
    guard !recovering else { return }
    if debugVisible, link.timestamp >= nextScanReport {
      nextScanReport = link.timestamp+0.75
      let tracking = arView.session.currentFrame.map { String(describing:$0.camera.trackingState) } ?? "unbekannt"
      inputDiagnostics.text = district.scanSummary + " · " + tracking + "\n" + String(format:"Gas %+.1f | Bremse %.1f | Lenkung %+.2f",pedals.throttle,pedals.brake,steering)
      if case .normal = arView.session.currentFrame?.camera.trackingState { district.showSamples(near:arView.cameraTransform.translation,in:arView) }
    }
    if phase != .ready || mode != .driving || damage.percent >= 100 || !settingsPanel.isHidden { checkpointRace.pause() }
    guard damage.percent < 100 else { return }
    if phase == .ready, settingsPanel.isHidden, let visual = vehicleVisualRoot,
       let camera = arView.session.currentFrame?.camera, case .normal = camera.trackingState,
       let orientation = root.window?.windowScene?.interfaceOrientation {
      let height = RallyScale.metres(1.8)
      let walker = avatar.flatMap { model -> SIMD3<Float>? in
        guard rrTrackWalker(mode == .driving, true, model.root.isEnabled) else { return nil }
        return model.root.convert(position: [0,height/2,0], to: nil)
      }
      directionHUD.update(root: root, camera: camera, orientation: orientation,
        vehicle: visual.convert(position: carModelCenter, to: nil), vehicleRadius: carRadius,
        walker: walker, walkerRadius: height * 0.56, checkpoint: checkpointRace.target,
        avoiding: [checkpointRace.overlay, resetButton, diagnosisButton, debugButton, scanButton, interaction,
                   throttleButton, brakeButton, boostButton, equipmentButton, cycleButton,
                   steeringPad, speed, message, inputDiagnostics])
    } else { directionHUD.hide() }
    if phase == .ready, let pose = vehiclePose {
      let camera = arView.cameraTransform.translation
      if let floorY = placementFloorY {
        let car = pose.position(relativeTo:nil)
        if district.raceReservation == nil { district.raceReservation = { [weak self] in self?.checkpointRace.reserves($0) ?? false } }
        district.explore(in: arView,time:link.timestamp,floorY:floorY,player:avatar?.root.position(relativeTo:nil) ?? car,
                         car:car,install:replaceCollider)
      }
      if mode == .driving, settingsPanel.isHidden, !trackingInterrupted {
        let forward = pose.orientation(relativeTo: nil).act(SIMD3<Float>(0,0,1))
        checkpointRace.tick(view: arView, district: district, car: pose.position(relativeTo: nil),
                            playerForward: forward, speed: lastSpeed,
                            playerHalfWidth: currentCar?.half.x ?? 0.013, time: link.timestamp)
      } else { checkpointRace.pause() }
      for id in checkpointRace.drainRemoved() { physics.removeStaticMesh(id) }
      refreshLocalMeshes(around:pose.position(relativeTo:nil),time:link.timestamp)
      let publish = !actorBatchPending && link.timestamp - lastActorBatch >= 1.0 / 30.0
      var actors: [(UUID,SIMD3<Float>,SIMD3<Float>,Float)] = []
      district.updateDetail(view: arView, camera: camera, time: link.timestamp,
                            walkerPosition: avatar?.root.position(relativeTo: nil),
                            parkedCar: pose, raceCars: checkpointRace.trafficObstacles) { id, point, half, yaw in
        if publish { actors.append((id,point,half,yaw)) }
      }
      if !actors.isEmpty {
        actorBatchPending = true
        lastActorBatch = link.timestamp
        physics.updateActors(actors) { [weak self] in self?.actorBatchPending = false }
      }
      district.fleet.walkAway(dt: Float(link.duration), surface: walkingSurface, reconstruction: hasSceneReconstruction, allowed: district.permits)
      if link.timestamp >= pressureUntil { updateSmoke(pose, time: link.timestamp) }
      let show = simd_distance(camera, pose.position(relativeTo: nil)) < (trimVisible ? 0.9 : 0.75)
      if show != trimVisible {
        for trim in vehicleTrim { trim.isEnabled = show }
        trimVisible = show
      }
    }
    updatePlacementCandidate()
    if phase == .aiming, let floor = placementCandidate {
      district.explore(in:arView,time:link.timestamp,floorY:floor.y,player:floor,car:floor,install:replaceCollider)
    }
    guard phase == .ready, let pose = vehiclePose else {
      previousTime = 0
      return
    }
    if mode != .driving {
      let dt = previousTime == 0 ? 0 : min(0.05, link.timestamp - previousTime)
      previousTime = link.timestamp
      tickWalking(Float(dt))
      return
    }
    if checkpointRace.hasEvent {
      guard settingsPanel.isHidden, !trackingInterrupted else { previousTime = 0; return }
    }
    if checkpointRace.holding { previousTime = link.timestamp; return }
    guard placementPhysicsMode == .fullJolt, !physicsStepPending, !physicsFailed else { return }
    let dt = previousTime == 0 ? 0 : link.timestamp - previousTime
    previousTime = link.timestamp
    physicsStepPending = true
    let generation = placementGeneration
    physicsRequest &+= 1
    physics.step(dt,opponents:checkpointRace.commands) { [weak self, weak pose] result in
      guard let self else { return }
      guard generation == self.placementGeneration else { return }
      self.physicsStepPending = false
      guard let pose, let visualRoot = self.vehicleVisualRoot, self.phase == .ready, self.mode == .driving else { return }
      guard case .success(let state) = result else {
        if case .failure(let error) = result { self.recoverVehicle(after:error) }
        return
      }
      guard let chassisTransform = state.chassis?.matrix,
        isFiniteTransform(chassisTransform), state.wheels.count == self.wheels.count,
        state.wheels.count == 4,
        state.wheels.enumerated().allSatisfy({ $0.offset == $0.element.wheelIndex && $0.element.matrix != nil })
      else {
        self.recoverVehicle(after:PhysicsFailure.invalidDecodedState(state))
        return
      }
      // A 5 cm thick Jolt floor is solid throughout its interior. Only a
      // swept crossing of its underside is evidence of tunnelling.
      if state.groundedWheelCount == 0, let old = self.lastValidState?.chassis, let support = self.safeSupport,
         self.installedPlanes.values.contains(where: { plane in
           abs(plane.0.y-support.point.y) < 0.008 && RallyFloorBreach.crossed(from:[old.positionX,old.positionY,old.positionZ],
             to:[chassisTransform.columns.3.x,chassisTransform.columns.3.y,chassisTransform.columns.3.z],
             center:plane.0,extent:plane.1,yaw:plane.2)
         }) {
        self.recoverVehicle(after:PhysicsFailure(code:16,description:"Fahrzeug hat den Boden-Collider durchquert.",
          operation:"step.floor-penetration",simulationStep:state.simulationStep,timeStep:state.timeStep,
          expectedWheels:4,outputWheels:state.wheels.count,transformsFinite:true))
        return
      }
      self.rememberSupport(state, transform:chassisTransform)
      if self.awaitingFirstStep {
        self.awaitingFirstStep = false
        UserDefaults.standard.removeObject(forKey:"DriveBot.placementStage")
      }
      if CACurrentMediaTime() >= self.nextMetrics {
        self.nextMetrics = CACurrentMediaTime()+10
        var groups: [String:Int] = [:]
        func count(_ e: Entity, group: String) {
          let category = e.name.hasPrefix("diag.") ? e.name : group
          groups[category,default:0] += 1
          for child in e.children { count(child,group:category) }
        }
        for anchor in self.arView.scene.anchors { count(anchor,group:"other") }
        let monitor = RallyPressureMonitor.shared
        let ambient = self.district.fleet.cars.filter { $0.model != nil && $0.control != .player && $0.control != .vacant }.count
        RallyLog.record("Entities=\(groups) ambientNPC=\(ambient) raceNPC=\(state.opponents.count) lots=\(self.district.colliderIDs.count) phys_footprintMiB=\(RallyLog.memoryMB) peakMiB=\(RallyLog.peakMB)")
        let staticMeshes = Int(state.bodyCount) - Int(state.vehicleCount) - Int(state.floorCount) - Int(state.actorCount)
        RallyLog.record("Bodies=\(state.bodyCount) constraints=\(state.vehicleCount) floors=\(state.floorCount) actors=\(state.actorCount) staticMeshes=\(staticMeshes)")
        RallyLog.record("Mesh installs/interval=\(self.meshUpdates) inFlight=\(self.meshWork.count) dirty=\(self.dirtyMeshes.count) local=\(self.localMeshes.count) views=\(monitor.subscribers) memoryObservers=\(monitor.observerCount) lifecycleObservers=\(2*monitor.subscribers) displayLink=\(self.displayLink != nil) warnings=\(monitor.received)")
        RallyLog.record("Active displayLinks=\(monitor.activeDisplayLinks) motionLoops=\(monitor.motionLoops) pendingTimers=\(monitor.pendingTimers)")
        let p = chassisTransform.columns.3
        RallyLog.record("Profil=\(self.currentCar?.profile ?? self.vehicleID) step=\(state.simulationStep) dt=\(state.timeStep) Räder=\(state.wheels.count) Kontakt=\(state.groundedWheelCount) xyz=\(p.x),\(p.y),\(p.z) m/s=\(state.speedMetersPerSecond) Rotation=gültig op=\(state.operation) Wiederherstellungen=\(self.recoveryCount)")
        self.meshUpdates = 0
      }
      self.checkpointRace.apply(state.opponents)
      self.applyVehicleTransforms(state, chassisTransform: chassisTransform, pose: pose,
                                  visualRoot: visualRoot)
      let airborne = chassisTransform.columns.1.y > 0.38 && self.inventory.shouldGlide(groundedWheels: state.groundedWheelCount)
      if airborne != self.deployed, let wing = self.wingModel {
        self.deployed = airborne
        var transform = wing.transform
        transform.scale.x = RallyScale.factor * (airborne ? 7 : 2)
        wing.move(to: transform, relativeTo: wing.parent, duration: 0.18)
      }
      let wasStopped = self.lastSpeed <= 0.01
      self.lastSpeed = state.speedMetersPerSecond
      if wasStopped != (self.lastSpeed <= 0.01) { self.updateMessage() }
      self.pedals.observe(speed: state.speedMetersPerSecond, appliedBrake: state.appliedBrake)
      if state.collided, self.damage.hit(at: CACurrentMediaTime(), amount: self.currentCar?.model == .pickup ? 13 : self.currentCar?.model == .convertible ? 20 : 17), self.damage.percent == 100 {
        self.finishWasted()
        return
      }
      self.speed.text = (self.inventory.wings ? "◇ " : "") + String(format: "%.2f m/s", state.speedMetersPerSecond) + "\n" + self.damageText
      if self.inventory.boosting {
        let p = chassisTransform.columns.3
        self.inventory.sample([p.x,p.z], elapsed: Float(dt), speed: state.speedMetersPerSecond)
        self.boostButton.setTitle("NOS " + String(Int(ceil(self.inventory.remaining * 10))) + "%", for: .normal)
        if !self.inventory.boosting { self.physics.boost(false); self.refreshBoostVisuals(); self.updateMessage() }
      }
      self.lastSuccessfulOperation = state.operation
      if state.collided { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    }
  }

  private func updateSmoke(_ pose: Entity, time: TimeInterval) {
    guard damage.smokeLevel > 0 else { return }
    let heavy = damage.smokeLevel == 2
    if time - smokeTime > (heavy ? 0.12 : 0.32) {
      smokeTime = time
      let puff = ModelEntity(mesh: .generateSphere(radius: heavy ? 0.003 : 0.0018),
                             materials: [UnlitMaterial(color: (heavy ? UIColor.darkGray : .lightGray).withAlphaComponent(0.65))])
      pose.addChild(puff)
      puff.position = [0,0.014,0.009]
      smoke.append((puff,time))
    }
    smoke.removeAll { puff in
      let age = Float(time - puff.born)
      if age > 0.85 { puff.entity.removeFromParent(); return true }
      puff.entity.position.y = 0.014 + age * 0.025
      puff.entity.position.x = sin(age * 5) * 0.002
      puff.entity.scale = SIMD3(repeating: 1 + age)
      return false
    }
  }

  private func finishWasted() {
    physics.setPaused(true)
    root.isUserInteractionEnabled = false
    let label = UILabel(frame: root.bounds)
    label.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    label.backgroundColor = UIColor.black.withAlphaComponent(0.7)
    label.textColor = .systemRed
    label.font = .systemFont(ofSize: 68, weight: .black)
    label.textAlignment = .center
    label.text = "WASTED"
    root.addSubview(label)
    speed.text = "0 m/s\n" + damageText
    DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
      self?.raceEvents.invokeMethod("wasted", arguments: nil)
    }
  }

  private func applyVehicleTransforms(
    _ state: DBJoltVehicleState, chassisTransform: simd_float4x4,
    pose: Entity, visualRoot: Entity
  ) {
    pose.setTransformMatrix(chassisTransform, relativeTo: nil)
    let inverseChassis = chassisTransform.inverse
    let scale = visualRoot.scale.x
    for (wheel, value) in zip(wheels, state.wheels) {
      guard let matrix = value.matrix else { continue }
      wheel.transform.matrix = rallyWheelModelTransform(
        chassisLocal: inverseChassis * matrix, visualScale: scale)
    }
  }

  private var safeSupport: (car: UUID, point: SIMD3<Float>, yaw: Float)?
  private var lastValidState: DBJoltVehicleState?
  private var recoveryBudget = RallyRecoveryBudget()
  private var recoveryCount: Int { recoveryBudget.attempts }
  private var recovering = false

  private func rememberSupport(_ state: DBJoltVehicleState, transform: simd_float4x4) {
    lastValidState = state
    guard let car = currentCar, state.groundedWheelCount >= 3, transform.columns.1.y > 0.75,
          state.supportHeight.isFinite else { return }
    let p = transform.columns.3, forward = transform.columns.2
    safeSupport = (car.id,[p.x,state.supportHeight,p.z],atan2(forward.x,forward.z))
  }

  @MainActor private func recoverVehicle(after error: Error) {
    let now = CACurrentMediaTime()
    if let failure = error as? PhysicsFailure, failure.operation.hasPrefix("step.encode-opponent/") {
      guard let id = UUID(uuidString:String(failure.operation.dropFirst("step.encode-opponent/".count))),
            checkpointRace.prepareOpponentRecovery(id,district:district) else {
        stopAfterPhysicsFailure(error); return
      }
      PhysicsDiagnostics.save(physicsReport(error,failure:failure))
      RallyLog.record("Renngegner Wiederherstellung angefordert \(id) step=\(failure.simulationStep)")
      physics.removeStaticMesh(id)
      previousTime = 0
      physics.setPaused(trackingInterrupted || mode != .driving)
      sendInput()
      return
    }
    guard let failure = error as? PhysicsFailure, [11,13,14,15,16].contains(failure.code),
          !recovering,
          let support = safeSupport, let car = currentCar, support.car == car.id,
          recoveryBudget.take(at:now) else {
      stopAfterPhysicsFailure(error); return
    }
    let report = physicsReport(error, failure:failure)
    PhysicsDiagnostics.save(report)
    RallyLog.record("Wiederherstellung \(recoveryCount) Fehler=\(failure.operation) step=\(failure.simulationStep) dt=\(failure.timeStep)")
    recovering = true
    checkpointRace.pause()
    releaseInputs()
    previousTime = 0
    let generation = placementGeneration
    physics.prepareVehicle(at:support.point,heading:support.yaw,profile:car.profile) { [weak self] result in
      guard let self, self.placementGeneration == generation else { return }
      self.recovering = false
      guard case .success(let state) = result, let transform = state.chassis?.matrix,
            let pose = self.vehiclePose, let visual = self.vehicleVisualRoot else {
        self.stopAfterPhysicsFailure(error); return
      }
      self.rememberSupport(state,transform:transform)
      self.applyVehicleTransforms(state,chassisTransform:transform,pose:pose,visualRoot:visual)
      self.physics.wings(self.inventory.wings)
      self.physics.boost(self.inventory.boosting)
      self.previousTime = 0
      self.physics.setPaused(self.trackingInterrupted || self.mode != .driving)
      self.sendInput()
    }
  }

  private func physicsReport(_ error: Error, failure: PhysicsFailure?) -> String {
    var report = PhysicsDiagnostics.make(vehicleID:currentCar?.profile ?? vehicleID,error:error,
                                          failure:failure,lastSuccessfulOperation:lastSuccessfulOperation)
    if let state = lastValidState, let pose = state.chassis {
      report += "\nLetzter gültiger Zustand: step=\(state.simulationStep) dt=\(state.timeStep) Räder=\(state.wheels.count) Kontakt=\(state.groundedWheelCount) Rotation=gültig xyz=\(pose.positionX),\(pose.positionY),\(pose.positionZ) m/s=\(state.speedMetersPerSecond)"
    }
    return report + "\nAutomatische Wiederherstellungsversuche: \(recoveryCount)"
  }

  private func stopAfterPhysicsFailure(_ error: Error) {
    guard !physicsFailed else { return }
    physicsFailed = true
    releaseInputs()
    physics.setPaused(true)
    MainActor.assumeIsolated { directionHUD.hide() }
    displayLink?.isPaused = true
    phase = .interrupted
    let failure = error as? PhysicsFailure
    let report = physicsReport(error,failure:failure)
    RallyLog.record("Physikfehler " + String(failure?.code ?? (error as NSError).code))
    PhysicsDiagnostics.save(report)
    message.text = "Physikfehler \(failure?.code ?? (error as NSError).code): \(error.localizedDescription)"
    message.isHidden = false
    Self.logger.error("Physics paused: \(error.localizedDescription, privacy: .public)")
  }

  private func updatePlacementCandidate() {
    guard phase == .aiming || phase == .scanning else {
      placementMarker?.isEnabled = false
      return
    }
    let center = CGPoint(x: arView.bounds.midX, y: arView.bounds.midY)
    guard let hit = arView.raycast(
      from: center, allowing: .existingPlaneGeometry, alignment: .horizontal
    ).first(where: { result in
      guard let plane = result.anchor as? ARPlaneAnchor else { return false }
      return plane.extent.x > 0.3 && plane.extent.z > 0.3
    }), let plane = hit.anchor as? ARPlaneAnchor else {
      placementCandidate = nil
      placementPlane = nil
      placementMarker?.isEnabled = false
      if hasFloor { phase = .aiming }
      return
    }
    let position = SIMD3(
      hit.worldTransform.columns.3.x, hit.worldTransform.columns.3.y,
      hit.worldTransform.columns.3.z)
    guard position.x.isFinite, position.y.isFinite, position.z.isFinite else { return }
    placementCandidate = position
    placementPlane = plane
    if placementMarker == nil {
      let marker = ModelEntity(
        mesh: .generateBox(size: [0.12, 0.002, 0.12], cornerRadius: 0.0009),
        materials: [SimpleMaterial(color: .systemTeal.withAlphaComponent(0.72), isMetallic: false)])
      let anchor = AnchorEntity(world: position)
      anchor.addChild(marker)
      arView.scene.addAnchor(anchor)
      placementMarker = marker
    }
    placementMarker?.isEnabled = true
    placementMarker?.setPosition(position + SIMD3(0, 0.003, 0), relativeTo: nil)
    phase = .aiming
  }

  @objc private func resumeIfTracked() {
    guard UIApplication.shared.applicationState == .active,
          let frame = arView.session.currentFrame,
          case .normal = frame.camera.trackingState else { return }
    trackingInterrupted = false
    guard !physicsFailed, phase == .interrupted else { return }
    physics.setPaused(mode != .driving)
    phase = carAnchor == nil ? (hasFloor ? .aiming : .scanning) : .ready
  }

  func session(_ session: ARSession, cameraDidChangeTrackingState camera: ARCamera) {
    // The session delegate queue is main, shared with the display link.
    RallyLog.record("Tracking " + String(describing: camera.trackingState))
    switch camera.trackingState {
    case .normal:
      trackingGrace?.cancel()
      trackingGrace = nil
      resumeIfTracked()
    case .limited:
      guard trackingGrace == nil, !trackingInterrupted else { return }
      let pending = DispatchWorkItem { [weak self] in
        guard let self else { return }
        self.trackingGrace = nil
        if case .normal = self.arView.session.currentFrame?.camera.trackingState { return }
        self.interrupted()
      }
      trackingGrace = pending
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: pending)
    default: interrupted()
    }
  }
  func sessionWasInterrupted(_ session: ARSession) {
    DispatchQueue.main.async { [weak self] in self?.interrupted() }
  }
  func sessionInterruptionEnded(_ session: ARSession) {
    Self.logger.notice("AR interruption ended; waiting for tracking recovery")
  }
  func sessionShouldAttemptRelocalization(_ session: ARSession) -> Bool {
    true
  }
  func session(_ session: ARSession, didFailWithError error: Error) {
    DispatchQueue.main.async {
      self.interrupted()
      self.message.text = "AR-Fehler: \(error.localizedDescription)"
    }
  }
  func session(_ session: ARSession, didAdd anchors: [ARAnchor]) { process(anchors) }
  func session(_ session: ARSession, didUpdate anchors: [ARAnchor]) { process(anchors) }
  func session(_ session: ARSession, didRemove anchors: [ARAnchor]) {
    if !Thread.isMainThread {
      DispatchQueue.main.async { [weak self] in self?.session(session, didRemove: anchors) }
      return
    }
    for anchor in anchors {
      if placementPlane?.identifier == anchor.identifier {
        placementCandidate = nil
        placementPlane = nil
        placementMarker?.isEnabled = false
      }
      meshLastAttempt[anchor.identifier] = nil
      meshSignatures[anchor.identifier] = nil
      installedPlanes[anchor.identifier] = nil
      localMeshes.remove(anchor.identifier)
      dirtyMeshes.remove(anchor.identifier)
      meshRevisions.removeValue(forKey: anchor.identifier)
      physics.removeStaticMesh(anchor.identifier)
      debugEntities.removeValue(forKey: anchor.identifier)?.removeFromParent()
      floorEntities.removeValue(forKey: anchor.identifier)?.removeFromParent()
      floorAnchors.removeValue(forKey: anchor.identifier)?.removeFromParent()
    }
  }

  private func process(_ anchors: [ARAnchor]) {
    if !Thread.isMainThread {
      DispatchQueue.main.async { [weak self] in self?.process(anchors) }
      return
    }
    for anchor in anchors {
      if let plane = anchor as? ARPlaneAnchor, plane.alignment == .horizontal, plane.extent.x > 0.3,
        plane.extent.z > 0.3
      {
        hasFloor = true
        if carAnchor == nil && !trackingInterrupted && !physicsFailed { phase = .aiming }
        installPlaneCollider(plane)
        if debugVisible { visualizeFloor(plane) }
      }
      if anchor is ARMeshAnchor, localMeshes.contains(anchor.identifier) { dirtyMeshes.insert(anchor.identifier) }
    }
  }
  private func visualizeFloor(_ plane: ARPlaneAnchor) {
    let size = SIMD3<Float>(max(0.01, plane.extent.x), 0.001, max(0.01, plane.extent.z))
    let entity = floorEntities[plane.identifier] ?? ModelEntity(
      mesh: .generateBox(size: SIMD3<Float>(repeating:1)),
      materials: [SimpleMaterial(color: .systemTeal.withAlphaComponent(0.12), isMetallic: false)])
    entity.scale = size
    let anchor = floorAnchors[plane.identifier] ?? AnchorEntity(world: plane.transform)
    anchor.transform.matrix = plane.transform
    entity.position = plane.center + SIMD3(0, 0.002, 0)
    entity.isEnabled = debugVisible

    if entity.parent == nil {
      anchor.addChild(entity)
      arView.scene.addAnchor(anchor)
    }
    floorAnchors[plane.identifier] = anchor
    floorEntities[plane.identifier] = entity

  }
  private func installPlaneCollider(_ plane: ARPlaneAnchor) {
    let center = plane.transform * SIMD4(plane.center.x, plane.center.y, plane.center.z, 1)
    let forward = plane.transform.columns.2
    var heading = atan2(forward.x, forward.z)
    var extent = SIMD2(plane.extent.x, plane.extent.z)
    if #available(iOS 16.0, *) {
      heading += plane.planeExtent.rotationOnYAxis
      extent = SIMD2(plane.planeExtent.width, plane.planeExtent.height)
    }
    let point = SIMD3(center.x,center.y,center.z)
    if let old = installedPlanes[plane.identifier], simd_distance(point,old.0) < 0.001,
       simd_distance(extent,old.1) < 0.003, abs(heading-old.2) < 0.005 { return }
    installedPlanes[plane.identifier] = (point,extent,heading)
    physics.replaceFloor(at: point, extent: extent,
                         heading: heading, identifier: plane.identifier)
  }
  private func refreshLocalMeshes(around car: SIMD3<Float>,time: TimeInterval) {
    guard hasSceneReconstruction,time >= nextMeshSelection,let frame = arView.session.currentFrame,
          case .normal = frame.camera.trackingState else { return }
    let pressured = time < pressureUntil
    nextMeshSelection = time + (pressured ? 1.0 : 0.30)
    let nearest = frame.anchors.compactMap { anchor -> (ARMeshAnchor,Float)? in
      guard let mesh = anchor as? ARMeshAnchor else { return nil }
      let p = mesh.transform.columns.3
      let distance = simd_distance(car,[p.x,p.y,p.z])
      return distance < 3 ? (mesh,distance) : nil
    }.sorted { $0.1 < $1.1 }.prefix(48)
    let selected = Set(nearest.map { $0.0.identifier })
    for id in localMeshes.subtracting(selected) {
      meshLastAttempt[id] = nil
      meshSignatures[id] = nil
      meshRevisions.removeValue(forKey:id)
      physics.removeStaticMesh(id)
    }
    dirtyMeshes.formIntersection(selected)
    dirtyMeshes.formUnion(selected.subtracting(localMeshes))
    localMeshes = selected
    let pending = nearest.filter { dirtyMeshes.contains($0.0.identifier) && meshWork[$0.0.identifier] == nil }
    for (mesh,_) in pending.sorted(by: { lhs,rhs in
      let left = meshLastAttempt[lhs.0.identifier] ?? -.infinity
      let right = meshLastAttempt[rhs.0.identifier] ?? -.infinity
      return left == right ? lhs.1 < rhs.1 : left < right
    }) {
      guard meshWork.count < (pressured ? 1 : 2) else { break }
      meshLastAttempt[mesh.identifier] = time
      dirtyMeshes.remove(mesh.identifier)
      schedule(mesh)
    }
  }

  @available(iOS 13.4, *) private func schedule(_ anchor: ARMeshAnchor) {
    let id = anchor.identifier
    // One immutable snapshot per anchor in flight. A busy mesh must still reach Jolt.
    guard meshWork[id] == nil, meshWork.count < 2 else { return }
    let revision = UUID()
    RallyDiagnostics.shared.markMainOperation("AR-Mesh-Snapshot")
    defer { RallyDiagnostics.shared.markMainOperation(nil) }
    guard let snapshot = RallyMeshSnapshot(anchor.geometry) else { return }
    meshRevisions[id] = revision
    let transform = anchor.transform
    let previous = meshSignatures[id]
    let item = DispatchWorkItem { [weak self] in
      var hash = Hasher()
      hash.combine(snapshot.vertices)
      hash.combine(snapshot.faces)
      hash.combine(snapshot.classes)
      hash.combine(snapshot.stride)
      hash.combine(snapshot.classStride)
      hash.combine(snapshot.indexWidth)
      for column in 0..<4 { hash.combine(transform[column]) }
      let signature = hash.finalize()
      let decoded = signature == previous ? nil : snapshot.decode(transform: transform)
      DispatchQueue.main.async { [weak self] in
        guard let self else { return }
        guard self.meshRevisions[id] == revision else { self.meshWork[id] = nil; return }
        guard !self.dirtyMeshes.contains(id), let (vertices,indices) = decoded else {
          self.meshWork.removeValue(forKey:id)
          return
        }
        self.meshSignatures[id] = signature
        self.meshUpdates += 1
        if indices.isEmpty { self.physics.removeStaticMesh(id) }
        else { self.replaceCollider(id:id,vertices:vertices,indices:indices) }
        // Hold the slot until Jolt consumes the bytes, even with a slow physics step.
        self.physics.afterPendingOperations { [weak self] in
          self?.meshWork.removeValue(forKey:id)
        }
      }
    }
    meshWork[id] = item
    meshQueue.async(execute: item)
  }

  private func replaceCollider(id: UUID, vertices: [SIMD3<Float>], indices: [UInt32]) {
    guard !vertices.isEmpty, !indices.isEmpty else { return }
    let vertexData = vertices.withUnsafeBytes { Data($0) }
    let indexData = indices.withUnsafeBytes { Data($0) }
    physics.replaceStaticMesh(id, vertices: vertexData, indices: indexData)
  }
}

private func isFiniteTransform(_ transform: simd_float4x4) -> Bool {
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

enum PhysicsDiagnostics {
  private static let key = "DriveBot.lastPhysicsDiagnostic"
  static func make(vehicleID: String, error: Error, failure: PhysicsFailure?, lastSuccessfulOperation: String) -> String {
    let bundle = Bundle.main
    let appVersion = bundle.object(
      forInfoDictionaryKey: "CFBundleShortVersionString"
    ) as? String ?? "unbekannt"
    let buildNumber = bundle.object(
      forInfoDictionaryKey: "CFBundleVersion"
    ) as? String ?? "unbekannt"
    let commit = bundle.object(
      forInfoDictionaryKey: "DriveBotCommit"
    ) as? String ?? "unbekannt"
    let nsError = error as NSError
    let operation = failure?.operation ?? "unbekannt"
    let transformsFiniteDescription = failure.map { $0.transformsFinite ? "ja" : "nein" } ?? "nicht erfasst"
    return [
      "DriveBot Physikdiagnose",
      "App-Version: " + appVersion,
      "Buildnummer: " + buildNumber,
      "Commit: " + commit,
      "Fahrzeug-ID: \(vehicleID)",
      "Fehlercode: \(failure?.code ?? nsError.code)",
      "Fehlerbeschreibung: \(error.localizedDescription)",
      "Operation: " + operation,
      "Letzte erfolgreiche Operation: \(lastSuccessfulOperation)",
      "Simulationsschritt: \(failure.map { String($0.simulationStep) } ?? "nicht erfasst")",
      "Zeitschritt: \(failure.map { String($0.timeStep) } ?? "nicht erfasst")",
      "Räder erwartet/ausgegeben: \(failure.map { "\($0.expectedWheels)/\($0.outputWheels)" } ?? "nicht erfasst")",
      "Transformationen endlich: " + transformsFiniteDescription,
    ].joined(separator: "\n")
  }
  static func save(_ report: String) {
    RallyDiagnostics.shared.event(report,critical:true)
    UserDefaults.standard.set(report, forKey:key)
  }
  static func load() -> String? { UserDefaults.standard.string(forKey: key) }
}

enum RallyFloorBreach {
  static func crossed(from a: SIMD3<Float>, to b: SIMD3<Float>, center: SIMD3<Float>,
                      extent: SIMD2<Float>, yaw: Float) -> Bool {
    let underside = center.y - 0.05
    guard a.y >= underside, b.y < underside else { return false }
    func inside(_ p: SIMD3<Float>) -> Bool {
      let x = p.x-center.x, z = p.z-center.z
      return abs(cos(yaw)*x-sin(yaw)*z) < extent.x/2-0.03 &&
             abs(sin(yaw)*x+cos(yaw)*z) < extent.y/2-0.03
    }
    return inside(a) && inside(b)
  }
}

struct RallyRecoveryBudget {
  private(set) var attempts = 0
  private var lastAttempt: TimeInterval?
  mutating func take(at now: TimeInterval) -> Bool {
    guard attempts < 3, now.isFinite, now-(lastAttempt ?? -.infinity) >= 15 else { return false }
    attempts += 1
    lastAttempt = now
    return true
  }
}

struct RacingPedals {
  private enum BrakePress { case released, braking, reversing }

  private static let standstillSpeed: Float = 0.01
  private var gasPressed = false
  private var brakePress: BrakePress = .released
  private var reverseArmed = false

  var isReversing: Bool { brakePress == .reversing }
  var brake: Float { brakePress == .braking ? 1 : 0 }
  var throttle: Float {
    switch brakePress {
    case .released: return gasPressed ? 1 : 0
    case .braking: return 0
    case .reversing: return -1
    }
  }

  mutating func setGas(pressed: Bool) {
    gasPressed = pressed
    if pressed && brakePress == .released { reverseArmed = false }
  }

  mutating func pressBrake() {
    guard brakePress == .released else { return }
    brakePress = reverseArmed ? .reversing : .braking
    reverseArmed = false
  }

  mutating func releaseBrake(cancelled: Bool = false) {
    brakePress = .released
    if cancelled || gasPressed { reverseArmed = false }
  }

  mutating func observe(speed: Float, appliedBrake: Float) {
    if speed > Self.standstillSpeed {
      reverseArmed = false
    } else if brakePress == .braking && appliedBrake > 0 {
      reverseArmed = true
    }
  }
}

private struct PlacementContactError: LocalizedError {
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
      ArRacingView.logger.notice("[Placement] 07 Jolt world ready")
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
  func setThrottle(_ throttle: Float, brake: Float, steering: Float) {
    queue.async { [world] in
      world.setThrottle(throttle, brake: brake, steering: steering)
    }
  }
  func step(_ elapsed: Double, opponents: [RaceDriverInput], completion: @escaping (Result<DBJoltVehicleState, Error>) -> Void) {
    queue.async { [world] in
      for cmd in opponents {
        world.driveOpponent(cmd.id,from:cmd.spawn,heading:cmd.heading,profile:cmd.profile,throttle:cmd.throttle,steering:cmd.steer,brake:cmd.brake)
      }
      let state = world.step(elapsed)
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

// Capture only validated byte ranges before dispatching work off the session callback.
struct RallyMeshSnapshot {
  let vertices: Data
  let vertexCount: Int
  let stride: Int
  let faces: Data
  let indexWidth: Int
  let classes: Data?
  let classStride: Int
  let classCount: Int

  init?(_ mesh: ARMeshGeometry) {
    let source = mesh.vertices
    let triangles = mesh.faces
    guard triangles.buffer.storageMode == .shared else { return nil }
    let packedSize = 3 * MemoryLayout<Float>.size
    guard source.count <= 65536, triangles.count <= 131072, source.format == .float3,
          let v = Self.copy(source, width: packedSize),
          triangles.primitiveType == .triangle, triangles.indexCountPerPrimitive == 3,
          [2,4].contains(triangles.bytesPerIndex), triangles.count > 0,
          triangles.count <= triangles.buffer.length / (3 * triangles.bytesPerIndex),
          UInt32(exactly: source.count) != nil else { return nil }
    vertices = v
    vertexCount = source.count
    stride = source.stride
    indexWidth = triangles.bytesPerIndex
    faces = Data(bytes: triangles.buffer.contents(), count: triangles.count * 3 * triangles.bytesPerIndex)
    if let c = mesh.classification, c.format == .uchar {
      classes = Self.copy(c, width: 1)
      classStride = c.stride
      classCount = c.count
    } else {
      classes = nil
      classStride = 0
      classCount = 0
    }
  }

  private static func copy(_ source: ARGeometrySource, width: Int) -> Data? {
    guard source.buffer.storageMode == .shared else { return nil }
    let length = source.buffer.length
    guard source.count > 0, source.offset >= 0, source.stride >= width,
          source.offset <= length, width <= length - source.offset,
          source.count - 1 <= (length - source.offset - width) / source.stride else { return nil }
    guard (source.count - 1) * source.stride + width <= 2_097_152 else { return nil }
    return Data(bytes: source.buffer.contents().advanced(by: source.offset),
                count: (source.count - 1) * source.stride + width)
  }

  // ARKit packs float3 into twelve bytes. Swift SIMD3<Float> occupies sixteen.
  static func packedVertex(_ bytes: UnsafeRawBufferPointer, offset: Int) -> SIMD3<Float> {
    SIMD3(bytes.loadUnaligned(fromByteOffset: offset, as: Float.self),
          bytes.loadUnaligned(fromByteOffset: offset + 4, as: Float.self),
          bytes.loadUnaligned(fromByteOffset: offset + 8, as: Float.self))
  }

  static func validFace(_ a: UInt32,_ b: UInt32,_ c: UInt32,points: [SIMD3<Float>]) -> Bool {
    guard a < points.count, b < points.count, c < points.count else { return false }
    let area = simd_length_squared(simd_cross(points[Int(b)]-points[Int(a)],points[Int(c)]-points[Int(a)]))
    return area.isFinite && area > 1e-16
  }

  func decode(transform: simd_float4x4, includeFloor: Bool = false) -> ([SIMD3<Float>], [UInt32])? {
    var points: [SIMD3<Float>] = []
    points.reserveCapacity(vertexCount)
    let valid = vertices.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) -> Bool in
      for i in 0..<vertexCount {
        let offset = i * stride
        let p = transform * SIMD4(Self.packedVertex(bytes, offset: offset), 1)
        guard p.x.isFinite, p.y.isFinite, p.z.isFinite else { return false }
        points.append([p.x,p.y,p.z])
      }
      return true
    }
    guard valid else { return nil }
    var indices: [UInt32] = []
    indices.reserveCapacity(faces.count / indexWidth)
    faces.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
      for face in 0..<(bytes.count / (3 * indexWidth)) {
        if !includeFloor, let classes, face < classCount,
           Int(classes[face * classStride]) == ARMeshClassification.floor.rawValue { continue }
        func index(_ corner: Int) -> UInt32 {
          let offset = (3 * face + corner) * indexWidth
          return indexWidth == 2 ? UInt32(bytes.loadUnaligned(fromByteOffset: offset, as: UInt16.self))
                                 : bytes.loadUnaligned(fromByteOffset: offset, as: UInt32.self)
        }
        let a = index(0), b = index(1), c = index(2)
        guard Self.validFace(a,b,c,points:points) else { continue }
        indices.append(a)
        indices.append(b)
        indices.append(c)
      }
    }
    return (points, indices)
  }
}
struct RallyCarDamage {
  private(set) var percent = 0
  private var lastHit: TimeInterval = -.infinity
  var smokeLevel: Int { min(2, percent * 3 / 100) }

  mutating func hit(at time: TimeInterval, amount: Int = 17) -> Bool {
    guard percent < 100, time - lastHit >= 0.65 else { return false }
    lastHit = time
    percent = min(100, percent + amount)
    return true
  }
}

enum SteeringInput {
  static let deadZone = sin(3.0 * .pi / 180.0)

  static func angle(_ input: Float, sensitivity: Float, inverted: Bool) -> Float {
    let scaled = input * max(0.5, min(2, sensitivity))
    return max(-1, min(1, inverted ? -scaled : scaled))
  }

  static func normalizedTilt(_ tilt: Double) -> Float {
    let magnitude = abs(tilt)
    guard magnitude > deadZone else { return 0 }
    let normalized = (magnitude - deadZone) / (sin(35.0 * .pi / 180.0) - deadZone)
    return Float(min(1, normalized)) * (tilt < 0 ? -1 : 1)
  }
}
