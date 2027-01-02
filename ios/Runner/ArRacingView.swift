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
@preconcurrency @MainActor
final class ArRacingView: NSObject, FlutterPlatformView, ARSessionDelegate {
  private final class DisplayLinkTarget: NSObject {
    weak var view: ArRacingView?

    @MainActor @objc func tick(_ link: CADisplayLink) {
      guard let view else {
        link.invalidate()
        return
      }
      view.coordinator.frame(time:link.timestamp) {
        view.frame(link)
      }
    }
  }

  private let coordinator = RallySceneCoordinator()
  private var lastBodyCount = 0
  private var world = RallyGameWorld()
  private enum PlacementPhysicsMode { case fullJolt, visualOnly }
  fileprivate static let logger = Logger(subsystem: "de.drivebot", category: "ARPlacement")
  private static let roomFiles = DispatchQueue(label:"rally.room.files",qos:.utility)
  private var pendingRoom: RRRoomArchive?
  private var matchedSince: Double?
  private var nextRoomSave = 0.0, nextArchive = 0.0, roomDeadline = 0.0
  private var savingRoom = false, roomSaved = false
  private let root = UIView()
  private let story = RallyStoryDirector()
  private let booth = RallyPhoneBooth()
  private var reuseScanOnly = false
  private lazy var grandPrix: GrandPrixWorld? = GrandPrixFeature.enabled ? try? GrandPrixWorld(vehicle:vehicleID) : nil
  private var racesAvailable:Bool {
    if GrandPrixFeature.enabled { return false }
    return RallyRecords.shared.chapter.canRace(completed:missionProgress.snapshot.totalCompleted)
  }
  private var boothAvailable:Bool {
    if GrandPrixFeature.enabled {
      return (grandPrix?.phone == true || grandPrix?.state.phase == .grandPrixFinished) && !police.arrestPending
    }
    return !story.active && !RallyRecords.shared.chapter.arrived && !missionDirector.hasActiveMission &&
    missionDirector.previewedOffer == nil && !checkpointRace.isActivelyRacing && police.stars==0 &&
    !police.arrestPending && (mode == .driving || mode == .onFoot)
  }

  @objc private func answerPhone() {
    guard boothAvailable, phase == .ready, !trackingInterrupted, !booth.answer.isHidden,
          !booth.presenting, settingsPanel.isHidden else { return }
    if let gp = grandPrix {
      guard mode == .onFoot else { portal.message("Erst aussteigen"); return }
      do {
        if gp.state.phase == .grandPrixFinished { try gp.newCup() }
        try gp.accept()
        booth.clear(coordinator)
        portal.message("Zurück zum Wagen · Strecke erkunden")
      } catch { portal.message("Spielstand konnte nicht gespeichert werden") }
      return
    }
    releaseInputs()
    portal.interrupt()
    physics.setPaused(true)
    booth.show(in:root) { [weak self] play in
      guard let self else { return }
      self.previousTime=0
      if play && self.phase == .ready && !self.trackingInterrupted {
        self.missionDirector.reset()
        self.missionVisuals.reset()
        self.missionActionButton.isHidden=true
        self.worldEventDirector.dismissActiveEvent()
        self.worldEventToast.show(nil)
        self.booth.clear(self.coordinator)
        self.portal.clear(self.coordinator)
        self.story.start()
        if self.mode == .onFoot { self.portal.message("Zum Fahrzeug zurückkehren") }
      }
      self.physics.setPaused(self.mode != .driving || self.trackingInterrupted)
    }
  }
  private let portal = RallyWorldPortal()
  private var returningAfter:TimeInterval?

  private func advancePortal(_ link:CADisplayLink) -> Bool {
    guard phase == .ready, settingsPanel.isHidden, !trackingInterrupted, !physicsFailed,
          let car=currentCar, let frame=arView.session.currentFrame, case .normal=frame.camera.trackingState,
          simd_length(car.position)<1000 else { booth.answer.isHidden=true; story.pause(); portal.interrupt(); return false }
    let taxi=grandPrix?.state.mission == .taxi || story.taxi || missionDirector.exploringTaxi
    let pos=car.position
    if link.timestamp >= pressureUntil, !ProcessInfo.processInfo.isLowPowerModeEnabled {
      portal.atlas.sample(frame,floorY:pos.y)
    }
    if mode == .driving && simd_length(arView.cameraTransform.translation)<1000 {
      portal.atlas.update(district,player:pos,camera:arView.cameraTransform.translation,taxi:taxi,now:link.timestamp)
      if missionDirector.exploringTaxi { missionDirector.routeTaxi(to:portal.atlas.target) }
    }
    if GrandPrixFeature.enabled && grandPrix == nil {
      message.text = "Grand Prix konnte nicht geladen werden"
      return false
    }
    if let gp = grandPrix {
      gp.tick(root:root,view:arView,portal:portal,district:district,coordinator:coordinator,
              car:pos,driving:mode == .driving,now:link.timestamp,
              allowed:link.timestamp>=pressureUntil && ProcessInfo.processInfo.thermalState.rawValue<2)
    }
    if boothAvailable {
      let player=avatar?.root.position(relativeTo:nil) ?? pos
      booth.update(arView,district:district,portal:portal,coordinator:coordinator,player:player,now:link.timestamp)
      if let gp = grandPrix {
        booth.answer.setTitle(gp.phone ? "  ☎ ANRUF  " : "  NEUER GRAND PRIX  ",for:.normal)
        if mode != .onFoot { booth.answer.isHidden = true }
      }
    } else { booth.answer.isHidden=true }
    portal.atlas.phone = booth.point
    if story.active {
      guard mode == .driving, !checkpointRace.isActivelyRacing, lastSpeed.isFinite else {
        story.pause(); portal.interrupt(); return false
      }
      story.tick(arView,root:root,portal:portal,district:district,coordinator:coordinator,
        car:pos,speed:lastSpeed,time:link.timestamp,drift:driftButton.frame,brake:brakeButton.frame) { name,volume,pan in
          self.play(name,volume:volume)
          self.sounds[name]?.pan=pan
        }
      guard story.finale else { portal.interrupt(); return false }
    }
    guard grandPrix?.ready ?? RallyRecords.shared.chapter.open else { portal.interrupt(); return false }
    let drive = !police.arrestPending && mode == .driving && !checkpointRace.isActivelyRacing && lastSpeed.isFinite &&
      lastSpeed>0.015 && (lastValidState?.groundedWheelCount ?? 0)>0 && world.damage.health>0
    guard portal.tick(arView,district:district,coordinator:coordinator,car:pos,now:link.timestamp,
                      epoch:stuntGeneration,driving:drive,story:grandPrix != nil || story.finale,notify:{
                        self.play("best",volume:0.6)
                        if self.story.finale { self.story.opening() }
                      }),
          let gate=portal.position, let config=arView.session.configuration,
          let map=portal.atlas.export(at:gate,points:RallyWorldPortal.score,anchors:frame.anchors) else { return false }
    portal.interrupt()
    let chapterCrossing=story.finale
    let source: String
    if let gp = grandPrix {
      do { source = try gp.payload(map) } catch { portal.message("Kurs nicht verfügbar"); return false }
      portal.digital.grandPrixEvent = { [weak self,weak gp] event in
        guard let self, let gp else { return }
        do {
          if event == "gp:impact" || event == "gp:start" {
            UIImpactFeedbackGenerator(style:.medium).impactOccurred()
          }
          try gp.event(event) { id, amount in
            _ = self.world.inventory.awardMission(id:id,amount:amount)
          }
          if gp.state.phase == .results { self.portal.digital.showStandings(gp.summary) }
        } catch { self.portal.digital.showStandings("Speichern fehlgeschlagen · Rennen erneut starten") }
      }
    } else { source = map }
    guard portal.digital.open(in:root,map:source,archiveMap:map,vehicle:car.profile,progress:missionProgress,
      inventory:world.inventory,storySpeed:chapterCrossing ? lastSpeed : nil,storyYaw:portal.exitYaw(car.yaw),
      arrival:{ [weak self] in self?.story.arrival() },buy:{ [weak self] item in
      self?.world.inventory.purchase(item) ?? false
    },credit:{ [weak self] id, amount in
      self?.world.inventory.awardMission(id:id,amount:amount) ?? false
    },confiscate:{ [weak self] in
      self?.world.inventory.confiscate()
      self?.digitalArrest=true
    },onReturn:{ [weak self] in
      guard let self else { return }
      if let gp = self.grandPrix {
        do { try gp.returned() } catch { self.portal.message("Rückkehr nicht gespeichert") }
        self.portal.clear(self.coordinator)
      }
      if self.story.finale { self.story.retry() }
      else if chapterCrossing { self.portal.clear(self.coordinator) }
      self.calibrateSteering()
      self.previousTime=0
      self.returningAfter=self.arView.session.currentFrame?.timestamp ?? 0
      self.arView.isHidden=false
      self.arView.session.run(config)
    }) else { try? grandPrix?.returned(); portal.message("Godot fehlt im Build"); return false }
    if grandPrix != nil || story.finale {
      let flash=UIView(frame:root.bounds)
      flash.isUserInteractionEnabled=false
      flash.backgroundColor = .white
      root.addSubview(flash)
      let zoom=arView.snapshotView(afterScreenUpdates:false)
      if let zoom {
        zoom.frame=root.bounds
        zoom.isUserInteractionEnabled=false
        root.insertSubview(zoom,belowSubview:flash)
      }
      flash.alpha=0
      UIView.animate(withDuration:0.18) {
        zoom?.transform=CGAffineTransform(scaleX:1.32,y:1.32)
        flash.alpha=1
      }
      UIView.animate(withDuration:0.32,delay:0.18,options:[],animations:{ flash.alpha=0; zoom?.alpha=0 }) { _ in
        flash.removeFromSuperview(); zoom?.removeFromSuperview()
      }
    }
    interrupted()
    scanGuide.resetPlacement()
    arView.session.pause()
    arView.isHidden=true
    return true
  }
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
  private let message = RallyCaption()
  private let stuntHUD = RallyStuntHUD()
  private lazy var wantedHUD=RallyWantedHUD(root:root,speed:speed)
  private var police=RallyPoliceDirector()
  private let missionProgress = RallyMissionProgressStore()
  private lazy var missionRewards = RallyMissionRewards(progress: missionProgress)
  private lazy var missionDirector = RallyMissionDirector(progress: missionProgress)
  private let worldEventDirector = RallyWorldEventDirector()
  private lazy var missionVisuals = RallyMissionVisuals(coordinator: coordinator)
  private let missionHUD = RallyMissionHUD()
  private let missionOfferView = RallyMissionOfferView()
  private let missionResultView = RallyMissionResultView()
  private let worldEventToast = RallyWorldEventToast()
  private let missionActionButton = UIButton(type: .system)
  private var lastMissionTime: TimeInterval = 0
  private var lastTreasurePing: TimeInterval = 0
  private var lastMissionStuntFrame: RallyStuntFrame?
  private var lastMissionHardImpact = false
  private var lastMissionRollover = false
  private var currentMissionVisit: RallyVisit?
  private var hadDetectedRamp = false
  private let speed = RallySpeedometer(frame:.zero)
  private let raceEvents: FlutterMethodChannel
  private lazy var drops = MainActor.assumeIsolated { RallyCashDrops() }
  private lazy var riflePickup = MainActor.assumeIsolated { RallyRiflePickup(coordinator: coordinator) }
  private var arrivalTime: Double?
  private lazy var destruction = MainActor.assumeIsolated { RallyDestruction() }
  private var smokePool: [ModelEntity] = []
  private lazy var smokeMesh = MeshResource.generateSphere(radius:1)
  private let smokeMaterials = [UIColor.darkGray,UIColor.black].map {
    UnlitMaterial(color:$0.withAlphaComponent(0.65))
  }
  private var smokeTime: TimeInterval = 0
  private var trafficSmokeTime: TimeInterval = 0
  private var trafficSmokeIndex = 0
  private var smoke: [(entity: ModelEntity, born: TimeInterval, radius: Float)] = []

  private let resetButton = UIButton(type: .system)
  private let settingsButton = UIButton(type: .system)
  private let steeringPad = UIView()
  private var walkingArrows: [UIImageView] = []
  private let steeringKnob = UIView()
  private let throttleButton = UIButton(type: .system)
  private let brakeButton = UIButton(type: .system)
  private let driftButton = UIButton(type: .system)
  private var handbrake = false
  private var driftSliding = false
  private var driftDisplay = 0
  private let stuck = RallyStuckMonitor()
  private lazy var checkpointRace = RallyRace(root: root, telemetry: speed, coordinator:coordinator)
  private var trackingGrace: DispatchWorkItem?
  private let diagnosticSession: UUID
  private var diagnosticFrameStart = 0.0
  private var gameLoop = RRGameLoop()
  private var drivingInput = SIMD3<Float>.zero
  private var diagnosticFrames = 0
  private var previousFrameStamp = 0.0
  private var longestFrame = 0.0
  private var previousCPU = rrProcessCPUSeconds()
  private var physicsRequest = 0
  private var nextMetrics = 0.0
  private var nextScanSample = 0.0
  private lazy var scanGuide = MainActor.assumeIsolated { RallyScanGuide() }
  private let sprintButton = UIButton(type:.system)
  private let staminaBar = UIProgressView(progressViewStyle:.bar)
  private var sprintHeld = false
  private var stamina = RallyStamina()
  @MainActor private lazy var directionHUD = RallyDirectionHUD(root: root)
  private var carModelCenter = SIMD3<Float>.zero
  private var carRadius: Float = 0
  private var carAnchor: AnchorEntity?
  private var vehiclePose: Entity?
  private var vehicleVisualRoot: Entity?
  private var wheels: [Entity] = []
  private var vehicleTrim: [Entity] = []
  private var trimVisible = true
  private var phase: RallyGameWorld.Phase {
    get { world.phase }
    set {
      world.phase = newValue
      if newValue != .scanning && newValue != .aiming { scanGuide.resetPlacement() }
      updateMessage()
    }
  }
  private var displayLink: CADisplayLink?
  private var previousTime: CFTimeInterval = 0
  private var trafficSelectionDue = false
  private var countdownPaused = false
  private var stuntGeneration: UInt = 1
  private var stuntEnabled: Bool {
    guard phase == .ready, mode == .driving, settingsPanel.isHidden,
          !trackingInterrupted, trackingGrace == nil, !checkpointRace.holding,
          world.damage.health > 0, let frame = arView.session.currentFrame,
          case .normal = frame.camera.trackingState else { return false }
    return true
  }
  private func invalidateStunts() {
    stuntHUD.clear()
    stuntGeneration &+= 1
    RallyRecords.shared.flush()
  }
  private var physicsStepPending = false
  private var physicsFailed = false
  private var trackingInterrupted = false
  private var pedals = RacingPedals()
  private var steering: Float = 0
  private var mode: RallyGameWorld.PlayMode {
    get { world.mode }
    set {
      if world.mode != newValue {
        stuck.cancel()
        destruction.breakTracks()
        invalidateStunts()
        RallyLog.record("Spieler " + String(describing:newValue))
      }
      world.mode = newValue
    }
  }
  private let interaction = UIButton(type: .system)
  private var avatar: RallyWalker?
  private let equipmentButton = UIButton(type: .system)
  private let alternateEntry = UIButton(type:.system)
  private let beaconButton = UIButton(type:.system)
  private var lightBar: Entity?
  private var nextFlash = 0.0
  private var weaponWheel: RallyWeaponWheel?
  private let cycleButton = UIButton(type: .system)
  private lazy var pulseEffects = MainActor.assumeIsolated { RallyPulseEffects() }
  private var walkingRight = SIMD3<Float>(1,0,0)
  private var wingModel: Entity?
  private var deployed = false
  private var nextSkid = 0.0
  private var sounds: [String: AVAudioPlayer] = [:]
  private var stripes: Entity?
  private var plume: Entity?
  private let nosLabel = UILabel()
  private let gasLabel = UILabel()
  private lazy var district = RallyDistrict(coordinator:coordinator)
  @MainActor private lazy var walkingSurface = RallyWalkingSurface(view: arView)
  private var currentCar: StreetCar?
  private var targetCar: StreetCar?
  private var nearbyCar: StreetCar?
  private var displacedDriver: RallyWalker?
  private var preparingSwitch = false
  private var displayedEntry: Int?
  private var swingID = UUID()
  private var visit: RallyVisit?
  private var walkInput = SIMD2<Float>.zero
  private var outsideDoor = SIMD3<Float>.zero
  private var transitionTime: Float = 0
  private var lastSpeed = Float.infinity
  private let controls = RallySteeringPreferences()
  private lazy var settingsPanel = MainActor.assumeIsolated {
    RallySteeringPanel(controls: controls, export: { _ in RallyDiagnosticUI.settings() }) { [weak self] in self?.toggleSettings() }
  }
  private var actorBatchPending = false
  private var lastActorBatch: TimeInterval = 0
  private var localMeshes: Set<UUID> = []
  private var meshSignatures: [UUID:Int] = [:]
  private var meshLastAttempt: [UUID:TimeInterval] = [:]
  private var meshUpdates = 0
  private var dirtyMeshes: Set<UUID> = []
  private var nextMeshSelection: TimeInterval = 0
  private var nextEdgeHint = 0.0
  private var meshRevisions: [UUID: UUID] = [:]
  private var meshWork: [UUID: DispatchWorkItem] = [:]
  private let meshQueue = DispatchQueue(label: "de.drivebot.mesh", qos: .utility)
  private var hasSceneReconstruction = false
  private var placementCandidate: SIMD3<Float>?
  private var placementPlane: ARPlaneAnchor?
  private var placementFloorY: Float?
  private lazy var floors = RallyFloorColliders(physics:physics)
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
    root.frame = frame
  }

  func startMountedSession() {
    guard root.window != nil, displayLink == nil else { return }
    root.layoutIfNeeded()
    RallyDiagnostics.shared.event("RealityKit AR layout complete",critical:true)
    requestCameraAndStart()
    startMotionSteering()
  }

  deinit {
    sounds["siren"]?.stop()
    RallyDiagnostics.shared.end(diagnosticSession)
    NotificationCenter.default.removeObserver(self)
    let stage = arView, link = displayLink
    DispatchQueue.main.async {
      RallyRecords.shared.flush()
      link?.invalidate()
      stage.session.delegate = nil
      stage.session.pause()
      for anchor in Array(stage.scene.anchors) {
        anchor.stopAllAnimations(recursive:true)
        stage.scene.removeAnchor(anchor)
      }
    }
    motion.stopDeviceMotionUpdates()
    physics.removeVehicle()
  }
  func view() -> UIView { root }

  private func requestCameraAndStart() {
    switch AVCaptureDevice.authorizationStatus(for: .video) {
    case .authorized: chooseRoom()
    case .notDetermined:
      AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
        DispatchQueue.main.async { granted ? self?.chooseRoom() : self?.showCameraDenied() }
      }
    default: showCameraDenied()
    }
  }

  private func showCameraDenied() {
    phase = .interrupted
    message.text = "Kamerazugriff in Einstellungen erlauben"
  }

  private func startSession(_ restored:ARWorldMap? = nil) {
    grandPrix?.clear(coordinator)
    if GrandPrixFeature.enabled { district.grandPrixCityOpen = false }
    booth.clear(coordinator)
    story.reset(coordinator)
    portal.clear(coordinator)
    portal.atlas=RallyRoomAtlas()
    invalidateStunts()
    guard ARWorldTrackingConfiguration.isSupported else {
      message.text = "AR World Tracking nicht unterstützt"
      return
    }
    let config = ARWorldTrackingConfiguration()
    if GrandPrixFeature.enabled {
      for option: ARConfiguration.FrameSemantics in [.sceneDepth,.personSegmentation] {
        let combined = config.frameSemantics.union(option)
        if ARWorldTrackingConfiguration.supportsFrameSemantics(combined) { config.frameSemantics = combined }
      }
    }
    config.initialWorldMap = restored
    config.worldAlignment = .gravity
    config.planeDetection = [.horizontal, .vertical]
    config.isLightEstimationEnabled = true
    config.environmentTexturing = .none
    if #available(iOS 13.4, *),
      RallyIsolation.enabled("reconstruction"), ARWorldTrackingConfiguration.supportsSceneReconstruction(.meshWithClassification)
    {
      config.sceneReconstruction = .meshWithClassification
      hasSceneReconstruction = true
      arView.environment.sceneUnderstanding.options = [.occlusion, .collision]
    }
    scanGuide.reset()
    floors.reconstruction = hasSceneReconstruction && RallyIsolation.enabled("mesh")
    arView.session.run(config, options: [.resetTracking, .removeExistingAnchors])
    phase = .scanning
    startDisplayLink()
  }

  private func updateSpeedometer(stopped: Bool = false) {
    let lastSpeed = stopped || !self.lastSpeed.isFinite ? 0 : max(0,self.lastSpeed)
    speed.showSpeed(lastSpeed,text:RallyWalking.speedText(lastSpeed),
                    damage:world.damage.percent,wings:world.inventory.wings)
  }

  private func configureHUD() {
    func style(_ button: UIButton, title: String) {
      button.setTitle(title, for: .normal)
      button.titleLabel?.font = ComicControls.lettering(16)
      button.titleLabel?.adjustsFontSizeToFitWidth = true
      button.titleLabel?.minimumScaleFactor = 0.72
      button.setPreferredSymbolConfiguration(.init(pointSize:20,weight:.heavy),forImageIn:.normal)
      button.tintColor = .white
      button.setTitleColor(.white, for: .normal)
      button.backgroundColor = ComicControls.ink.withAlphaComponent(0.94)
      ComicControls.outline(button, radius: 16, edge: .white)
      button.translatesAutoresizingMaskIntoConstraints = false
      root.addSubview(button)
    }
    message.font = ComicControls.lettering(16)
    message.textColor = .white
    message.textAlignment = .center
    message.adjustsFontSizeToFitWidth = true
    message.minimumScaleFactor = 0.75
    message.backgroundColor = ComicControls.ink.withAlphaComponent(0.96)
    ComicControls.outline(message,radius:12,edge:ComicControls.lemon)
    message.translatesAutoresizingMaskIntoConstraints = false
    root.addSubview(message)
    speed.translatesAutoresizingMaskIntoConstraints = false
    root.addSubview(speed)
    style(resetButton, title: "")
    resetButton.setImage(UIImage(systemName: "arrow.counterclockwise"), for: .normal)
    resetButton.accessibilityLabel = "Fahrzeug zurücksetzen"
    style(settingsButton, title: "")
    settingsButton.setImage(UIImage(systemName: "gearshape.fill"), for: .normal)
    settingsButton.accessibilityLabel = "Steuerung einstellen"
    root.isMultipleTouchEnabled = true
    steeringPad.isExclusiveTouch = false
    equipmentButton.isExclusiveTouch = false
    style(equipmentButton, title: "")
    equipmentButton.setImage(UIImage(systemName: "scope"), for: .normal)
    equipmentButton.accessibilityLabel = "Energieimpuls"
    equipmentButton.addTarget(self, action: #selector(firePulse), for: .touchUpInside)
    style(alternateEntry,title:"")
    alternateEntry.setImage(UIImage(systemName:"car.fill"),for:.normal)
    alternateEntry.accessibilityLabel = "Einsteigen"
    alternateEntry.addTarget(self,action:#selector(useNearbyCar),for:.touchUpInside)
    style(beaconButton,title:"")
    beaconButton.setImage(UIImage(systemName:"light.beacon.max.fill") ?? UIImage(systemName:"speaker.wave.3.fill"),for:.normal)
    beaconButton.accessibilityLabel = "Polizeisirene"
    beaconButton.addTarget(self,action:#selector(toggleSiren),for:.touchUpInside)
    style(cycleButton, title: "")
    cycleButton.setImage(UIImage(systemName: "circle.grid.cross.fill"), for: .normal)
    cycleButton.accessibilityLabel = "Ausrüstung wechseln"
    cycleButton.addTarget(self, action: #selector(cycleEquipment), for: .touchUpInside)
    equipmentButton.layer.borderColor = UIColor.systemPink.cgColor
    equipmentButton.layer.borderWidth = 2
    cycleButton.tintColor = .systemMint
    style(interaction, title: "Aussteigen")
    interaction.tintColor = .systemMint
    interaction.addTarget(self, action: #selector(interact), for: .touchUpInside)
    style(throttleButton, title: "")
    throttleButton.backgroundColor = ComicControls.mint
    ComicControls.outline(throttleButton, radius: 16, edge: ComicControls.ink)
    gasLabel.text = "GAS"
    gasLabel.textColor = ComicControls.ink
    nosLabel.numberOfLines = 2
    nosLabel.textColor = .white
    nosLabel.backgroundColor = UIColor(red:0.72,green:0.07,blue:0.40,alpha:1)
    nosLabel.layer.cornerRadius = 12
    nosLabel.layer.maskedCorners = [.layerMinXMinYCorner, .layerMinXMaxYCorner]
    nosLabel.clipsToBounds = true
    let zones = UIStackView(arrangedSubviews:[nosLabel,gasLabel])
    zones.distribution = .fillEqually
    zones.isUserInteractionEnabled = false
    zones.translatesAutoresizingMaskIntoConstraints = false
    zones.semanticContentAttribute = .forceLeftToRight
    for label in [nosLabel,gasLabel] {
      label.textAlignment = .center
      label.font = ComicControls.lettering(label === gasLabel ? 19 : 15)
      label.adjustsFontSizeToFitWidth = true
    }
    throttleButton.addSubview(zones)
    updatePedalLabel()
    style(brakeButton, title: "BREMSE")
    style(driftButton, title: "DRIFT")
    driftButton.accessibilityLabel = "Für Drift halten, für Mini-Turbo loslassen"
    driftButton.layer.borderColor = ComicControls.lemon.cgColor
    driftButton.addTarget(self, action:#selector(driftDown), for:[.touchDown,.touchDragEnter])
    driftButton.addTarget(self, action:#selector(driftUp), for:[.touchUpInside,.touchUpOutside,.touchDragExit,.touchCancel])
    brakeButton.layer.borderColor = UIColor(red:0.89,green:0.51,blue:0.41,alpha:1).cgColor
    brakeButton.layer.borderWidth = 3
    NSLayoutConstraint.activate([
      alternateEntry.centerXAnchor.constraint(equalTo:beaconButton.centerXAnchor),
      alternateEntry.centerYAnchor.constraint(equalTo:beaconButton.centerYAnchor),
      alternateEntry.widthAnchor.constraint(equalToConstant:48),
      alternateEntry.heightAnchor.constraint(equalToConstant:48),
      beaconButton.trailingAnchor.constraint(equalTo:interaction.leadingAnchor,constant:-10),
      beaconButton.centerYAnchor.constraint(equalTo:interaction.centerYAnchor),
      beaconButton.widthAnchor.constraint(equalToConstant:48),
      beaconButton.heightAnchor.constraint(equalToConstant:48),
      equipmentButton.trailingAnchor.constraint(equalTo: throttleButton.trailingAnchor),
      equipmentButton.bottomAnchor.constraint(equalTo: throttleButton.bottomAnchor),
      equipmentButton.widthAnchor.constraint(equalToConstant: 54), equipmentButton.heightAnchor.constraint(equalToConstant: 48),
      cycleButton.trailingAnchor.constraint(equalTo: equipmentButton.leadingAnchor, constant: -8),
      cycleButton.bottomAnchor.constraint(equalTo: equipmentButton.bottomAnchor),
      cycleButton.widthAnchor.constraint(equalToConstant: 48), cycleButton.heightAnchor.constraint(equalToConstant: 48),
      zones.leadingAnchor.constraint(equalTo:throttleButton.leadingAnchor),
      zones.trailingAnchor.constraint(equalTo:throttleButton.trailingAnchor),
      zones.topAnchor.constraint(equalTo:throttleButton.topAnchor),
      zones.bottomAnchor.constraint(equalTo:throttleButton.bottomAnchor)
    ])
    resetButton.addTarget(self, action: #selector(resetCar), for: .touchUpInside)
    settingsButton.addTarget(self, action: #selector(toggleSettings), for: .touchUpInside)
    throttleButton.addTarget(
      self, action: #selector(throttleDown(_:event:)), for: [.touchDown, .touchDragEnter, .touchDragInside])
    throttleButton.addTarget(
      self, action: #selector(throttleUp),
      for: [.touchUpInside, .touchUpOutside, .touchCancel, .touchDragExit])
    brakeButton.addTarget(self, action: #selector(brakeDown), for: .touchDown)
    brakeButton.addTarget(self, action: #selector(brakeUp), for: .touchUpInside)
    brakeButton.addTarget(
      self, action: #selector(brakeCancelled),
      for: [.touchUpOutside, .touchCancel, .touchDragExit])
    steeringPad.backgroundColor = ComicControls.ink.withAlphaComponent(0.82)
    ComicControls.outline(steeringPad, radius: 44, edge: ComicControls.mint)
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
    steeringKnob.backgroundColor = ComicControls.lemon
    ComicControls.outline(steeringKnob, radius: 21, edge: .white)
    steeringKnob.isUserInteractionEnabled = false
    steeringKnob.translatesAutoresizingMaskIntoConstraints = false
    steeringPad.addSubview(steeringKnob)
    let stickTouch = UILongPressGestureRecognizer(target: self, action: #selector(steer(_:)))
    stickTouch.minimumPressDuration = 0
    stickTouch.allowableMovement = .greatestFiniteMagnitude
    steeringPad.addGestureRecognizer(stickTouch)
    arView.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(place(_:))))
    root.insertSubview(scanGuide,aboveSubview:arView)
    booth.answer.translatesAutoresizingMaskIntoConstraints=false
    booth.answer.addTarget(self,action:#selector(answerPhone),for:.touchUpInside)
    root.addSubview(booth.answer)
    style(sprintButton,title:"SPRINT")
    sprintButton.titleLabel?.font = ComicControls.lettering(15)
    sprintButton.backgroundColor = UIColor(red:0.06,green:0.39,blue:0.35,alpha:0.94)
    sprintButton.addTarget(self,action:#selector(sprintDown),for:[.touchDown,.touchDragEnter])
    sprintButton.addTarget(self,action:#selector(sprintUp),for:[.touchUpInside,.touchUpOutside,.touchDragExit,.touchCancel])
    staminaBar.translatesAutoresizingMaskIntoConstraints = false
    staminaBar.trackTintColor = UIColor.black.withAlphaComponent(0.65)
    staminaBar.progressTintColor = .systemMint
    staminaBar.progress = 1
    staminaBar.accessibilityLabel = "Ausdauer"
    root.addSubview(staminaBar)
    let guide = root.safeAreaLayoutGuide
    NSLayoutConstraint.activate([
      booth.answer.centerXAnchor.constraint(equalTo:guide.centerXAnchor),
      booth.answer.bottomAnchor.constraint(equalTo:guide.bottomAnchor,constant:-14),
      booth.answer.widthAnchor.constraint(equalToConstant:162),
      booth.answer.heightAnchor.constraint(equalToConstant:48),
      scanGuide.centerXAnchor.constraint(equalTo:arView.centerXAnchor),
      scanGuide.centerYAnchor.constraint(equalTo:arView.centerYAnchor),
      scanGuide.widthAnchor.constraint(equalTo:arView.widthAnchor),
      scanGuide.heightAnchor.constraint(equalTo:arView.heightAnchor),
      sprintButton.trailingAnchor.constraint(equalTo:cycleButton.leadingAnchor,constant:-10),
      sprintButton.centerYAnchor.constraint(equalTo:equipmentButton.centerYAnchor),
      sprintButton.widthAnchor.constraint(equalToConstant:92),
      sprintButton.heightAnchor.constraint(equalToConstant:48),
      staminaBar.leadingAnchor.constraint(equalTo:sprintButton.leadingAnchor,constant:9),
      staminaBar.trailingAnchor.constraint(equalTo:sprintButton.trailingAnchor,constant:-9),
      staminaBar.bottomAnchor.constraint(equalTo:sprintButton.bottomAnchor,constant:-6),
      staminaBar.heightAnchor.constraint(equalToConstant:4),
      message.topAnchor.constraint(equalTo: guide.topAnchor, constant: 8),
      message.leadingAnchor.constraint(greaterThanOrEqualTo: guide.leadingAnchor, constant: 64),
      message.trailingAnchor.constraint(lessThanOrEqualTo: speed.leadingAnchor, constant: -12),
      message.centerXAnchor.constraint(equalTo: guide.centerXAnchor),
      message.heightAnchor.constraint(equalToConstant: 34),
      message.widthAnchor.constraint(lessThanOrEqualToConstant: 330),
      settingsButton.topAnchor.constraint(equalTo: guide.topAnchor, constant: 8),
      settingsButton.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -8),
      settingsButton.widthAnchor.constraint(equalToConstant: 44),
      settingsButton.heightAnchor.constraint(equalToConstant: 44),
      resetButton.topAnchor.constraint(equalTo: settingsButton.bottomAnchor, constant: 8),
      resetButton.trailingAnchor.constraint(equalTo: settingsButton.trailingAnchor),
      resetButton.widthAnchor.constraint(equalToConstant: 44),
      resetButton.heightAnchor.constraint(equalToConstant: 44),
      speed.topAnchor.constraint(equalTo: settingsButton.topAnchor),
      speed.trailingAnchor.constraint(equalTo: settingsButton.leadingAnchor, constant: -8),
      speed.widthAnchor.constraint(equalToConstant: 112),
      steeringPad.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: 20),
      driftButton.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: 20),
      driftButton.bottomAnchor.constraint(equalTo: guide.bottomAnchor, constant: -16),
      driftButton.widthAnchor.constraint(equalToConstant: 106),
      driftButton.heightAnchor.constraint(equalToConstant: 58),
      steeringPad.bottomAnchor.constraint(equalTo: guide.bottomAnchor, constant: -16),
      steeringPad.widthAnchor.constraint(equalToConstant: 120),
      steeringPad.heightAnchor.constraint(equalToConstant: 88),
      steeringKnob.centerXAnchor.constraint(equalTo: steeringPad.centerXAnchor),
      steeringKnob.centerYAnchor.constraint(equalTo: steeringPad.centerYAnchor),
      steeringKnob.widthAnchor.constraint(equalToConstant: 42),
      steeringKnob.heightAnchor.constraint(equalToConstant: 42),
      interaction.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -20),
      interaction.bottomAnchor.constraint(equalTo: throttleButton.topAnchor, constant: -8),
      interaction.widthAnchor.constraint(equalToConstant: 170),
      interaction.heightAnchor.constraint(equalToConstant: 44),
      throttleButton.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -20),
      throttleButton.bottomAnchor.constraint(equalTo: guide.bottomAnchor, constant: -16),
      throttleButton.widthAnchor.constraint(equalToConstant: 144),
      throttleButton.heightAnchor.constraint(equalToConstant: 58),
      brakeButton.trailingAnchor.constraint(equalTo: throttleButton.leadingAnchor, constant: -12),
      brakeButton.centerYAnchor.constraint(equalTo: throttleButton.centerYAnchor),
      brakeButton.widthAnchor.constraint(equalToConstant: 92),
      brakeButton.heightAnchor.constraint(equalToConstant: 58),
    ])
    root.addSubview(stuntHUD)
    _ = wantedHUD
    configureMissionUI()
    root.addSubview(settingsPanel)
    NSLayoutConstraint.activate([
      settingsPanel.centerXAnchor.constraint(equalTo: guide.centerXAnchor),
      settingsPanel.centerYAnchor.constraint(equalTo: guide.centerYAnchor),
      settingsPanel.widthAnchor.constraint(equalToConstant: 280)
    ])
    updateMessage()
  }

  private func configureMissionUI() {
    root.addSubview(missionHUD)
    root.addSubview(missionOfferView)
    root.addSubview(missionResultView)
    root.addSubview(worldEventToast)

    missionActionButton.isHidden = true
    missionActionButton.setTitleColor(.black, for: .normal)
    missionActionButton.titleLabel?.font = ComicControls.lettering(15)
    missionActionButton.backgroundColor = ComicControls.lemon
    ComicControls.outline(missionActionButton, radius: 15, edge: ComicControls.ink)
    missionActionButton.translatesAutoresizingMaskIntoConstraints = false
    missionActionButton.contentEdgeInsets = UIEdgeInsets(top: 10, left: 16, bottom: 10, right: 16)
    missionActionButton.addTarget(self, action: #selector(handleMissionAction), for: .touchUpInside)
    root.addSubview(missionActionButton)

    let guide = root.safeAreaLayoutGuide
    NSLayoutConstraint.activate([
      missionHUD.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: 12),
      missionHUD.topAnchor.constraint(equalTo: guide.topAnchor, constant: 58),
      missionHUD.widthAnchor.constraint(lessThanOrEqualToConstant: 236),

      missionOfferView.centerXAnchor.constraint(equalTo: guide.centerXAnchor),
      missionOfferView.centerYAnchor.constraint(equalTo: guide.centerYAnchor),
      missionOfferView.widthAnchor.constraint(lessThanOrEqualToConstant: 360),
      missionOfferView.leadingAnchor.constraint(greaterThanOrEqualTo: guide.leadingAnchor, constant: 16),
      missionOfferView.trailingAnchor.constraint(lessThanOrEqualTo: guide.trailingAnchor, constant: -16),

      missionResultView.centerXAnchor.constraint(equalTo: guide.centerXAnchor),
      missionResultView.topAnchor.constraint(equalTo: guide.topAnchor, constant: 56),
      missionResultView.widthAnchor.constraint(lessThanOrEqualToConstant: 330),

      worldEventToast.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: 12),
      worldEventToast.topAnchor.constraint(equalTo: missionHUD.bottomAnchor, constant: 8),

      missionActionButton.centerXAnchor.constraint(equalTo: guide.centerXAnchor),
      missionActionButton.bottomAnchor.constraint(equalTo: guide.bottomAnchor, constant: -24),
      missionActionButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
    ])

    missionOfferView.onAccept = { [weak self] id in
      guard let self else { return }
      let accepted = self.missionDirector.acceptOffer(
        id: id,
        initialVehicleID: self.currentCar?.id,
        currentJumpRecord: RallyRecords.shared.best["long"]?.value ?? 0,
        currentStuntTotal: Int(RallyRecords.shared.best["total"]?.value ?? 0)
      )
      self.missionDirector.resume(reason: .offerPreview)
      if accepted {
        self.applyMissionVehicleFlag()
        self.syncMissionVisuals(now: CACurrentMediaTime())
      }
      self.updateMessage()
    }
    missionOfferView.onDismiss = { [weak self] in
      self?.missionDirector.dismissOfferPreview()
      self?.missionDirector.resume(reason: .offerPreview)
      self?.updateMessage()
    }
    missionResultView.onRetry = { [weak self] in
      guard let self else { return }
      _ = self.missionDirector.retryLastMission(
        initialVehicleID: self.currentCar?.id,
        currentJumpRecord: RallyRecords.shared.best["long"]?.value ?? 0,
        currentStuntTotal: Int(RallyRecords.shared.best["total"]?.value ?? 0)
      )
      self.applyMissionVehicleFlag()
      self.syncMissionVisuals(now: CACurrentMediaTime())
    }
    missionResultView.onFreeRoam = { [weak self] in
      self?.missionDirector.dismissResult()
      self?.missionResultView.hide()
    }

    missionDirector.onMissionCompleted = { [weak self] result, rewardID in
      guard let self else { return }
      let record = self.missionRewards.payoutMission(result: result, rewardID: rewardID) { id, amount in
        self.world.inventory.awardMission(id: id, amount: amount)
      }
      if let record {
        RallyRecords.shared.awardPursuit(result.totalReward)
        self.raceEvents.invokeMethod("missionReward", arguments: record.channelPayload())
      }
      self.missionResultView.show(result)
      self.play("best", volume: 0.45)
      self.updateMessage()
    }
    missionDirector.onMissionFailed = { [weak self] result in
      self?.missionResultView.show(result)
      self?.play("crunch", volume: 0.35)
    }
    missionDirector.onMissionCleanup = { [weak self] vehicleID in
      guard let self else { return }
      if let vehicleID, let car = self.district.fleet.cars.first(where: { $0.id == vehicleID }) {
        car.isMissionVehicle = false
      }
      self.missionVisuals.clearActiveProps()
      self.currentMissionVisit = nil
      if self.checkpointRace.missionVariant != nil {
        self.checkpointRace.reset()
      }
    }
    worldEventDirector.onEventSpawned = { [weak self] event in
      self?.worldEventToast.show(event)
      self?.play("pickup", volume: 0.25)
    }
    worldEventDirector.onEventCompleted = { [weak self] event in
      guard let self else { return }
      let record = self.missionRewards.payoutWorldEvent(event: event) { id, amount in
        self.world.inventory.awardMission(id: id, amount: amount)
      }
      if let record {
        self.raceEvents.invokeMethod("missionReward", arguments: record.channelPayload())
      }
      self.worldEventToast.show(nil)
      self.play("bank", volume: 0.4)
      self.updateMessage()
    }
    worldEventDirector.onEventExpired = { [weak self] _ in
      self?.worldEventToast.show(nil)
    }
  }

  private func applyMissionVehicleFlag() {
    guard let id = missionDirector.activeMissionVehicleID,
          let car = district.fleet.cars.first(where: { $0.id == id }) else { return }
    car.isMissionVehicle = true
  }

  @MainActor @objc private func handleMissionAction() {
    guard let prompt = missionDirector.pendingActionPrompt, phase == .ready, settingsPanel.isHidden else { return }
    let playerPos = avatar?.root.position(relativeTo: nil) ?? currentCar?.position ?? .zero
    if prompt.kind == .viewOffer {
      if let offer = missionDirector.openOfferPreview(id: prompt.targetID) {
        releaseInputs()
        missionDirector.pause(reason: .offerPreview)
        missionOfferView.present(offer, seed: missionProgress.totalCompleted)
      }
      return
    }
    if prompt.kind == .enterMissionBuilding,
       let obj = missionDirector.activeMission?.currentObjective,
       let bIndex = obj.buildingIndex,
       let avatar,
       let route = district.missionVisit(bIndex, from: avatar.root.position(relativeTo: nil), now: CACurrentMediaTime()) {
      releaseInputs()
      visit = route
      currentMissionVisit = route
      mode = .visiting
      updateMessage()
      return
    }
    if missionDirector.performAction(prompt.kind, at: playerPos, playTime: lastMissionTime) {
      play("pickup", volume: 0.35)
      if let pursuit = missionDirector.consumePursuitRequest() {
        police.triggerMissionPursuit(stars: pursuit.stars, at: pursuit.origin)
      }
      syncMissionVisuals(now: lastMissionTime)
    }
  }

  private func detectSlopeSamples(floorY: Float) -> [RallySlopeSample] {
    guard let frame = arView.session.currentFrame, floorY.isFinite else { return [] }
    var samples: [RallySlopeSample] = []
    var inspected = 0
    for anchor in frame.anchors {
      guard inspected < 16, let plane = anchor as? ARPlaneAnchor else { continue }
      inspected += 1
      let p = plane.transform.columns.3
      let y = p.y
      let area = plane.extent.x * plane.extent.z
      guard y.isFinite, area.isFinite, area >= 0.008 else { continue }
      let up = plane.transform.columns.1
      let normal = SIMD3<Float>(up.x, up.y, up.z)
      guard simd_length(normal).isFinite, simd_length(normal) > 0.01 else { continue }
      let normalized = simd_normalize(normal)
      let elevation = y - floorY
      // Consider tilted/elevated planar surfaces (0.025...0.16 m above floor) as candidate ramps.
      guard elevation >= 0.025 && elevation <= 0.16 else { continue }
      let isTilted = normalized.y < 0.99 && normalized.y > 0.78
      guard isTilted else { continue }
      let pos = SIMD3<Float>(p.x, y, p.z)
      samples.append(RallySlopeSample(
        position: pos,
        normal: normalized,
        area: area,
        verifiedApproach: true,
        verifiedLanding: true
      ))
      if samples.count >= 4 { break }
    }
    return samples
  }

  private func buildEnvironmentProfile(playerPos: SIMD3<Float>) -> RallyEnvironmentProfile {
    let floorY = placementFloorY ?? district.missionFloorY
    var systems: RallyMissionRequiredSystem = [.floorMap, .onFoot]
    let buildings = district.missionBuildings
    if !buildings.isEmpty { systems.insert(.buildings) }
    if district.fleet.cars.contains(where: { $0.model != nil && $0.control != .player }) {
      systems.insert(.traffic)
    }
    if RallyIsolation.enabled("race") { systems.insert(.race) }
    if police.isPursuitSystemAvailable { systems.insert(.police) }
    systems.insert(.stunts)
    let profile = RallyMissionPlacement.analyzeEnvironment(
      origin: playerPos,
      floorY: floorY,
      map: district.map,
      obstacles: district.missionObstacles,
      blockedCellCount: district.blockedCellCount,
      buildings: buildings,
      slopeSamples: detectSlopeSamples(floorY: floorY),
      availableSystems: systems
    )
    if let ramp = profile.ramp, !hadDetectedRamp {
      hadDetectedRamp = true
      missionDirector.notifyNewRampDetected(ramp)
    } else if profile.ramp == nil {
      hadDetectedRamp = false
    }
    return profile
  }

  private func syncMissionVisuals(now: TimeInterval) {
    guard phase == .ready else { return }
    missionVisuals.syncOffers(missionDirector.hasActiveMission ? [] : missionDirector.offers, in: arView)
    guard let mission = missionDirector.activeMission, missionDirector.hasActiveMission else {
      missionVisuals.clearActiveProps()
      return
    }
    let giverColor = RallyMissionGiver.giver(for: mission.definition.giverID).uiColor
    let target = missionDirector.activeTargetPoint
    missionVisuals.showWaypoint(at: target, color: giverColor, in: arView)

    switch mission.definition.kind {
    case .expressDelivery:
      if mission.carryingItemName != nil {
        missionVisuals.showParcel(at: nil, attachedTo: currentCar?.pose, in: arView)
      } else {
        missionVisuals.showParcel(at: target, attachedTo: nil, in: arView)
      }
    case .cashTransport:
      if mission.carryingItemName != nil {
        let holder: Entity? = (mode == .onFoot ? avatar?.handAnchor : currentCar?.pose)
        missionVisuals.showBriefcase(attachedTo: holder)
      } else {
        missionVisuals.showBriefcase(attachedTo: nil)
      }
    case .taxiRide, .getawayDriver:
      missionVisuals.showNPC(at: mission.passengerBoarded ? nil : target, heading: 0, in: arView)
    case .treasureHunt:
      missionVisuals.showTreasure(at: target, color: giverColor, in: arView)
    case .roadsideAssistance:
      missionVisuals.showBreakdownHazard(at: target, in: arView)
      missionVisuals.showNPC(at: target.map { $0 + [0.032, 0, 0] }, heading: -.pi / 2, in: arView)
    case .precisionDriving:
      missionVisuals.showPrecisionLayout(mission.precisionLayout, color: giverColor, in: arView)
    default:
      break
    }
    missionVisuals.animate(time: now, treasurePulse: missionDirector.treasureGlowIntensity)
  }

  private func updateMessage() {
    switch phase {
    case .scanning, .aiming: message.text = scanGuide.hint
    case .placing: message.text = "Auto wird platziert …"
    case .building: message.text = "Fahrzeug wird erstellt …"
    case .ready: message.text = ""
    case .interrupted: message.text = "Tracking eingeschränkt – Fahrt pausiert"
    }
    if phase != .ready || !settingsPanel.isHidden { booth.answer.isHidden=true }
    if (phase != .scanning && phase != .aiming) || !settingsPanel.isHidden {
      scanGuide.resetPlacement()
      placementCandidate = nil
      placementPlane = nil
    }
    message.isHidden = phase == .ready || !settingsPanel.isHidden
    speed.isHidden = phase != .ready
    let playing = phase == .ready && placementPhysicsMode == .fullJolt && settingsPanel.isHidden
    if !playing || mode != .onFoot { weaponWheel?.removeFromSuperview(); weaponWheel = nil }
    beaconButton.isHidden = !playing || mode != .driving || !world.inventory.collected.contains(.siren)
    refreshSiren(active:!beaconButton.isHidden && world.inventory.sirenActive && !trackingInterrupted)
    throttleButton.isHidden = !playing || mode != .driving
    throttleButton.isEnabled = world.damage.health > 0
    throttleButton.alpha = throttleButton.isEnabled ? 1 : 0.35
    brakeButton.isHidden = throttleButton.isHidden
    driftButton.isHidden = throttleButton.isHidden
    if driftButton.isHidden { driftUp() }
    steeringPad.isHidden = !playing || mode != .onFoot
    sprintButton.isHidden = steeringPad.isHidden
    staminaBar.isHidden = steeringPad.isHidden
    if sprintButton.isHidden { sprintHeld = false }
    let sword = world.inventory.held == .sword
    let rocket = world.inventory.held == .rocket
    equipmentButton.isHidden = !playing || mode != .onFoot || (!sword && !rocket && world.inventory.held != .blaster)
    if !equipmentButton.isHidden, let held = world.inventory.held, equipmentButton.tag != held.rawValue {
      equipmentButton.setImage(RallyWeaponWheel.icon(held),for:.normal)
      equipmentButton.tag = held.rawValue
    }
    equipmentButton.accessibilityLabel = rocket ? "Rakete abfeuern" : sword ? "Schlagen" : "Energieimpuls"
    cycleButton.isHidden = !playing || mode != .onFoot || world.inventory.weapons.count < 2
    updatePedalLabel()
    let shop = avatar.flatMap { district.entry(at: $0.root.position(relativeTo: nil)) }
    let canReturnToCar = mode == .onFoot && nearDoor
    nearbyCar = mode == .onFoot ? avatar.flatMap { district.fleet.nearby($0.root.position(relativeTo: nil)) } : nil
    let canUseShop = mode == .onFoot && shop != nil
    alternateEntry.isHidden = !playing || !canUseShop || (!canReturnToCar && nearbyCar == nil)
    displayedEntry = canUseShop ? shop : nil
    district.highlight(displayedEntry)
    interaction.isHidden = !playing || !(mode == .driving || canReturnToCar || canUseShop || nearbyCar != nil)
    interaction.isEnabled = mode == .onFoot || lastSpeed <= 0.01
    interaction.alpha = interaction.isEnabled ? 1 : 0.45
    for arrow in walkingArrows { arrow.isHidden = mode != .onFoot }
    steeringPad.accessibilityLabel = "Gehen"
    var shopTitle = "Betreten"
    if let shop, let item = district.reward(shop), !world.inventory.collected.contains(item) {
      shopTitle = (item == .siren ? "Sirene" : item == .motorcycle ? "Motorrad" : "Kaufen") + " $" + String(item.price)
    }
    let actionIcon = mode == .driving ? "figure.walk" : canUseShop ? "bag.fill" : "car.fill"
    interaction.setImage(UIImage(systemName:actionIcon),for:.normal)
    let enterTitle = nearbyCar == nil ? "Einsteigen" : nearbyCar?.isBike == true ? "Aufsteigen" : "Auto nehmen"
    let actionTitle = mode == .driving ? "Aussteigen" : canUseShop ? shopTitle : enterTitle
    interaction.setTitle("  " + actionTitle,for:.normal)
    alternateEntry.accessibilityLabel = enterTitle

    if mode != .driving {
      speed.showInventory(cash:world.inventory.cash,item:world.inventory.held?.title ?? "Zu Fuß")
    } else if phase == .ready {
      updateSpeedometer()
    }
    resetButton.isHidden = phase != .ready && !physicsFailed
  }

  @MainActor @objc private func place(_ gesture: UITapGestureRecognizer) {
    Self.logger.notice("[Placement] 01 tap received")
    guard pendingRoom == nil else { return }
    guard phase == .aiming, let candidate = placementCandidate,
      settingsPanel.isHidden, let frame = arView.session.currentFrame,
      case .normal = frame.camera.trackingState,
      let (fresh, surface) = scanGuide.sample(arView,free:district.permits),
      simd_distance(candidate,fresh) < 0.045, surface.identifier == placementPlane?.identifier,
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
    scanGuide.resetPlacement()
    Self.logger.notice("[Placement] 03 placement locked")
    // Both operations are queued in order on the same Jolt world.
    floors.installSupport(plane)
    installCar(at: fresh, generation: placementGeneration)
  }

  @MainActor private func installCar(at p: SIMD3<Float>, generation: Int) {
    guard carAnchor == nil, phase == .placing else { return }
    phase = .building
    let profile = ["sport", "offroad", "sedan", "pickup", "convertible"].contains(vehicleID) ? vehicleID : "compact"
    placementFloorY = p.y
    Self.logger.notice("[Placement] 04 vehicle configuration found")

    placementStage("Fahrzeugmodell laden")
    let vehicle = RallyVehicleVisual.build(profile: profile)
    let visualRoot = vehicle.root
    let builtWheels = vehicle.wheels
    let bounds = visualRoot.visualBounds(relativeTo: visualRoot)
    let modelLength = bounds.extents.z
    guard simd_length(bounds.center).isFinite, simd_length(bounds.extents).isFinite,
          modelLength.isFinite, modelLength > 0.00001, builtWheels.count == 4 else {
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
    pose.orientation = simd_quatf(angle:.pi,axis:[0,1,0])
    pose.addChild(visualRoot)
    anchor.addChild(pose)
    let sun = DirectionalLight()
    sun.name = "coastal.sun"
    sun.light.color = UIColor(red: 1, green: 0.94, blue: 0.84, alpha: 1)
    sun.light.intensity = Self.coastalIntensity(arView.session.currentFrame?.lightEstimate?.ambientIntensity)
    sun.look(at: .zero, from: [-0.48,1,0.52], relativeTo: nil)
    sun.shadow = DirectionalLightComponent.Shadow(maximumDistance: 2.8, depthBias: 0.7)
    sun.isEnabled = CACurrentMediaTime() >= pressureUntil && !ProcessInfo.processInfo.isLowPowerModeEnabled
    anchor.addChild(sun)
    coastalSun = sun
    coordinator.mount(anchor,in:arView)
    carAnchor = anchor
    if !UIAccessibility.isReduceMotionEnabled { arrivalTime = CACurrentMediaTime() }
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
      phase = .ready
      UserDefaults.standard.removeObject(forKey:"DriveBot.placementStage")
      Self.logger.notice("[Placement] visual-only ready (Jolt intentionally skipped)")
      return
    }
    placementStage("Jolt-Fahrzeug und erster Bodenkontakt")
    physics.prepareVehicle(at: p, heading: .pi, profile: profile, completion:coordinator.delivery("place") {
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
        guard RallyRenderSystem.apply(state, wheels:self.wheels, chassisTransform: transform, pose: pose,
                                    visualRoot: visualRoot) else {
          self.stopAfterPhysicsFailure(PhysicsFailure.invalidDecodedState(state))
          return
        }
        self.lastSuccessfulOperation = state.operation
        Self.logger.notice("[Placement] 09 initial transform applied")
        self.physics.setPaused(self.trackingInterrupted)
        self.physicsFailed = false
        self.phase = self.trackingInterrupted ? .interrupted : .ready
        Self.logger.notice("[Placement] 10 driving started")
      }
    })
  }

  private func showPlacementFailure(_ text: String) {
    if let currentCar { district.fleet.cars.removeAll { $0 === currentCar } }
    currentCar = nil
    supportTrail.reset(); groundedPose = nil; pendingFloorRetry = nil; floorAttempts = 0; floorRecoveries = 0
    safeSupport = nil; lastValidState = nil; recoveryBudget = RallyRecoveryBudget(); recovering = false
    awaitingFirstStep = false
    UserDefaults.standard.removeObject(forKey:"DriveBot.placementStage")
    Self.logger.error("Placement rejected: \(text, privacy: .public)")
    physics.removeVehicle()
    coordinator.remove(carAnchor)
    carAnchor = nil
    vehiclePose = nil
    vehicleVisualRoot = nil
    placementFloorY = nil
    wheels.removeAll()
    vehicleTrim.removeAll()
    phase = .scanning
    message.text = "Bitte eine andere freie Stelle wählen"
    message.isHidden = false
    nextScanSample = CACurrentMediaTime()+1.2
  }

  @objc private func resetCar() {
    grandPrix?.clear(coordinator)
    if GrandPrixFeature.enabled { district.grandPrixCityOpen = false }
    booth.clear(coordinator)
    story.reset(coordinator)
    portal.clear(coordinator)
    missionDirector.reset()
    worldEventDirector.reset()
    missionVisuals.reset()
    missionHUD.update(nil)
    missionOfferView.dismiss()
    missionResultView.hide()
    worldEventToast.show(nil)
    missionActionButton.isHidden = true
    currentMissionVisit = nil
    hadDetectedRamp = false
    wantedHUD.reset()
    for unit in police.units { police.retire(unit,physics) }
    police=RallyPoliceDirector()
    invalidateStunts()
    refreshSiren(active:false)
    coordinator.invalidate()
    placementGeneration += 1
    actorBatchPending = false
    trackingGrace?.cancel()
    trackingGrace = nil
    for id in meshSignatures.keys { physics.removeStaticMesh(id) }
    meshSignatures.removeAll()
    meshRevisions.removeAll()
    localMeshes.removeAll()
    dirtyMeshes.removeAll()
    meshLastAttempt.removeAll()
    lastBodyCount = 0
    // Keep occupied worker slots until their old revisions drain.

    supportTrail.reset(); groundedPose = nil; pendingFloorRetry = nil; floorAttempts = 0; floorRecoveries = 0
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
    world.damage = RallyCarDamage()
    smoke.forEach { $0.entity.removeFromParent() }
    smoke.removeAll()
    for id in district.colliderIDs { physics.removeStaticMesh(id) }
    checkpointRace.reset()
    for id in checkpointRace.drainRemoved() { physics.removeStaticMesh(id) }
    destruction.reset()
    let existingCity = district.archiveLayout()
    district.reset()
    district.restoreLayout(existingCity)
    targetCar = nil
    currentCar = nil
    nearbyCar = nil
    displacedDriver?.stop()
    coordinator.remove(displacedDriver?.root)
    displacedDriver = nil
    preparingSwitch = false
    world.inventory = RallyInventory.starter()
    stamina = RallyStamina()
    staminaBar.progress = 1
    staminaBar.progressTintColor = .systemMint
    sprintButton.setTitle("SPRINT",for:.normal)
    drops.reset()
    riflePickup.reset()
    memoryGuard = RallyMemoryGuard()
    pressureUntil = 0
    district.pressureUntil = 0
    if hasSceneReconstruction {
      arView.environment.sceneUnderstanding.options = [.occlusion, .collision]
    }
    arrivalTime = nil
    avatar?.stop()
    coordinator.remove(avatar?.root)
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
    coordinator.remove(carAnchor)
    carAnchor = nil
    vehiclePose = nil
    vehicleVisualRoot = nil
    placementFloorY = nil
    wheels.removeAll()
    vehicleTrim.removeAll()
    phase = .scanning
  }
  var hasActiveDisplayLink: Bool { displayLink?.isPaused == false }
  var hasMotionLoop: Bool { motion.isDeviceMotionActive }
  var hasTrackingTimer: Bool { trackingGrace != nil }
  // ARKit reports neutral indoor light near 1,000 lumens. Limit the fill in
  // dark rooms and avoid washing out plaster under a bright window.
  static func coastalIntensity(_ ambient: CGFloat?) -> Float {
    guard let ambient, ambient.isFinite, ambient > 0 else { return 900 }
    return Float(min(1250, max(360, ambient * 0.9)))
  }

  private weak var coastalSun: DirectionalLight?
  private var pressureUntil: TimeInterval = 0
  private var memoryGuard = RallyMemoryGuard()

  private var pressurePending = false
  @MainActor func memoryWarning() { grandPrix?.suspend(); story.trim(); pressurePending = true }
  @MainActor private func reduceQuality(at now: Double, memoryWarning: Bool = false) {
    coastalSun?.isEnabled = false
    let first = now >= pressureUntil
    if memoryWarning { memoryGuard.recordMemoryWarning(now: now) }
    pressureUntil = max(pressureUntil, now + 45)
    district.pressureUntil = pressureUntil
    district.freezeCityGrowth = !memoryGuard.allowCityGrowth
    if hasSceneReconstruction && !memoryGuard.allowOcclusion {
      arView.environment.sceneUnderstanding.options = [.collision]
    }
    checkpointRace.reduceResources(until:pressureUntil)
    missionVisuals.reduceResources()
    guard first || memoryWarning else { return }
    previousTime = 0
    smokePool.removeAll()
    destruction.reset()
    police.models.trim()
    district.releaseUnusedResources()
    let protected = [currentCar,targetCar,nearbyCar].compactMap { $0 }
    for id in district.fleet.trimDistant(from:arView.cameraTransform.translation,keeping:protected) {
      physics.removeStaticMesh(id)
    }
    smoke.forEach { $0.entity.removeFromParent() }
    smoke.removeAll()
    district.updateScenery(camera: arView.cameraTransform.translation, time: now)
  }

  @objc private func toggleSettings() {
    invalidateStunts()
    releaseInputs()
    settingsPanel.isHidden.toggle()
    if settingsPanel.isHidden { missionDirector.resume(reason: .settingsMenu) }
    else { missionDirector.pause(reason: .settingsMenu) }
    RallyLog.record(settingsPanel.isHidden ? "Spiel fortgesetzt" : "Pause Einstellungen")
    root.bringSubviewToFront(settingsPanel)
    updateMessage()
    calibrateSteering()
  }
  private func startMotionSteering() {
    guard motion.isDeviceMotionAvailable else { return }
    motion.deviceMotionUpdateInterval = 1.0 / 60.0
    motion.startDeviceMotionUpdates(to: .main) { [weak self] sample, _ in
      guard let self, let sample else { return }
      if self.portal.digital.active { self.portal.digital.steer(sample.gravity); return }
      guard self.phase == .ready, self.settingsPanel.isHidden, self.mode == .driving else { return }
      let rawTilt = self.landscapeTilt(gravity: sample.gravity)
      if self.neutralTilt == nil { self.neutralTilt = rawTilt }
      let target = SteeringInput.normalizedTilt(rawTilt - (self.neutralTilt ?? rawTilt))
      self.steering += (target - self.steering) * 0.28
      self.sendInput()
    }
  }
  private func updatePedalLabel() {
    let percent = Int(ceil(world.inventory.remaining*10))
    nosLabel.isHidden = percent <= 0
    nosLabel.text = "NOS\n\(percent)%"
    throttleButton.accessibilityLabel = percent > 0 ? "Links Gas mit NOS, rechts Gas" : "Gas"
    throttleButton.accessibilityValue = percent > 0 ? "\(percent) Prozent NOS" : nil
  }

  @MainActor @objc private func throttleDown(_ button: UIButton, event: UIEvent) {
    guard phase == .ready, mode == .driving, settingsPanel.isHidden else { return }
    let touch = event.touches(for:button)?.first
    let x = touch?.location(in:button).x ?? button.bounds.width
    let wasReverse = pedals.showsReverse
    pedals.setGas(pressed:true, nos:x < button.bounds.midX)
    if wasReverse != pedals.showsReverse { updateBrakeButton() }
    setPedalBoost(pedals.requestsNOS && world.inventory.remaining > 0)
    sendInput()
  }

  @MainActor @objc private func throttleUp() {
    pedals.setGas(pressed:false)
    setPedalBoost(false)
    sendInput()
  }

  @MainActor @objc private func brakeDown() {
    guard phase == .ready, mode == .driving, settingsPanel.isHidden else { return }
    pedals.pressBrake()
    setPedalBoost(pedals.requestsNOS && world.inventory.remaining > 0)
    updateBrakeButton()
    sendInput()
  }

  @MainActor @objc private func brakeUp() {
    pedals.releaseBrake()
    setPedalBoost(pedals.requestsNOS && world.inventory.remaining > 0)
    updateBrakeButton()
    sendInput()
  }

  @MainActor @objc private func brakeCancelled() {
    pedals.releaseBrake(cancelled: true)
    setPedalBoost(pedals.requestsNOS && world.inventory.remaining > 0)
    updateBrakeButton()
    sendInput()
  }

  @objc private func driftDown() {
    guard mode == .driving, phase == .ready, !trackingInterrupted, !recovering,
          !checkpointRace.holding, settingsPanel.isHidden else { return }
    handbrake = true
    driftButton.backgroundColor = .systemPink
  }

  @objc private func driftUp() {
    handbrake = false
    driftSliding = false
    destruction.stopArcs()
    driftButton.backgroundColor = ComicControls.ink.withAlphaComponent(0.94)
  }

  private func updateBrakeButton() {
    let reversing = pedals.showsReverse
    brakeButton.setTitle(reversing ? "REVERSE" : "BREMSE", for: .normal)
    brakeButton.accessibilityLabel = reversing ? "Rückwärtsfahren" : "Bremse"
    brakeButton.backgroundColor = reversing
      ? UIColor(red: 0.76, green: 0.07, blue: 0.11, alpha: 1)
      : ComicControls.ink.withAlphaComponent(0.94)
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
    drivingInput = [pedals.throttle,pedals.brake,requestedAngle]

  }
  private func calibrateSteering() { neutralTilt = nil }
  private func landscapeTilt(gravity: CMAcceleration) -> Double {
    SteeringInput.landscape(gravity,orientation:root.window?.windowScene?.interfaceOrientation)
  }
  @objc private func sprintDown() { sprintHeld = mode == .onFoot && settingsPanel.isHidden }
  @objc private func sprintUp() { sprintHeld = false }

  private func releaseInputs() {
    driftUp()
    stuck.cancel()
    destruction.breakTracks()
    sprintHeld = false
    if world.inventory.boosting { world.inventory.stopBoost(); physics.boost(false); plume?.isEnabled = false }
    pedals = RacingPedals()
    updateBrakeButton()
    steering = 0
    walkInput = .zero
    steeringKnob.transform = .identity
    sendInput()
  }
  @objc private func interrupted() {
    portal.interrupt()
    story.pause()
    nextArchive = 0
    nextRoomSave = 0
    checkpointRoom(CACurrentMediaTime())
    wantedHUD.audio.silence()
    invalidateStunts()
    destruction.reset()
    gameLoop = RRGameLoop()
    diagnosticFrameStart = 0; previousFrameStamp = 0; diagnosticFrames = 0; longestFrame = 0; previousCPU = rrProcessCPUSeconds()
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
    missionDirector.handleTrackingInterrupted()
    releaseInputs()
    physics.setPaused(true)
    previousTime = 0
    if phase != .building { phase = .interrupted }
  }

  private var door: SIMD3<Float>? {
    vehiclePose?.convert(position: currentCar?.door ?? [-0.017, 0, 0.008], to: nil)
  }
  private var nearDoor: Bool {
    guard let avatar, let currentCar else { return false }
    return currentCar.accessible(from:avatar.root.position(relativeTo:nil))
  }

  @MainActor @objc private func cycleEquipment() {
    guard mode == .onFoot, settingsPanel.isHidden, weaponWheel == nil else { return }
    walkInput = .zero
    sprintHeld = false
    let wheel = RallyWeaponWheel(frame:root.bounds)
    wheel.present(world.inventory) { [weak self] item in
      guard let self else { return }
      self.weaponWheel?.removeFromSuperview()
      self.weaponWheel = nil
      guard let item, let avatar = self.avatar, self.mode == .onFoot else { return }
      self.world.inventory.select(item)
      self.equip(avatar)
      self.updateMessage()
    }
    root.addSubview(wheel)
    weaponWheel = wheel
  }

  @objc private func toggleSiren() {
    world.inventory.toggleSiren()
    updateMessage()
  }

  private func refreshSiren(active:Bool) {
    beaconButton.backgroundColor = active ? .systemBlue : UIColor.black.withAlphaComponent(0.75)
    beaconButton.accessibilityValue = active ? "An" : "Aus"
    guard active, let car = currentCar else {
      sounds["siren"]?.stop()
      lightBar?.removeFromParent()
      lightBar = nil
      district.fleet.priorityLane = nil
      return
    }
    if lightBar?.parent !== car.pose {
      lightBar?.removeFromParent()
      let bar = RallyVehicleVisual.lightBar()
      let top = car.visual.root.visualBounds(relativeTo:car.pose).max.y
      bar.position = car.isBike ? [0,0.008,0.008] : [0,top.isFinite ? top+0.001 : 0.014,0]
      car.pose.addChild(bar)
      lightBar = bar
    }
    if sounds["siren"]?.isPlaying != true { play("siren",loops:-1,volume:0.37) }
  }

  private func play(_ name: String, loops:Int = 0, volume:Float = 1) {
    if sounds[name] == nil, let url = Bundle.main.url(forResource: name, withExtension: "wav", subdirectory: "RallyAssets") {
      sounds[name] = try? AVAudioPlayer(contentsOf: url)
    }
    sounds[name]?.numberOfLoops = loops
    sounds[name]?.volume = volume
    sounds[name]?.currentTime = 0
    sounds[name]?.play()
  }

  @MainActor private func refreshBoostVisuals() {
    guard let pose = vehiclePose else { return }
    if world.inventory.remaining <= 0 {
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
    plume?.isEnabled = world.inventory.boosting
  }

  @MainActor @objc private func firePulse() {
    guard mode == .onFoot, (world.inventory.held == .sword || world.inventory.held == .blaster || world.inventory.held == .rocket), phase == .ready, settingsPanel.isHidden,
          let avatar, let prop = avatar.root.findEntity(named: "held item"),
          let stage = carAnchor, pulseEffects.acceptShot(at: CACurrentMediaTime()) else { return }
    let emitter = prop.findEntity(named: "Silhouette") ?? prop
    let muzzle = emitter.visualBounds(relativeTo: prop)
    let origin = prop.convert(position: [muzzle.center.x, muzzle.center.y, muzzle.max.z], to: nil)
    let facing = avatar.root.transformMatrix(relativeTo: nil).columns.2
    guard let heading = RallyPulseEffects.heading([facing.x,facing.y,facing.z]),
          [origin.x,origin.y,origin.z].allSatisfy({ $0.isFinite }) else { return }
    let sword = world.inventory.held == .sword
    if !sword { police.offence(Int(RRShot),at:avatar.root.position(relativeTo:nil)) }
    let start = sword ? avatar.root.position(relativeTo:nil)+[0,0.009,0] : origin
    let range: Float = sword ? 0.032 : 2
    let query = ARRaycastQuery(origin:start,direction:heading,allowing:.existingPlaneGeometry,alignment:.vertical)
    let limit = arView.session.raycast(query).first.map { hit -> Float in
      let p = hit.worldTransform.columns.3
      return min(range,simd_distance(start,[p.x,p.y,p.z]))
    } ?? range
    let (target,distance) = district.rocketTarget(origin:start,direction:heading,range:limit)
    let npc = district.fleet.target(from:start,heading:heading,range:distance,police:police.units.map { $0.car })
    let travel = npc?.1 ?? distance
    if world.inventory.held == .rocket {
      destruction.launch(from:start,to:start+heading*travel,target:npc == nil ? target : nil,stage:stage)
      return
    }
    if sword {
      let rest = Transform(scale:prop.scale,rotation:simd_quatf(angle:0,axis:[1,0,0]),translation:.zero)
      var sweep = rest
      sweep.rotation = simd_quatf(angle:-1.3,axis:[1,0,0])
      prop.move(to:sweep,relativeTo:prop.parent,duration:0.09)
      let token = coordinator.generation
      let action = UUID()
      swingID = action
      DispatchQueue.main.asyncAfter(deadline:.now()+0.09) { [weak self,weak prop] in
        self?.coordinator.submit("swing",generation:token) { [weak self,weak prop] in
          guard let self, self.swingID == action, let prop, let avatar = self.avatar,
                prop.parent === avatar.handAnchor, prop.scene != nil else { return }
          prop.move(to:rest,relativeTo:avatar.handAnchor,duration:0.12)
        }
      }
    }
    play("pulse")
    pulseEffects.emit(from:start,heading:heading,stage:stage,session:arView.session,range:travel)
    if let (car,_) = npc {
      strike(car,damage:sword ? 50 : 34,stage:stage)
    }
  }

  @MainActor private func strike(_ car: StreetCar, damage: Int, stage: Entity) {
    guard car.canBeHit, car.damage.hit(at:CACurrentMediaTime(),amount:damage,cooldown:damage == 100 ? 0 : 0.09) else { return }
    if car.damage.health > 0 {
      car.visual.showDamage(car.damage,profile:car.profile)
      return
    }
    let p = car.position
    if let unit=police.units.first(where:{ $0.car === car }) {
      guard !unit.destroyed else { return }
      unit.destroyed=true
      police.offence(Int(RRDestroyed),at:p)
      police.retire(unit,physics)
      if damage<100 { destruction.explode(at:p,stage:stage,view:arView) }
      return
    }
    district.fleet.destroy(car)
    physics.removeStaticMesh(car.id)
    if nearbyCar === car { nearbyCar = nil }
    if damage < 100 { destruction.explode(at:p,stage:stage,view:arView) }
    drops.scatter(at:[p.x,car.floorY,p.z],stage:stage)
    updateMessage()
  }

  @MainActor private func setPedalBoost(_ enabled: Bool) {
    guard enabled != world.inventory.boosting else { return }
    if enabled {
      world.inventory.boosting = true
      play("boost")
    } else {
      world.inventory.stopBoost()
    }
    refreshBoostVisuals()
    physics.boost(enabled)
  }

  @MainActor private func equip(_ walker: RallyWalker) {
    coordinator.remove(walker.root.findEntity(named:"held item"))
    if let held = world.inventory.held, let model = held.model() {
      model.name = "held item"
      model.position = .zero
      walker.handAnchor.addChild(model)
    }
  }

  @MainActor @objc private func interact() { performInteraction(preferCar:false) }
  @objc private func useNearbyCar() { performInteraction(preferCar:true) }

  @MainActor private func performInteraction(preferCar:Bool) {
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
      for offset:SIMD3<Float> in [[-0.023,0,0.008],[-0.023,0,-0.002],[-0.023,0,0.018],[0.024,0,0],[0,0,-0.037],[0,0,0.037]] {
        let side = pose.position(relativeTo:nil) + simd_quatf(angle:currentCar?.yaw ?? 0,axis:[0,1,0]).act(offset)
        guard let spot = walkingSurface.position([side.x, y, side.z], from: start,
          vehiclePose: pose, hasSceneReconstruction: hasSceneReconstruction), district.permits(spot) else { continue }
        releaseInputs()
        physics.setPaused(true)
        let walker = RallyWalker()
        coordinator.record("walker.add",walker.root)
        anchor.addChild(walker.root)
        outsideDoor = spot
        walker.root.setPosition(door, relativeTo: nil)
        equip(walker)
        avatar = walker
        currentCar?.visual.root.findEntity(named:"rider")?.isEnabled = false
        district.fleet.selectPhysics(around:[],pressured:false)
        physics.releaseTraffic()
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
        if !preferCar, let shop = district.entry(at: position),
           let route = district.visit(shop, from: position, now: CACurrentMediaTime()) {
          if let item = district.reward(shop), !world.inventory.collected.contains(item),
             world.inventory.cash < item.price {
            message.text = item.title + " · Es fehlen $" + String(item.price-world.inventory.cash)
            message.isHidden = false
            return
          }
          releaseInputs()
          visit = route
          mode = .visiting
          updateMessage()
          return
        }
        if let target = district.fleet.nearby(position), let anchor = carAnchor {
          releaseInputs()
          targetCar = target
          target.speed = 0
          target.previousControl = target.control
          target.control = .reserved
          outsideDoor = position
          transitionTime = 0
          mode = .takingOver
          if let driver = target.driver, driver.isEnabled {
            let walker = RallyWalker(background:true)
            coordinator.record("walker.add",walker.root)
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
    coordinator.record("switch.begin.\(target.id)",target.pose)
    let p = target.position
    guard simd_length(p).isFinite else { cancelSwitch(); return }
    let floor = ARRaycastQuery(origin: p + [0,0.03,0], direction: [0,-1,0], allowing: .existingPlaneGeometry, alignment: .horizontal)
    guard let hit = arView.session.raycast(floor).first else { cancelSwitch(); return }
    guard isFiniteTransform(hit.worldTransform),
          target.yaw.isFinite else { cancelSwitch(); return }
    let ground = SIMD3(p.x,hit.worldTransform.columns.3.y,p.z)
    physics.removeStaticMesh(target.id)
    physics.prepareVehicle(at: ground,heading: target.yaw,profile: target.profile, completion:coordinator.delivery("switch") { [weak self] result in
      guard let self, self.placementGeneration == generation else { return }
      guard self.targetCar === target, self.currentCar === old, target.pose.scene === self.arView.scene,
            target.control == .reserved else { self.resetCar(); return }
      guard case .success(let state) = result, let transform = state.chassis?.matrix else {
        self.cancelSwitch()
        let previous = old.position
        self.preparingSwitch = true
        self.mode = .takingOver
        self.physics.prepareVehicle(at: [previous.x,old.floorY,previous.z], heading: old.yaw, profile: old.profile, completion:self.coordinator.delivery("restore") { [weak self] restored in
          guard let self, generation == self.placementGeneration else { return }
          self.preparingSwitch = false
          self.mode = .onFoot
          if case .failure(let error) = restored { self.stopAfterPhysicsFailure(error); return }
          self.physics.wings(self.world.inventory.wings)
          self.updateMessage()
        })
        return
      }
      old.goal = -1
      old.control = .vacant
      old.damage = self.world.damage
      old.gear = self.world.inventory.switchGear(to: target.gear)
      self.smoke.forEach { $0.entity.removeFromParent() }
      self.smoke.removeAll()
      self.world.damage = target.damage
      self.coordinator.remove(self.stripes)
      self.coordinator.remove(self.plume)
      self.coordinator.remove(self.wingModel)
      self.wingModel = nil
      self.stripes = nil
      self.plume = nil
      self.deployed = false
      target.floorY = ground.y
      target.physicsFaulted = false
      target.coasting = false
      target.simulated = false
      target.control = .player
      self.coordinator.record("switch.commit.\(target.id)",target.pose)
      self.currentCar = target
      if target.model != nil && !target.claimed {
        target.claimed=true
        self.police.offence(Int(RRTheft),at:target.position)
      }
      if self.police.stars>0 && self.police.wanted.witnessed {
        self.police.bonus("WECHSEL IN VERFOLGUNG",150)
      }
      self.rememberSupport(state,transform:transform)
      self.vehiclePose = target.pose
      self.vehicleVisualRoot = target.visual.root
      self.wheels = target.visual.wheels
      self.vehicleTrim = []
      self.placementFloorY = ground.y
      self.carModelCenter = target.visual.root.visualBounds(relativeTo: target.visual.root).center
      self.carRadius = simd_length(target.half)
      guard RallyRenderSystem.apply(state, wheels:self.wheels,chassisTransform: transform,pose: target.pose,visualRoot: target.visual.root) else {
        self.stopAfterPhysicsFailure(PhysicsFailure.invalidDecodedState(state))
        return
      }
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
      let notice = target.title + (target.model.map { " · max. " + RallyWalking.speedText($0.topSpeed) } ?? "")
      self.message.text = notice
      self.message.isHidden = false
      UIAccessibility.post(notification: .announcement, argument: notice)
    })
  }

  @preconcurrency @MainActor private func cancelSwitch() {
    if let targetCar { targetCar.control = targetCar.previousControl }
    if displacedDriver != nil { targetCar?.driver?.isEnabled = true }
    displacedDriver?.stop()
    coordinator.remove(displacedDriver?.root)
    displacedDriver = nil
    targetCar = nil
    preparingSwitch = false
    avatar?.root.setPosition(outsideDoor,relativeTo: nil)
    mode = .onFoot
    updateMessage()
  }

  private var lastParkedStep=0.0
  private func tickParkedTraffic(_ now:Double) {
    guard !physicsStepPending,!preparingSwitch,!recovering,!trackingInterrupted,
      !physicsFailed,settingsPanel.isHidden,!police.units.isEmpty,
      let car=currentCar,case .normal=arView.session.currentFrame?.camera.trackingState else {
      if !physicsStepPending { lastParkedStep=0 }
      return
    }
    let elapsed=lastParkedStep>0 && now-lastParkedStep<0.1 ? now-lastParkedStep : 0
    lastParkedStep=now
    physicsStepPending=true
    physicsRequest &+= 1
    let token=physicsRequest
    physics.setPaused(false)
    physics.step(elapsed,input:[0,1,0],opponents:[],traffic:police.commands,
      completion:coordinator.delivery("parked") { [weak self] result in
        guard let self,token==self.physicsRequest else { return }
        self.physicsStepPending=false
        guard self.currentCar === car,!self.preparingSwitch,self.mode != .driving else { return }
        guard case .success(let state)=result,let pose=state.chassis?.matrix else {
          if case .failure(let error)=result { self.recoverVehicle(after:error) }
          return
        }
        self.police.apply(state.opponents)
        _ = RallyRenderSystem.apply(state,wheels:car.visual.wheels,chassisTransform:pose,pose:car.pose,visualRoot:car.visual.root)
      })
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
        let safeExit = district.exitPosition(route) { p in
          walkingSurface.position(p,from:route.start,vehiclePose:vehiclePose,
                                  hasSceneReconstruction:hasSceneReconstruction)
        }
        avatar.root.setPosition(safeExit, relativeTo: nil)
        if let completedVisit = currentMissionVisit {
          currentMissionVisit = nil
          let now = CACurrentMediaTime()
          missionDirector.notifyBuildingVisited(index: completedVisit.index, playTime: now)
          play("pickup", volume: 0.35)
          syncMissionVisuals(now: now)
          updateMessage()
          return
        }
        if district.reward(route.index) == .motorcycle, !world.inventory.collected.contains(.motorcycle) {
          guard let anchor = carAnchor, world.inventory.cash >= RallyItem.motorcycle.price,
                let spot = district.motorcycleSpot(near:safeExit,in:arView) else {
            updateMessage()
            message.text = "Kein freier Stellplatz · Kein Geld abgezogen"
            message.isHidden = false
            return
          }
          let pose = Entity()
          let visual = RallyVehicleVisual.motorcycle()
          anchor.addChild(pose)
          pose.setPosition(spot+[0,0.009,0],relativeTo:nil)
          pose.setOrientation(simd_quatf(angle:atan2(spot.x-safeExit.x,spot.z-safeExit.z),axis:[0,1,0]),relativeTo:nil)
          pose.addChild(visual.root)
          let bike = StreetCar(pose:pose,visual:visual,model:nil,profile:"motorcycle",floorY:spot.y)
          bike.control = .vacant
          district.fleet.cars.append(bike)
          coordinator.record("motorcycle.add",pose)
          coordinator.fade(visual.root)
        }
        district.finish(route.index)
        if let item = district.reward(route.index), world.inventory.purchase(item) {
          equip(avatar)
          play("pickup")
          updateMessage()
          let confirmation = item == .motorcycle ? "Motorrad vor dem Laden" :
            item == .siren ? "Sirene beim Einsteigen aktiv" : item.title + " erhalten"
          message.text = confirmation
          message.isHidden = false
          let token = coordinator.generation
          DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard self?.coordinator.generation == token else { return }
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
        avatar.stop()
        coordinator.remove(avatar.root)
        self.avatar = nil
        currentCar?.visual.root.findEntity(named:"rider")?.isEnabled = true
        world.inventory.enterVehicle()
        refreshBoostVisuals()
        if world.inventory.wings, wingModel == nil, let wing = RallyItem.wings.model(), let pose = vehiclePose {
          wing.scale *= 2
          wing.position = [0,0.02,-0.006]
          pose.addChild(wing)
          wingModel = wing
          physics.wings(true)
        }
        mode = .driving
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
    let sprinting = sprintHeld && !stamina.exhausted
    let velocity = RallyWalking.velocity(input: walkInput, cameraRight: walkingRight) * (sprinting ? 1.85 : 1)
    var moved = false
    let start = avatar.root.position(relativeTo: nil)


    let wasNear = nearDoor
    if dt > 0, simd_length(velocity) > 0.001,
      let next = walkingSurface.position(start + velocity * dt, from: start,
        vehiclePose: vehiclePose, hasSceneReconstruction: hasSceneReconstruction), district.permits(next) {
      moved = true
      avatar.root.setPosition(next, relativeTo: nil)
      avatar.animate(dt: dt, velocity: velocity)
    } else { avatar.animate(dt: dt, velocity: .zero) }
    if mode == .onFoot, !trackingInterrupted, settingsPanel.isHidden,
       case .normal = arView.session.currentFrame?.camera.trackingState,
       stuck.sample(start,time:CACurrentMediaTime(),requesting:simd_length(velocity)>0.001,delay:1.8),
       let safe = reliefPoints(near:start,excluding:nil,walking:true).first {
      avatar.root.setPosition(safe,relativeTo:nil)
      missionDirector.notifyVehicleReset()
      releaseInputs()
      updateMessage()
      return
    }
    let wasExhausted = stamina.exhausted
    stamina.advance(dt:dt,running:moved && sprinting)
    if staminaBar.progress != stamina.level { staminaBar.progress = stamina.level }
    if wasExhausted != stamina.exhausted {
      staminaBar.progressTintColor = stamina.exhausted ? .systemOrange : .systemMint
      sprintButton.setTitle(stamina.exhausted ? "ERHOLEN" : "SPRINT",for:.normal)
      if stamina.exhausted { sprintHeld = false }
    }
    if nearbyCar !== district.fleet.nearby(avatar.root.position(relativeTo: nil)) || displayedEntry != district.entry(at: avatar.root.position(relativeTo: nil)) || wasNear != nearDoor { updateMessage() }
  }

  private func startDisplayLink() {
    displayLink?.invalidate()
    let target = DisplayLinkTarget()
    target.view = self
    let link = CADisplayLink(target: target, selector: #selector(DisplayLinkTarget.tick(_:)))
    link.preferredFramesPerSecond = 60
    link.add(to: .main, forMode: .common)
    displayLink = link
  }
  @MainActor private func frame(_ link: CADisplayLink) {
    guard !portal.digital.active, !booth.presenting else { return }
    guard alignRoom(link.timestamp) else { return }
    checkpointRoom(link.timestamp)
    if let stamp=returningAfter, let frame=arView.session.currentFrame,
       frame.timestamp>stamp, case .normal=frame.camera.trackingState {
      returningAfter=nil
      resumeIfTracked()
    }
    if pressurePending {
      pressurePending = false
      reduceQuality(at:CACurrentMediaTime(), memoryWarning: true)
    }
    if let bar = lightBar, let car = currentCar {
      district.fleet.priorityLane = RallyPriorityLane(origin:car.position,yaw:car.yaw)
      if link.timestamp >= nextFlash {
        nextFlash = link.timestamp+0.22
        let left = !(bar.children.first?.isEnabled ?? false)
        for (i,lens) in bar.children.enumerated() {
          lens.isEnabled = UIAccessibility.isReduceMotionEnabled || (i == 0) == left
        }
      }
    }
    pulseEffects.advance(time:link.timestamp)
    os_signpost(.begin,log:RallyPerformance.log,name:"Room Rallye frame")
    defer { os_signpost(.end,log:RallyPerformance.log,name:"Room Rallye frame") }
    if previousFrameStamp > 0 {
      longestFrame = max(longestFrame,link.timestamp-previousFrameStamp)
      diagnosticFrames += 1
    } else { previousCPU = rrProcessCPUSeconds() }
    previousFrameStamp = link.timestamp
    if let born = arrivalTime, let visual = vehicleVisualRoot {
      let t = Float(max(0,min(1,(link.timestamp-born)/0.42)))
      visual.position.y = 0.024 * sin(t * .pi) * (1-t)
      if t >= 1 { visual.position.y = 0; arrivalTime = nil }
    }
    let collected = drops.tick(time:link.timestamp,walker:mode == .onFoot ? avatar?.root.position(relativeTo:nil) : nil)
    if collected > 0 {
      for _ in 0..<collected { world.inventory.collectBill() }
      play("pickup")
      updateMessage()
    }
    if phase == .ready,
       let pickupOrigin = vehiclePose?.position(relativeTo: nil) ?? avatar?.root.position(relativeTo: nil) {
      let pickupPlayer = avatar?.root.position(relativeTo: nil) ?? pickupOrigin
      if riflePickup.tick(
        time: link.timestamp,
        stage: carAnchor,
        map: district.map,
        floorY: placementFloorY,
        origin: pickupOrigin,
        player: pickupPlayer,
        alreadyOwned: world.inventory.collected.contains(.blaster),
        permits: district.permits
      ) {
        _ = world.inventory.pick(.blaster)
        if mode == .onFoot, let avatar { equip(avatar) }
        play("pickup")
        updateMessage()
        let notice = "Virtuelles Gewehr kostenlos eingesammelt!"
        let token = coordinator.generation
        message.text = notice
        message.isHidden = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.8) { [weak self] in
          guard let self, token == self.coordinator.generation,
                self.phase == .ready, self.message.text == notice else { return }
          self.message.isHidden = true
        }
      }
    }
    destruction.tick(time:link.timestamp) { target,point in
      if let stage = self.carAnchor {
        for car in self.district.fleet.cars+self.police.units.map({$0.car}) where car.canBeHit && simd_distance(car.position,point) < 0.047 {
          self.strike(car,damage:100,stage:stage)
        }
      }
      self.blast(target,at:point)
    }
    stuntHUD.count(at:link.timestamp)
    police.aircraft?.spin(link.timestamp)
    missionVisuals.animate(time: link.timestamp, treasurePulse: missionDirector.treasureGlowIntensity)
    let plan = rrPlanFrame(&gameLoop,link.timestamp)
    if diagnosticFrameStart == 0 { diagnosticFrameStart = link.timestamp }
    let interval = link.timestamp-diagnosticFrameStart
    if interval >= 1 {
      let thermal = ProcessInfo.processInfo.thermalState
      if thermal == .serious || thermal == .critical { reduceQuality(at:link.timestamp) }
      let memAction = memoryGuard.observe(memoryMB: RallyLog.memoryMB, now: link.timestamp)
      district.freezeCityGrowth = !memoryGuard.allowCityGrowth
      switch memAction {
      case .hardReduce:
        reduceQuality(at: link.timestamp)
      case .softThrottle:
        pressureUntil = max(pressureUntil, link.timestamp + 15)
        district.pressureUntil = pressureUntil
      case .none:
        if hasSceneReconstruction && memoryGuard.allowOcclusion {
          arView.environment.sceneUnderstanding.options = [.occlusion, .collision]
        }
      }
      let lightEnabled = link.timestamp >= pressureUntil && !ProcessInfo.processInfo.isLowPowerModeEnabled
      if let sun = coastalSun {
        if sun.isEnabled != lightEnabled { sun.isEnabled = lightEnabled }
        if lightEnabled, let estimate = arView.session.currentFrame?.lightEstimate {
          let target = Self.coastalIntensity(estimate.ambientIntensity)
          let current = sun.light.intensity
          sun.light.intensity = current + 0.25 * (target - current)
        }
      }
      let running = phase == .ready && !trackingInterrupted && settingsPanel.isHidden
      var jobs = checkpointRace.diagnosticJobs
      if physicsStepPending { jobs.insert("Jolt-\(physicsRequest)") }
      for id in meshWork.keys { if let revision = meshRevisions[id] { jobs.insert("Mesh-\(revision)") } }
      if actorBatchPending { jobs.insert("actors") }
      if floors.batchPending { jobs.insert("floors") }
      if preparingSwitch { jobs.insert("switch") }
      for id in meshWork.keys where meshRevisions[id] == nil { jobs.insert("retired-\(id)") }
      let tracking = arView.session.currentFrame.map { String(describing:$0.camera.trackingState) } ?? "kein Frame"
      let monitor = RallyPressureMonitor.shared
      let pursuit = "stars=\(police.stars) police=\(police.units.count) air=\(police.aircraft?.active == true) isolated=\(police.faultCount)"
      let status = "mode=\(mode) tracking=\(tracking) bodiesLastStep=\(lastBodyCount) jobs=\(jobs.count) mesh=\(meshWork.count)/\(dirtyMeshes.count) MiB=\(RallyLog.memoryMB) warnings=\(monitor.received) \(pursuit)"
      coordinator.checkpoint(arView.scene,time:link.timestamp,session:diagnosticSession,status:status)
      let fps = Int(Double(diagnosticFrames)/interval)
      let cpu = rrProcessCPUSeconds()
      let load = cpu.isFinite && previousCPU.isFinite && cpu >= previousCPU
        ? String(format:"%.1f",100 * (cpu-previousCPU)/interval) : "?"
      previousCPU = cpu
      let timing = String(format:"frameMeanMs=%.2f frameMaxMs=%.2f",
                          interval*1000/Double(diagnosticFrames),longestFrame*1000) + " processCPUPercent=" + load
      longestFrame = 0
      RallyDiagnostics.shared.sample("\(timing) fps=\(fps) phase=\(phase) mode=\(mode) vehicle=\(currentCar?.profile ?? vehicleID) tracking=\(tracking) \(checkpointRace.diagnosticProgress) jobs=\(jobs.count)",
                                    session:diagnosticSession,playing:running,jobs:jobs)
      diagnosticFrames = 0
      diagnosticFrameStart = link.timestamp
    }
    floors.refresh(time:link.timestamp,pressured:link.timestamp < pressureUntil,frame:arView.session.currentFrame) {
      [self.arView.cameraTransform.translation]
        + [self.vehiclePose?.position(relativeTo:nil),self.avatar?.root.position(relativeTo:nil)].compactMap { $0 }
        + self.checkpointRace.trafficObstacles + self.district.fleet.cars.map(\.position)
    }
    if let due = pendingFloorRetry {
      if link.timestamp >= due, phase == .ready, !trackingInterrupted, settingsPanel.isHidden,
         case .normal = arView.session.currentFrame?.camera.trackingState,
         let car = currentCar, let support = safeSupport, support.car == car.id {
        pendingFloorRetry = nil
        recovering = false
        recoverFloor(car, near:support.point, yaw:support.yaw)
      }
      return
    }
    if plan.hud { portal.hud(root,visible:(!story.active || mode == .onFoot) && phase == .ready && settingsPanel.isHidden) }
    guard !recovering else { booth.answer.isHidden=true; story.pause(); portal.interrupt(); return }
    if digitalArrest && returningAfter == nil && !trackingInterrupted && !physicsStepPending && currentCar != nil {
      digitalArrest=false
      returnAfterArrest(digital:true)
      return
    }
    if advancePortal(link) { return }
    if phase != .ready || mode != .driving || world.damage.percent >= 100 || !settingsPanel.isHidden { checkpointRace.pause() }
    if plan.hud {
      let listener=avatar?.root.position(relativeTo:nil) ?? currentCar?.position ?? .zero
      let cameraRight=arView.cameraTransform.matrix.columns.0
      let bonus=police.bonuses.isEmpty ? nil : police.bonuses.removeFirst()
      wantedHUD.update(police,listener:listener,right:[cameraRight.x,cameraRight.y,cameraRight.z],
        now:link.timestamp,playing:phase == .ready && settingsPanel.isHidden && !trackingInterrupted,bonus:bonus)
      if phase == .ready, settingsPanel.isHidden, let visual = vehicleVisualRoot,
         let camera = arView.session.currentFrame?.camera, case .normal = camera.trackingState,
         let orientation = root.window?.windowScene?.interfaceOrientation {
        let height = RallyScale.metres(1.8)
        let walker = avatar.flatMap { model -> SIMD3<Float>? in
          guard rrTrackWalker(mode == .driving, true, model.root.isEnabled) else { return nil }
          return model.root.convert(position: [0,height/2,0], to: nil)
        }
        let guide: SIMD3<Float>? = grandPrix?.guide ?? story.guide
        let missionTarget: SIMD3<Float>? = guide ?? (missionDirector.exploringTaxi ? portal.atlas.waypoint : nil)
          ?? missionDirector.activeTargetPoint ?? (checkpointRace.isActivelyRacing ? nil : portal.position)
          ?? (boothAvailable ? booth.point : nil)
        let missionColor = missionDirector.activeGiverColorHex.map { hex in
          UIColor(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        }
        let missionOrigin = avatar?.root.position(relativeTo: nil) ?? visual.convert(position: carModelCenter, to: nil)
        let missionDistText = missionTarget.map { String(format: "%.1f m", simd_distance(missionOrigin, $0)).replacingOccurrences(of: ".", with: ",") }
        missionHUD.update(missionDirector.hudSnapshot(playerPosition: missionOrigin))
        if let prompt = missionDirector.pendingActionPrompt, settingsPanel.isHidden, !trackingInterrupted {
          missionActionButton.isHidden = false
          missionActionButton.setTitle("  \(prompt.title)", for: .normal)
          missionActionButton.setImage(UIImage(systemName: prompt.symbolName), for: .normal)
          missionActionButton.tintColor = .black
        } else {
          missionActionButton.isHidden = true
        }
        directionHUD.update(root: root, camera: camera, orientation: orientation,
          vehicle: visual.convert(position: carModelCenter, to: nil), vehicleRadius: carRadius,
          walker: walker, walkerRadius: height * 0.56, checkpoint: checkpointRace.target,
          missionTarget: missionTarget, missionColor: missionColor, missionDistanceText: missionDistText,
          avoiding: [checkpointRace.overlay, resetButton, settingsButton, interaction, beaconButton, alternateEntry,
                     throttleButton, brakeButton, driftButton, equipmentButton, cycleButton,
                     steeringPad, speed, message, sprintButton, staminaBar, wantedHUD,
                     missionHUD, missionOfferView, missionResultView, worldEventToast, missionActionButton] + story.hudViews)
        if stuntHUD.presenting && stuntEnabled {
          var avoid = directionHUD.exclusions
          for view in ([checkpointRace.overlay,resetButton,settingsButton,interaction,beaconButton,
                       alternateEntry,throttleButton,brakeButton,driftButton,equipmentButton,cycleButton,
                       steeringPad,speed,message,wantedHUD,missionHUD,missionOfferView,
                       missionResultView,worldEventToast,missionActionButton] as [UIView]) + story.hudViews where !view.isHidden && view.alpha > 0 {
            avoid.append(view.convert(view.bounds,to:root).insetBy(dx:-4,dy:-4))
          }
          func reserve(_ p:SIMD3<Float>,_ radius:Float) {
            guard let center = arView.project(p), center.x.isFinite, center.y.isFinite else { return }
            let distance = max(0.01,simd_distance(p,arView.cameraTransform.translation))
            let span = max(24,CGFloat(radius/distance)*root.bounds.width)
            avoid.append(CGRect(x:center.x-span,y:center.y-span,width:2*span,height:2*span))
          }
          reserve(visual.convert(position:carModelCenter,to:nil),carRadius)
          if let gate = checkpointRace.target { reserve(gate,0.10) }
          stuntHUD.place(in:root,time:link.timestamp,race:checkpointRace.hasEvent,avoiding:avoid)
        }
      } else { directionHUD.hide(); stuntHUD.isHidden = true }
      if mode == .driving && phase == .ready && lastSpeed.isFinite {
        updateSpeedometer()
      }
    }
    if phase == .ready, let pose = vehiclePose {
      let camera = arView.cameraTransform.translation
      if let floorY = placementFloorY {
        let car = pose.position(relativeTo:nil)
        if district.raceReservation == nil { district.raceReservation = { [weak self] in self?.checkpointRace.reserves($0) ?? false } }
        if district.missionReservation == nil {
          district.missionReservation = { [weak self] box in
            guard let self else { return false }
            return (self.booth.point.map { box.blocks($0,margin:0.065) } ?? false) || (self.story.reserved.map { box.blocks($0,margin:0.12) } ?? false) || self.missionDirector.reserves(box) || (self.portal.position.map { box.blocks($0,margin:0.12) } ?? false)
          }
        }
        RallyPerformance.measure("Explore district") {
          district.explore(in: arView,time:link.timestamp,floorY:floorY,player:avatar?.root.position(relativeTo:nil) ?? car,
                           car:car,install:replaceCollider)
        }
      }
      if racesAvailable, !missionDirector.hasActiveMission || checkpointRace.missionVariant != nil, RallyIsolation.enabled("race"), world.damage.health > 0, mode == .driving, settingsPanel.isHidden, !trackingInterrupted {
        let forward = pose.orientation(relativeTo: nil).act(SIMD3<Float>(0,0,1))
        RallyPerformance.measure("Race tick") {
          checkpointRace.tick(view: arView, district: district, car: pose.position(relativeTo: nil),
                              playerForward: forward, speed: lastSpeed,
                              playerHalfWidth: currentCar?.half.x ?? 0.013, time: link.timestamp, decisionDelta:plan.decide ? plan.decisionDelta : nil)
          if let winner = checkpointRace.winningRaceID, !missionDirector.suppressesStandaloneRaceReward {
            world.inventory.awardVictory(winner)
          }
        }
      } else { checkpointRace.pause() }
      for id in checkpointRace.drainRemoved() { physics.removeStaticMesh(id) }
      if checkpointRace.suspendsPursuit != police.wanted.paused {
        police.wanted.paused=checkpointRace.suspendsPursuit
        police.previous=nil
        police.wanted.stop=0
        if police.wanted.paused {
          police.aircraft?.stop()
          for unit in police.units { police.retire(unit,physics) }
        } else {
          police.wanted.lastSeen=police.clock
          police.spawnAfter=police.clock+1
        }
      }
      if plan.decide, !trackingInterrupted,settingsPanel.isHidden,
         case .normal = arView.session.currentFrame?.camera.trackingState,let parent=carAnchor {
        police.reduced=link.timestamp<pressureUntil
        RallyPerformance.measure("Pursuit decisions") {
          police.decide(dt:plan.decisionDelta,player:avatar?.root.position(relativeTo:nil) ?? pose.position(relativeTo:nil),
            vehicle:mode == .driving ? currentCar?.id : nil,inside:mode == .visiting,
            canStop:mode == .driving || mode == .onFoot,view:arView,district:district,parent:parent,physics:physics)
        }
        if police.arrestPending && !preparingSwitch && !physicsStepPending {
          returnAfterArrest()
          return
        }
      }
      refreshLocalMeshes(around:pose.position(relativeTo:nil),time:link.timestamp)
      district.fleet.reservedPolice=police.units.count
      if plan.decide {
        district.fleet.emergencyLanes=police.stars==0 ? [] : police.units.compactMap {
          $0.car.damage.health>0 ? RallyPriorityLane(origin:$0.car.position,yaw:$0.car.yaw) : nil
        }
      }
      if plan.decide {
        let playerPos = avatar?.root.position(relativeTo: nil) ?? pose.position(relativeTo: nil)
        let profile = buildEnvironmentProfile(playerPos: playerPos)
        let dt = lastMissionTime > 0 ? min(0.25, max(0, link.timestamp - lastMissionTime)) : 0
        lastMissionTime = link.timestamp
        let trackingOK: Bool
        if case .normal = arView.session.currentFrame?.camera.trackingState { trackingOK = !trackingInterrupted }
        else { trackingOK = false }
        let stuntFrame = lastMissionStuntFrame
        lastMissionStuntFrame = nil
        let jumpDist = stuntFrame?.events.first(where: { $0.kind == "long" })?.value ?? 0
        let airtime = stuntFrame?.events.first(where: { ["air", "big", "mega"].contains($0.kind) })?.value ?? 0
        let driftDist = stuntFrame?.events.first(where: { $0.kind == "drift" })?.value ?? 0
        let cleanLanding = stuntFrame?.events.contains(where: { $0.kind == "perfect" }) ?? false
        let stuntCrash = stuntFrame?.events.contains(where: { $0.kind == "crash" }) ?? false
        let coneHitIndex = mode == .driving ? missionDirector.checkPrecisionConeHits(at: playerPos) : nil
        if let coneHitIndex { missionVisuals.toppleCone(at: coneHitIndex) }
        let missionTelemetry = RallyMissionTelemetry(
          playTime: link.timestamp,
          dt: dt,
          position: playerPos,
          headingYaw: currentCar?.yaw ?? 0,
          speed: lastSpeed.isFinite ? lastSpeed : 0,
          isOnFoot: mode == .onFoot,
          isVisitingBuilding: mode == .visiting,
          visitedBuildingIndex: nil,
          vehicleID: currentCar?.id,
          vehicleDamagePercent: world.damage.percent,
          hardImpactThisTick: lastMissionHardImpact,
          rolloverThisTick: lastMissionRollover,
          coneHitThisTick: coneHitIndex != nil,
          wantedStars: police.stars,
          policeEscapedThisTick: police.escapedLastPursuit,
          policeBustedThisTick: police.bustedLastPursuit,
          raceActive: checkpointRace.isActivelyRacing,
          raceFinished: checkpointRace.isMissionRaceFinished,
          raceRank: checkpointRace.missionPlayerRank,
          raceCheckpointsPassed: checkpointRace.missionCheckpointsPassed,
          raceTotalCheckpoints: checkpointRace.missionTotalCheckpoints,
          stuntJumpDistance: jumpDist,
          stuntAirtime: airtime,
          stuntDriftDistance: driftDist,
          stuntPointsEarned: Int(RallyRecords.shared.best["total"]?.value ?? 0),
          stuntComboMultiplier: stuntFrame?.factor ?? 1,
          stuntCleanLanding: cleanLanding,
          stuntCrashThisTick: stuntCrash,
          currentJumpRecord: RallyRecords.shared.best["long"]?.value ?? 0,
          trackingNormal: trackingOK
        )
        lastMissionHardImpact = false
        lastMissionRollover = false
        missionDirector.tick(missionTelemetry)
        if let pursuit = missionDirector.consumePursuitRequest() {
          police.triggerMissionPursuit(stars: pursuit.stars, at: pursuit.origin)
        }
        if let raceReq = missionDirector.consumeRaceLaunchRequest() {
          checkpointRace.startMissionRace(course: raceReq.course, variant: raceReq.variant, in: arView)
        }
        if !GrandPrixFeature.enabled, RallyRecords.shared.chapter.arrived, !checkpointRace.isActivelyRacing, !story.active && !missionDirector.hasActiveMission {
          let trafficDesc = district.fleet.cars.compactMap { car -> RallyTrafficVehicleDescriptor? in
            guard let model = car.model, car.control != .player else { return nil }
            return RallyTrafficVehicleDescriptor(id: car.id, position: car.position, modelName: model.title, colorName: car.colorName)
          }
          _ = missionDirector.refreshOffers(
            profile: profile,
            map: district.map,
            playerPosition: playerPos,
            vehicleProfile: currentCar?.profile ?? vehicleID,
            vehicleWidth: (currentCar?.half.x ?? 0.013) * 2,
            trafficVehicles: trafficDesc,
            currentJumpRecord: RallyRecords.shared.best["long"]?.value ?? 0,
            playTime: link.timestamp, limit: 1, allowRace: racesAvailable
          )
        }
        if let pingInterval = missionDirector.treasurePingInterval, link.timestamp - lastTreasurePing >= pingInterval {
          lastTreasurePing = link.timestamp
          play("tap", volume: 0.18)
        }
        worldEventDirector.tick(
          dt: dt,
          playerPosition: playerPos,
          profile: profile,
          hasActiveMission: !racesAvailable || story.active || missionDirector.hasActiveMission,
          raceActive: checkpointRace.isActivelyRacing,
          wantedStars: police.stars,
          visitingBuilding: mode == .visiting,
          trackingNormal: trackingOK
        )
        syncMissionVisuals(now: link.timestamp)
      }
      if plan.decide { trafficSelectionDue = true }
      if trafficSelectionDue && mode == .driving && !physicsStepPending {
        trafficSelectionDue = false
        district.fleet.selectPhysics(around:[pose.position(relativeTo:nil)] + checkpointRace.trafficObstacles,
                                     pressured:link.timestamp < pressureUntil,slots:4-police.units.count)
      }
      let publish = !actorBatchPending && link.timestamp - lastActorBatch >= 1.0 / 30.0
      var actors: [(UUID,SIMD3<Float>,SIMD3<Float>,Float)] = []
      RallyPerformance.measure("Traffic and scenery") {
        district.updateDetail(view: arView, camera: camera, time: link.timestamp,
                              walkerPosition: avatar?.root.position(relativeTo: nil),
                              parkedCar: pose, decisionDelta:plan.decide ? Float(plan.decisionDelta) : nil, raceCars: checkpointRace.trafficObstacles + checkpointRace.reservedLaunchLane + police.units.map { $0.car.position },
                              install:replaceCollider,unload:physics.removeStaticMesh) { id, point, half, yaw in
          if publish { actors.append((id,point,half,yaw)) }
        }
      }
      if !actors.isEmpty {
        actorBatchPending = true
        lastActorBatch = link.timestamp
        let token = coordinator.generation
        physics.updateActors(actors) { [weak self] in
          guard let self, token == self.coordinator.generation else { return }
          self.actorBatchPending = false
        }
      }
      district.fleet.walkAway(dt: Float(link.duration), surface: walkingSurface, reconstruction: hasSceneReconstruction, allowed: district.permits)
      if !smoke.isEmpty || link.timestamp >= pressureUntil { updateSmoke(pose, time: link.timestamp) }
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
      if mode == .onFoot || mode == .visiting || mode == .exiting {
        tickParkedTraffic(link.timestamp)
      }
      return
    }
    if checkpointRace.hasEvent {
      guard settingsPanel.isHidden, !trackingInterrupted else { previousTime = 0; return }
    }
    if checkpointRace.holding {
      if !countdownPaused { invalidateStunts() }
      countdownPaused = true
      previousTime = link.timestamp
      return
    }
    countdownPaused = false
    guard placementPhysicsMode == .fullJolt, !physicsStepPending, !physicsFailed else { return }
    let dt = previousTime == 0 ? 0 : link.timestamp - previousTime
    previousTime = link.timestamp
    physicsStepPending = true
    let generation = placementGeneration
    let stepVehicleID = currentCar?.id
    physicsRequest &+= 1
    let request = physicsRequest
    var drive = drivingInput
    drive.x *= world.damage.power
    if world.damage.health == 0 { drive = [0,1,0] }
    let epoch = stuntEnabled ? stuntGeneration : 0
    let traffic=police.commands + Array(district.fleet.commands.prefix(4-police.units.count))
    physics.step(dt,input:drive,opponents:checkpointRace.commands,traffic:Array(traffic), stuntGeneration:epoch, handbrake:handbrake, completion:coordinator.delivery("step") { [weak self, weak pose] result in
      guard let self else { return }
      guard generation == self.placementGeneration, request == self.physicsRequest else { return }
      self.physicsStepPending = false
      guard self.currentCar?.id == stepVehicleID, let pose, pose === self.vehiclePose, pose.scene === self.arView.scene, let visualRoot = self.vehicleVisualRoot, self.phase == .ready, self.mode == .driving else { return }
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
      if state.groundedWheelCount == 0, let car = self.currentCar,
         let support = self.safeSupport, support.car == car.id,
         let body = state.chassis, let old = self.lastValidState?.chassis,
         RallyFloorBreach.offEdge(previous:old.positionY, current:body.positionY,
           support:support.point.y, base:self.placementFloorY) {
        self.recoverFloor(car, near:support.point, yaw:support.yaw)
        return
      }
      // A 5 cm thick Jolt floor is solid throughout its interior. Only a
      // swept crossing of its underside is evidence of tunnelling.
      if state.groundedWheelCount == 0, let old = self.lastValidState?.chassis, let support = self.safeSupport,
         self.floors.slabs.values.contains(where: { plane in
           abs(plane.center.y-support.point.y) < 0.008 && RallyFloorBreach.crossed(from:[old.positionX,old.positionY,old.positionZ],
             to:[chassisTransform.columns.3.x,chassisTransform.columns.3.y,chassisTransform.columns.3.z],
             center:plane.center,extent:plane.extent,yaw:plane.heading)
         }) {
        self.recoverVehicle(after:PhysicsFailure(code:16,description:"Fahrzeug hat den Boden-Collider durchquert.",
          operation:"step.floor-penetration",simulationStep:state.simulationStep,timeStep:state.timeStep,
          expectedWheels:4,outputWheels:state.wheels.count,transformsFinite:true))
        return
      }
      if epoch == self.stuntGeneration, self.stuntEnabled, let car = self.currentCar {
        if state.stunts.interrupted {
          self.invalidateStunts()
        } else if state.timeStep > 0 {
          let now = CACurrentMediaTime()
          if self.police.stars>0 && !self.police.wanted.paused && self.police.wanted.witnessed &&
              state.stunts.events.contains(where:{ ["air","big","mega"].contains($0.kind) }) {
            self.police.bonus("FLUCHTSPRUNG",200)
          }
          let model: String
          switch car.profile {
          case "compact": model = "Urban Camper"
          case "sport": model = "Family Cruiser"
          case "offroad": model = "Expedition Beast"
          case "sedan": model = "Ocean Sedan"
          case "pickup": model = "Bay Pickup"
          case "convertible": model = "Marina Cabrio"
          default: model = car.title
          }
          let notice = RallyRecords.shared.receive(state.stunts,car:model,inventory:self.world.inventory,time:now)
          self.lastMissionStuntFrame = state.stunts
          self.stuntHUD.accept(state.stunts,notice:notice,time:now) { cue in
            self.play(cue,volume:0.27)
          }
        }
      }
      self.rememberSupport(state, transform:chassisTransform)
      if self.awaitingFirstStep {
        self.awaitingFirstStep = false
        UserDefaults.standard.removeObject(forKey:"DriveBot.placementStage")
      }
      if CACurrentMediaTime() >= self.nextMetrics {
        self.nextMetrics = CACurrentMediaTime()+10
        var groups: [String:Int] = [:]
        var meshResources = Set<ObjectIdentifier>()
        var materialSlots = 0
        func count(_ e: Entity, group: String) {
          if let model = (e as? ModelEntity)?.model {
            meshResources.insert(ObjectIdentifier(model.mesh))
            materialSlots += model.materials.count
          }
          let category = e.name.hasPrefix("diag.") ? e.name : group
          groups[category,default:0] += 1
          for child in e.children { count(child,group:category) }
        }
        for anchor in self.arView.scene.anchors { count(anchor,group:"other") }
        let monitor = RallyPressureMonitor.shared
        let ambient = self.district.fleet.cars.filter { $0.model != nil && $0.control != .player && $0.control != .vacant }.count
        RallyLog.record("Entities=\(groups) sharedMeshHandles=\(meshResources.count) materialSlots=\(materialSlots) ambientNPC=\(ambient) raceNPC=\(self.checkpointRace.commands.count) phase=\(state.motionPhase) slip=\(state.lateralSlip) lots=\(self.district.colliderIDs.count) residentLots=\(self.district.residentLotCount) thermal=\(ProcessInfo.processInfo.thermalState.rawValue) phys_footprintMiB=\(RallyLog.memoryMB) peakMiB=\(RallyLog.peakMB)")
        let staticMeshes = Int(state.bodyCount) - Int(state.vehicleCount) - Int(state.floorCount) - Int(state.actorCount)
        RallyLog.record("Bodies=\(state.bodyCount) constraints=\(state.vehicleCount) floors=\(state.floorCount) actors=\(state.actorCount) staticMeshes=\(staticMeshes)")
        RallyLog.record("Floor supports=\(self.floors.residentCount) floorBatchPending=\(self.floors.batchPending) Mesh installs/interval=\(self.meshUpdates) inFlight=\(self.meshWork.count) dirty=\(self.dirtyMeshes.count) local=\(self.localMeshes.count) views=\(monitor.subscribers) memoryObservers=\(monitor.observerCount) lifecycleObservers=\(2*monitor.subscribers) displayLink=\(self.displayLink != nil) warnings=\(monitor.received)")
        RallyLog.record("Active displayLinks=\(monitor.activeDisplayLinks) motionLoops=\(monitor.motionLoops) pendingTimers=\(monitor.pendingTimers)")
        let p = chassisTransform.columns.3
        RallyLog.record("Profil=\(self.currentCar?.profile ?? self.vehicleID) step=\(state.simulationStep) dt=\(state.timeStep) Räder=\(state.wheels.count) Kontakt=\(state.groundedWheelCount) xyz=\(p.x),\(p.y),\(p.z) m/s=\(state.speedMetersPerSecond) Rotation=gültig op=\(state.operation) Wiederherstellungen=\(self.recoveryCount)")
        self.meshUpdates = 0
      }
      self.lastBodyCount = state.bodyCount
      guard RallyRenderSystem.apply(state, wheels:self.wheels, chassisTransform: chassisTransform, pose: pose,
                                   visualRoot:visualRoot) else {
        self.recoverVehicle(after:PhysicsFailure.invalidDecodedState(state))
        return
      }
      self.district.fleet.apply(state.opponents)
      self.police.apply(state.opponents)
      self.checkpointRace.apply(state.opponents)
      if !self.trackingInterrupted, self.settingsPanel.isHidden, !self.checkpointRace.holding,
         case .normal = self.arView.session.currentFrame?.camera.trackingState {
        let time = CACurrentMediaTime()
        if state.scanEdge && time >= self.nextEdgeHint {
          self.nextEdgeHint = time + 4
          self.portal.message("  Boden voraus scannen  ")
        }
        let wantsMotion = !state.scanEdge && abs(self.drivingInput.x) > 0.1 && self.drivingInput.y == 0 &&
          !self.handbrake && self.world.damage.health > 0
        if let car = self.currentCar,
           self.stuck.sample(car.position,time:time,requesting:wantsMotion,delay:2.6),
           let support = self.safeSupport, support.car == car.id {
          let points = self.reliefPoints(near:support.point,excluding:car,walking:false)
          if !points.isEmpty {
            self.invalidateStunts()
            self.beginReposition(car:car,points:points+[support.point],yaw:support.yaw)
            return
          }
        }
        self.checkStalledTraffic(time:time)
      }
      let airborne = chassisTransform.columns.1.y > 0.38 && self.world.inventory.shouldGlide(groundedWheels: state.groundedWheelCount)
      if airborne != self.deployed, let wing = self.wingModel {
        self.deployed = airborne
        var transform = wing.transform
        transform.scale.x = RallyScale.factor * (airborne ? 7 : 2)
        wing.move(to: transform, relativeTo: wing.parent, duration: 0.18)
      }
      let wasStopped = self.lastSpeed <= 0.01
      self.lastSpeed = state.speedMetersPerSecond
      if wasStopped != (self.lastSpeed <= 0.01) { self.updateMessage() }
      let wasReverse = self.pedals.showsReverse
      self.pedals.observe(standstillHeld:state.standstillHeld)
      if wasReverse != self.pedals.showsReverse { self.updateBrakeButton() }
      self.updateDriftFeedback(state)
      if state.collided { self.handleImpact(state) }
      let now = CACurrentMediaTime()
      if let stage = self.carAnchor, now >= self.pressureUntil, state.speedMetersPerSecond > 0.065,
         state.lateralSlip > (self.handbrake ? 0.065 : 0.27), chassisTransform.columns.1.y > 0.8 {
        self.destruction.drawTracks(state.wheels, in:stage, time:now)
      } else { self.destruction.breakTracks() }
      if state.groundedWheelCount < 2 { self.sounds["skid"]?.stop() }
      else if now >= self.nextSkid && now >= self.pressureUntil && state.lateralSlip > 0.32 {
        self.nextSkid = now+0.29
        self.play("skid",volume:0.23)
      }
      if state.landingSpeed > 0.72, let car = self.currentCar {
        let localUp = chassisTransform.columns.1.y
        let panel:RallyPanel = localUp < 0 ? .roof : chassisTransform.columns.2.y < 0 ? .front : .rear
        self.applyDamage(car,speed:min(1,(state.landingSpeed-0.65)*0.46),panel:panel,landing:true)
      }

      if self.world.inventory.boosting {
        let p = chassisTransform.columns.3
        self.world.inventory.sample([p.x,p.z], elapsed: Float(dt), speed: state.speedMetersPerSecond)
        self.updatePedalLabel()
        if !self.world.inventory.boosting { self.physics.boost(false); self.refreshBoostVisuals(); self.updateMessage() }
      }
      self.lastSuccessfulOperation = state.operation
    })
  }

  @MainActor private func blast(_ target: Int?, at point: SIMD3<Float>) {
    guard let stage = carAnchor else { return }
    if let target, CACurrentMediaTime() >= pressureUntil {
      _ = district.demolish(target,at:point,stage:stage,effects:destruction,
                            unload:physics.removeStaticMesh)
    }
    destruction.explode(at:point,stage:stage,view:arView)
  }

  private var digitalArrest=false

  private func impoundBike(_ previous:StreetCar) -> StreetCar {
    for vehicle in district.fleet.cars where vehicle.isBike && vehicle !== previous {
      district.fleet.destroy(vehicle)
    }
    guard previous.isBike else { return previous }
    if let original = district.fleet.cars.first(where:{ $0.model == nil && !$0.isBike && $0.control == .vacant }) {
      district.fleet.destroy(previous)
      original.control = .player
      original.simulated=false
      original.coasting=false
      return original
    }
    // The original vehicle may already have been destroyed or streamed out.
    let visual=RallyVehicleVisual.build(profile:"compact")
    let length=visual.root.visualBounds(relativeTo:visual.root).extents.z
    visual.root.scale=SIMD3(repeating:RallyScale.metres(6.5)/max(0.001,length))
    coordinator.remove(previous.visual.root)
    previous.pose.addChild(visual.root)
    let replacement=StreetCar(pose:previous.pose,visual:visual,model:nil,profile:"compact",floorY:previous.floorY)
    replacement.control = .player
    district.fleet.cars.removeAll { $0 === previous }
    district.fleet.cars.append(replacement)
    return replacement
  }

  @MainActor private func returnAfterArrest(digital:Bool=false) {
    guard let previous=currentCar else { return }
    police.arrestPending=false
    if !digital {
      world.inventory.confiscate()
      let lost=RallyRecords.shared.deductArrestPenalty()
      portal.message("  −"+String(lost)+" PTS · Geld und Käufe weg  ")
    }
    refreshSiren(active:false)
    coordinator.remove(wingModel)
    wingModel=nil; deployed=false
    coordinator.remove(stripes); stripes=nil
    coordinator.remove(plume); plume=nil
    physics.wings(false)
    physics.boost(false)
    for vehicle in district.fleet.cars { vehicle.gear=RallyInstalledGear() }
    let car=impoundBike(previous)
    currentCar=car
    vehiclePose=car.pose
    vehicleVisualRoot=car.visual.root
    wheels=car.visual.wheels
    carRadius=simd_length(car.half)
    placementFloorY=car.floorY
    invalidateStunts()
    releaseInputs()
    for u in police.units { police.retire(u,physics) }
    if mode == .takingOver { cancelSwitch() }
    if let walker=avatar { walker.stop();coordinator.remove(walker.root);avatar=nil }
    mode = .driving
    world.inventory.enterVehicle()
    let last=safeSupport.flatMap { $0.car==car.id ? $0.point : nil }
    let base=last ?? PolicePoint(car.position.x,car.floorY,car.position.z)
    let cell=RallyCell(base)
    var safe=base
    for offset in [(0,0),(1,0),(-1,0),(0,1),(0,-1),(2,0),(0,2)] {
      let next=cell.offset(offset.0,offset.1)
      guard let y=district.map.floor(next) else { continue }
      let p=next.point(y)
      guard district.map.covers(p,radius:0.03),police.open(p,0.036,district),
        police.canDrive(arView,p,p+[0,0,0.001],.utility),
        !district.fleet.cars.contains(where:{ $0 !== car && simd_distance($0.position,p)<0.065 }) else { continue }
      safe=p;break
    }
    recovering=true
    missionDirector.notifyVehicleReset()
    previousTime=0
    physics.releaseTraffic()
    let generation=placementGeneration
    physics.prepareVehicle(at:safe,heading:car.yaw,profile:car.profile,completion:coordinator.delivery("arrest") { [weak self] result in
      guard let self, generation==self.placementGeneration,self.currentCar === car else { return }
      self.recovering=false
      guard case .success(let state)=result,let pose=state.chassis?.matrix else {
        if case .failure(let error)=result { self.stopAfterPhysicsFailure(error) }
        return
      }
      var cache=[StreetModel:Entity]()
      let replacement=car.model.map { RallyVehicleVisual.street($0,cache:&cache) } ??
        (car.isBike ? RallyVehicleVisual.motorcycle() : RallyVehicleVisual.build(profile:car.profile))
      replacement.root.scale=car.visual.root.scale
      self.coordinator.remove(car.visual.root)
      car.visual=replacement;car.pose.addChild(replacement.root)
      self.vehicleVisualRoot=replacement.root;self.wheels=replacement.wheels
      self.carModelCenter=replacement.root.visualBounds(relativeTo:replacement.root).center
      self.vehicleTrim=[]
      car.damage=RallyCarDamage();self.world.damage=car.damage
      self.calibrateSteering()
      self.refreshBoostVisuals()
      self.rememberSupport(state,transform:pose)
      _ = RallyRenderSystem.apply(state,wheels:self.wheels,chassisTransform:pose,pose:car.pose,visualRoot:replacement.root)
      self.physics.wings(self.world.inventory.wings)
      self.physics.setPaused(self.trackingInterrupted)
      self.updateMessage()
    })
  }
  @MainActor private func updateDriftFeedback(_ state: RallyPhysicsFrame) {
    driftSliding = handbrake && state.driftSliding
    let display = state.turboLevel > 0 ? -state.turboLevel : state.driftLevel
    let color: UIColor
    switch abs(display) {
    case 1: color = .systemBlue
    case 2: color = .systemOrange
    case 3: color = .systemPurple
    default: color = ComicControls.lemon
    }
    let now=CACurrentMediaTime()
    if driftSliding, !driftButton.isHidden, now>=pressureUntil, !UIAccessibility.isReduceMotionEnabled,
       let stage=carAnchor {
      destruction.driftArcs(state.wheels,in:stage,level:abs(display),color:color,time:now)
    } else { destruction.stopArcs() }
    guard display != driftDisplay else { return }
    let previous = driftDisplay
    driftDisplay = display
    driftButton.layer.borderColor = color.cgColor
    driftButton.setTitle(display < 0 ? "TURBO" : display > 0 ? "DRIFT +\(display)" : "DRIFT", for: .normal)
    guard display > max(0,previous), driftSliding, !driftButton.isHidden,
          CACurrentMediaTime() >= pressureUntil else { return }
    UIImpactFeedbackGenerator(style:.light).impactOccurred()

  }

  @MainActor private func handleImpact(_ state: RallyPhysicsFrame) {
    guard let car = currentCar, let stage = carAnchor, state.impactSpeed.isFinite else { return }
    police.collision(state,car:car,traffic:district.fleet)
    let point = state.impactPoint
    guard simd_length(point).isFinite else { return }
    if state.impactSpeed >= RallyCarDamage.demolitionSpeed,
       let id = state.impactCollider.flatMap({ UUID(uuidString:$0) }),
       let box = district.contactBox(collider:id,point:point) {
      blast(box,at:point)
    }
    let panel = RallyPanel.nearest(car.pose.convert(position:point,from:nil),half:car.half)
    if state.impactSpeed >= 0.25 { lastMissionHardImpact = true }
    if panel == .roof { lastMissionRollover = true }
    guard applyDamage(car,speed:state.impactSpeed,panel:panel) else { return }
    if state.impactSpeed >= 0.46 && CACurrentMediaTime() >= pressureUntil && state.metalImpact {
      destruction.spark(at:point,stage:stage)
    }
    if panel == .front && state.impactSpeed >= RallyCarDamage.detachmentSpeed {
      for name in ["hood","bumper"] {
        if let part = car.visual.root.children.first(where:{ $0.name == name }) {
          destruction.eject(part,from:point,stage:stage,lift:name == "hood" ? 0.72 : 0.45)
        }
      }
    }
  }

  @discardableResult private func applyDamage(_ car:StreetCar,speed:Float,panel:RallyPanel,landing:Bool = false) -> Bool {
    guard world.damage.impact(speed:speed,at:CACurrentMediaTime(),panel:panel) else { return false }
    if world.damage.health == 0 {
      releaseInputs()
      setPedalBoost(false)
      checkpointRace.reset()
      updateMessage()
      message.text = "Totalschaden · Aussteigen oder zurücksetzen"
      message.isHidden = false
    }
    let style:UIImpactFeedbackGenerator.FeedbackStyle = landing ? .rigid : speed > 0.42 ? .heavy : .light
    UIImpactFeedbackGenerator(style:style).impactOccurred()
    play(landing ? "landing" : speed > 0.42 ? "crunch" : "tap",volume:0.52)
    car.visual.showDamage(world.damage,profile:car.profile)
    car.damage = world.damage
    RallyLog.record("Aufprall \(panel) \(speed) m/s Health=\(world.damage.health)")
    return true
  }

  private func updateSmoke(_ pose: Entity, time: TimeInterval) {
    guard RallyIsolation.enabled("smoke") else { return }
    func emit(from source:Entity, length:Float, heavy:Bool) {
      let material = smokeMaterials[heavy ? 1 : 0]
      let puff = smokePool.popLast() ?? ModelEntity(mesh:smokeMesh,materials:[material])
      puff.model?.materials = [material]
      source.addChild(puff)
      puff.position = [0,0.12*length,0.36*length]
      smoke.append((puff,time,heavy ? 0.003 : 0.0018))
    }
    let heavy = world.damage.exhaust == 2
    if time >= pressureUntil, (world.damage.exhaust > 0 || (driftSliding && !UIAccessibility.isReduceMotionEnabled)), smoke.count < 8, time - smokeTime > (heavy || driftSliding ? 0.12 : 0.32) {
      smokeTime = time
      emit(from:pose,length:vehicleVisualRoot?.scale.x ?? 0.05,heavy:heavy)
    }
    // Share the eight-puff budget. Reserve capacity for the player's engine.
    if time >= pressureUntil, time >= trafficSmokeTime, smoke.count < 7 {
      trafficSmokeTime = time + (heavy ? 0.45 : 0.18)
      let nearby = (district.fleet.cars + checkpointRace.cars).filter {
        $0.pose !== pose && $0.pose.parent != nil && $0.damage.exhaust > 0 &&
          simd_distance($0.position,pose.position(relativeTo:nil)) < 0.65
      }
      if !nearby.isEmpty {
        trafficSmokeIndex = (trafficSmokeIndex + 1) % nearby.count
        let car = nearby[trafficSmokeIndex]
        emit(from:car.pose,length:car.visual.root.scale.x,heavy:car.damage.exhaust == 2)
      }
    }
    smoke.removeAll { puff in
      let age = Float(time - puff.born)
      if age > 0.85 {
        puff.entity.removeFromParent()
        if smokePool.count < 8 { smokePool.append(puff.entity) }
        return true
      }
      puff.entity.position.y = (vehicleVisualRoot?.scale.x ?? 0.05)*0.12 + age * 0.025
      puff.entity.position.x = sin(age * 5) * 0.002
      puff.entity.scale = SIMD3(repeating: puff.radius * (1 + age))
      return false
    }
  }

  // Only called after a sustained stall. Reject holes, walls, actors and occupied lots.
  private func reliefPoints(near base:SIMD3<Float>, excluding car:StreetCar?, walking:Bool) -> [SIMD3<Float>] {
    guard simd_length(base).isFinite, simd_length(base)<1000 else { return [] }
    let radius:Float = walking ? 0.011 : 0.033
    let cars = district.fleet.cars + checkpointRace.cars + police.units.map { $0.car }
    var result:[SIMD3<Float>] = []
    var probes = 0
    let distances:[Float] = walking ? [0.026,0.048,0.08] : [0.06,0.09,0.13,0.17]
    for distance in distances {
      for i in 0..<8 {
        let angle = Float(i)*Float.pi/4
        var p = base + SIMD3<Float>(sin(angle)*distance,0,cos(angle)*distance)
        if let y = district.map.floor(RallyCell(p)), abs(y-base.y)<0.035 { p.y = y }
        guard district.permits(p), police.open(p,radius,district),
              !cars.contains(where: { $0 !== car && simd_distance($0.position,p)<radius+0.035 }),
              !walking || district.entry(at:p) == nil else { continue }
        if let walker = avatar, !walking, simd_distance(walker.root.position(relativeTo:nil),p)<0.05 { continue }
        probes += 1
        if probes > 8 { return result }
        guard let floor = walkingSurface.confirmedFloor(p),
              police.canDrive(arView,floor,floor+[0,0,0.001],.utility) else { continue }
        let start = base + SIMD3<Float>(0,0.016,0)
        let direction = SIMD3<Float>(sin(angle),0,cos(angle))
        let wall = ARRaycastQuery(origin:start,direction:direction,allowing:.existingPlaneGeometry,alignment:.vertical)
        if let h = arView.session.raycast(wall).first {
          let q = h.worldTransform.columns.3
          if simd_distance(start,[q.x,q.y,q.z]) < distance+radius { continue }
        }
        guard district.map.covers(floor,radius:radius) ||
                walkingSurface.supportsFootprint(floor,radius:radius) else { continue }
        result.append(floor)
        if walking || result.count == 2 { return result }
      }
    }
    return result
  }

  private var nextTrafficRescue = 0.0
  private func checkStalledTraffic(time:Double) {
    guard time >= nextTrafficRescue else { return }
    nextTrafficRescue = time+0.12
    let racers = checkpointRace.cars
    let cars = racers + district.fleet.cars + police.units.map { $0.car }
    for (i,car) in cars.enumerated() where car !== currentCar && car.damage.health > 0 {
      let racing = i < racers.count
      let driven = racing ? (checkpointRace.commands.indices.contains(i) &&
        abs(checkpointRace.commands[i].throttle)>0.05) :
        (car.control == .driving && car.simulated && abs(car.input.x)>0.05 && !car.yielding)
      guard car.stallMonitor.sample(car.position,time:time,requesting:driven,delay:4.5) else { continue }
      let p = car.position
      let base = SIMD3<Float>(p.x,district.map.floor(RallyCell(p)) ?? car.floorY,p.z)
      guard let safe = reliefPoints(near:base,excluding:car,walking:false).first else { return }
      let yaw = car.yaw
      if racing { checkpointRace.relocateStalled(i,to:safe) }
      physics.removeStaticMesh(car.id)
      car.pose.setPosition(safe+[0,0.009,0],relativeTo:nil)
      car.floorY = safe.y
      car.pose.setOrientation(simd_quatf(angle:yaw,axis:[0,1,0]),relativeTo:nil)
      car.motion = .zero
      car.spin = .zero
      car.speed = 0
      car.route.removeAll()
      car.nextRoute = 0
      nextTrafficRescue = time+1
      return
    }
  }

  private var supportTrail = RallySupportTrail()
  private var groundedPose: simd_float4x4?
  private var floorRecoveries = 0
  private var pendingFloorRetry: Double?
  private var floorAttempts = 0
  private var supportedTime = 0.0
  private var safeSupport: (car: UUID, point: SIMD3<Float>, yaw: Float)?
  private var lastValidState: RallyPhysicsFrame?
  private var recoveryBudget = RallyRecoveryBudget()
  private var recoveryCount: Int { recoveryBudget.attempts + floorRecoveries }
  private var recovering = false

  private func rememberSupport(_ state: RallyPhysicsFrame, transform: simd_float4x4) {
    lastValidState = state
    if state.groundedWheelCount < 3 { supportedTime = 0 }
    guard let car = currentCar, state.groundedWheelCount >= 3, transform.columns.1.y > 0.75,
          state.supportHeight.isFinite else { return }
    let p = transform.columns.3, forward = transform.columns.2
    if safeSupport?.car != car.id {
      supportTrail.reset()
      groundedPose = nil
      floorAttempts = 0
      supportedTime = 0
    }
    supportedTime += min(0.05,max(0,state.timeStep))
    if supportedTime >= 1 { floorAttempts = 0 }
    if state.groundedWheelCount == 4 {
      supportTrail.record([p.x,state.supportHeight,p.z])
      groundedPose = transform
    }
    safeSupport = (car.id,[p.x,state.supportHeight,p.z],atan2(forward.x,forward.z))
  }

  private func recoverFloor(_ car:StreetCar, near point:SIMD3<Float>, yaw:Float) {
    guard !recovering else { return }
    invalidateStunts()
    supportedTime = 0
    guard floorAttempts < 3 else { stopAfterPhysicsFailure(PlacementContactError()); return }
    floorAttempts += 1
    if floorAttempts == 1 {
      floorRecoveries += 1
      // Keep the last supported pose visible while the serialized solver settles.
      if let transform = groundedPose, isFiniteTransform(transform), car.pose === vehiclePose {
        car.pose.setTransformMatrix(transform,relativeTo:nil)
      }
    }
    let history = supportTrail.candidates(near:point).filter { p in
      district.permits(p) && police.open(p,0.033,district) &&
        !district.fleet.cars.contains(where:{ $0 !== car && simd_distance($0.position,p)<0.065 })
    }
    // Prefer a previously driven footprint back from the edge. Jolt settles
    // every candidate before rendering, including when ARKit has merged planes.
    let nearby = reliefPoints(near:point,excluding:car,walking:false)
    let choices = Array(history.prefix(2)) + nearby + [point]
    RallyLog.record("Bodenrettung Versuch=\(floorAttempts) Kandidaten=\(choices.count)")
    beginReposition(car:car,points:choices,yaw:yaw,fall:true)
  }

  @MainActor private func recoverVehicle(after error: Error) {
    invalidateStunts()
    let now = CACurrentMediaTime()
    if let failure = error as? PhysicsFailure, failure.operation.hasPrefix("step.encode-opponent/") {
      guard let id = UUID(uuidString:String(failure.operation.dropFirst("step.encode-opponent/".count))),
            police.isolate(id) || district.fleet.isolate(id) || checkpointRace.prepareOpponentRecovery(id,district:district) else {
        stopAfterPhysicsFailure(error); return
      }
      PhysicsDiagnostics.save(physicsReport(error,failure:failure))
      RallyLog.record("NPC isoliert \(id) step=\(failure.simulationStep)")
      physics.removeStaticMesh(id)
      previousTime = 0
      physics.setPaused(trackingInterrupted || mode != .driving)
      sendInput()
      return
    }
    if let failure = error as? PhysicsFailure,
       failure.operation == "step.outside-world" || failure.code == 16,
       let car = currentCar, let support = safeSupport, support.car == car.id {
      recoverFloor(car,near:support.point,yaw:support.yaw)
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
    let alternatives = reliefPoints(near:support.point,excluding:car,walking:false)
    beginReposition(car:car,points:[support.point]+alternatives,yaw:support.yaw)
  }

  private func beginReposition(car:StreetCar,points:[SIMD3<Float>],yaw:Float,fall:Bool = false) {
    guard let point = points.first else { return }
    recovering = true
    missionDirector.notifyVehicleReset()
    checkpointRace.pause()
    releaseInputs()
    previousTime = 0
    let generation = placementGeneration
    physics.prepareVehicle(at:point,heading:yaw,profile:car.profile, completion:coordinator.delivery("recover") { [weak self] result in
      guard let self, self.placementGeneration == generation, self.currentCar === car else { return }
      self.recovering = false
      if case .failure(let error) = result {
        if error is PlacementContactError, points.count > 1 {
          self.beginReposition(car:car,points:Array(points.dropFirst()),yaw:yaw,fall:fall)
        } else if error is PlacementContactError, fall, self.floorAttempts < 3 {
          self.recovering = true
          self.pendingFloorRetry = CACurrentMediaTime() + Double(self.floorAttempts)*0.75
          self.message.text = "Boden im Blick halten …"
          self.message.isHidden = false
        } else { self.stopAfterPhysicsFailure(error) }
        return
      }
      guard case .success(let state) = result, let transform = state.chassis?.matrix,
            let pose = self.vehiclePose, let visual = self.vehicleVisualRoot else {
        self.stopAfterPhysicsFailure(PlacementContactError()); return
      }
      self.rememberSupport(state,transform:transform)
      guard RallyRenderSystem.apply(state, wheels:self.wheels,chassisTransform:transform,pose:pose,visualRoot:visual) else {
        self.stopAfterPhysicsFailure(PhysicsFailure.invalidDecodedState(state))
        return
      }
      car.floorY = state.supportHeight
      self.updateMessage()
      self.physics.wings(self.world.inventory.wings)
      self.physics.boost(self.world.inventory.boosting)
      self.previousTime = 0
      self.physics.setPaused(self.trackingInterrupted || self.mode != .driving)
      self.sendInput()
    })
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
    message.text = "⚠  Fahrzeug neu platzieren"
    message.isHidden = false
    Self.logger.error("Physics paused: \(error.localizedDescription, privacy: .public)")
  }

  @MainActor private func updatePlacementCandidate() {
    guard pendingRoom == nil, phase == .aiming || phase == .scanning, settingsPanel.isHidden,
          !trackingInterrupted, !physicsFailed else { return }
    let now = CACurrentMediaTime()
    guard now >= nextScanSample else { return }
    nextScanSample = now + 0.12
    scanGuide.showMesh(in:arView,enabled:hasSceneReconstruction && now >= pressureUntil)
    let sample = scanGuide.sample(arView,free:district.permits)
    placementCandidate = sample?.0
    placementPlane = sample?.1
    let next: RallyGameWorld.Phase = sample == nil ? .scanning : .aiming
    if next != phase { phase = next }
    else if message.text != scanGuide.hint { message.text = scanGuide.hint }
  }

  @objc private func resumeIfTracked() {
    guard !portal.digital.active, returningAfter == nil else { return }
    guard UIApplication.shared.applicationState == .active,
          let frame = arView.session.currentFrame,
          case .normal = frame.camera.trackingState else { return }
    trackingInterrupted = false
    missionDirector.handleTrackingResumed()
    guard !physicsFailed, phase == .interrupted else { return }
    physics.setPaused(mode != .driving)
    phase = carAnchor == nil ? .scanning : .ready
  }

  func session(_ session: ARSession, cameraDidChangeTrackingState camera: ARCamera) {
    guard session === arView.session else { return }
    // The session delegate queue is main, shared with the display link.
    RallyLog.record("Tracking " + String(describing: camera.trackingState))
    switch camera.trackingState {
    case .normal:
      trackingGrace?.cancel()
      trackingGrace = nil
      resumeIfTracked()
    case .limited:
      invalidateStunts()
      guard trackingGrace == nil, !trackingInterrupted else { return }
      let epoch = coordinator.generation
      let pending = DispatchWorkItem { [weak self] in
        guard let self, self.coordinator.generation == epoch else { return }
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
    guard session === arView.session else { return }
    interrupted()
  }
  func sessionInterruptionEnded(_ session: ARSession) {
    Self.logger.notice("AR interruption ended; waiting for tracking recovery")
  }
  func sessionShouldAttemptRelocalization(_ session: ARSession) -> Bool {
    true
  }
  func session(_ session: ARSession, didFailWithError error: Error) {
    guard session === arView.session else { return }
    interrupted()
    message.text = "Kamera neu starten und Boden scannen"
  }
  func session(_ session: ARSession, didAdd anchors: [ARAnchor]) { if session === arView.session { process(anchors) } }
  func session(_ session: ARSession, didUpdate anchors: [ARAnchor]) { if session === arView.session { process(anchors) } }
  func session(_ session: ARSession, didRemove anchors: [ARAnchor]) {
    guard session === arView.session else { return }
    for anchor in anchors {
      if placementPlane?.identifier == anchor.identifier {
        placementCandidate = nil
        placementPlane = nil
        scanGuide.resetPlacement()
      }
      meshLastAttempt[anchor.identifier] = nil
      let published = meshSignatures.removeValue(forKey:anchor.identifier) != nil
      let hadPlane = floors.forget(anchor.identifier)
      localMeshes.remove(anchor.identifier)
      dirtyMeshes.remove(anchor.identifier)
      portal.atlas.meshFloors[anchor.identifier] = nil
      meshRevisions.removeValue(forKey: anchor.identifier)
      if hadPlane || published { physics.removeStaticMesh(anchor.identifier) }
    }
    if phase == .ready, missionDirector.hasActiveMission || !missionDirector.offers.isEmpty {
      let playerPos = avatar?.root.position(relativeTo: nil) ?? currentCar?.position ?? .zero
      _ = missionDirector.handleEnvironmentChange(
        playerPosition: playerPos,
        map: district.map,
        obstacles: district.missionObstacles,
        buildings: district.missionBuildings
      )
    }
  }

  private func process(_ anchors: [ARAnchor]) {
    if anchors.contains(where: { ($0 as? ARPlaneAnchor)?.alignment == .horizontal }) {
      floors.discoveredPlane(at:CACurrentMediaTime())
    }
    for anchor in anchors {
      if anchor is ARMeshAnchor, localMeshes.contains(anchor.identifier) { dirtyMeshes.insert(anchor.identifier) }
    }
  }
  private func refreshLocalMeshes(around car: SIMD3<Float>,time: TimeInterval) {
    guard RallyIsolation.enabled("mesh"), hasSceneReconstruction,time >= nextMeshSelection,let frame = arView.session.currentFrame,
          case .normal = frame.camera.trackingState else { return }
    let pressured = time < pressureUntil
    nextMeshSelection = time + (pressured ? 0.55 : 0.18)
    let eye = frame.camera.transform.columns.3
    let back = frame.camera.transform.columns.2
    let ahead = SIMD3<Float>(eye.x - back.x*0.65, district.missionFloorY, eye.z - back.z*0.65)
    let interests = [car] + checkpointRace.trafficObstacles + police.units.map { $0.car.position } + [avatar?.root.position(relativeTo:nil)].compactMap { $0 }
    let nearest = frame.anchors.compactMap { anchor -> (ARMeshAnchor,Float)? in
      guard let mesh = anchor as? ARMeshAnchor else { return nil }
      let p = mesh.transform.columns.3
      let center = SIMD3(p.x,p.y,p.z)
      guard simd_length(center).isFinite else { return nil }
      let primary = min(simd_distance(car,center),simd_distance(ahead,center))
      let secondary = interests.dropFirst().reduce(Float.infinity) { min($0,simd_distance($1,center)) }
      let distance = min(primary,secondary+0.45)
      return distance < (pressured ? 1.8 : 2.4) ? (mesh,distance) : nil
    }.sorted { $0.1 < $1.1 }.prefix(pressured ? 12 : 24)
    let selected = Set(nearest.map { $0.0.identifier })
    for id in localMeshes.subtracting(selected) {
      meshLastAttempt[id] = nil
      meshRevisions.removeValue(forKey:id)
      if meshSignatures.removeValue(forKey:id) != nil { physics.removeStaticMesh(id) }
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
    let transform = anchor.transform
    guard isFiniteTransform(transform), abs(simd_determinant(transform)-1)<0.01 else { return }
    meshRevisions[id] = revision
    let previous = meshSignatures[id]
    let collectFloor = GrandPrixFeature.enabled && CACurrentMediaTime() >= pressureUntil
    let item = DispatchWorkItem { [weak self] in
      var hash = Hasher()
      hash.combine(snapshot.vertices)
      hash.combine(snapshot.faces)
      hash.combine(snapshot.stride)
      hash.combine(snapshot.indexWidth)
      for column in 0..<4 { hash.combine(transform[column]) }
      let signature = hash.finalize()
      var samples = [RallyCell:Float]()
      let sample: ((SIMD3<Float>) -> Void)? = collectFloor ? { p in
        if samples.count<256 { samples[RallyCell(p)] = p.y }
      } : nil
      let decoded = signature == previous ? nil : RallyPerformance.measure("Decode room mesh") {
        snapshot.decode(transform:transform,includeFloor:true,sampleFloor:sample)
      }
      let floorPatch = samples
      DispatchQueue.main.async { [weak self] in
        guard let self else { return }
        guard self.meshRevisions[id] == revision else { self.meshWork[id] = nil; return }
        guard !self.dirtyMeshes.contains(id), let (vertices,indices) = decoded else {
          self.meshWork.removeValue(forKey:id)
          return
        }
        if collectFloor {
          let atlas = self.portal.atlas
          if atlas.meshFloors.count<48 || atlas.meshFloors[id] != nil { atlas.meshFloors[id] = floorPatch }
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
    guard !vertices.isEmpty, vertices.count <= 65536, !indices.isEmpty, indices.count <= 393216,
          indices.count.isMultiple(of:3), indices.allSatisfy({ Int($0) < vertices.count }),
          vertices.allSatisfy({ simd_length_squared($0).isFinite }) else { return }
    let vertexData = vertices.withUnsafeBytes { Data($0) }
    let indexData = indices.withUnsafeBytes { Data($0) }
    physics.replaceStaticMesh(id, vertices: vertexData, indices: indexData)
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

struct RallySupportTrail {
  private var points: [SIMD3<Float>] = []
  mutating func reset() { points.removeAll(keepingCapacity:true) }
  mutating func record(_ point:SIMD3<Float>) {
    guard simd_length(point).isFinite else { return }
    if let last = points.last, simd_distance(last,point) < 0.04 { return }
    if points.count == 12 { points.removeFirst() }
    points.append(point)
  }
  func candidates(near point:SIMD3<Float>) -> [SIMD3<Float>] {
    points.reversed().filter {
      let d = simd_distance($0,point)
      return d >= 0.045 && d <= 0.35 && abs($0.y-point.y) < 0.035
    }
  }
}

enum RallyFloorBreach {
  static func offEdge(previous:Float,current:Float,support:Float,base:Float?) -> Bool {
    // A ramp or a jump can end on the original floor below the takeoff point.
    let floor = min(support,base ?? support)
    return current < previous && current < floor - 0.075
  }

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

  private var gasPressed = false
  private var nosPressed = false
  var requestsNOS: Bool { nosPressed && throttle > 0 }
  private var brakePress: BrakePress = .released
  private var reverseArmed = false

  var isReversing: Bool { brakePress == .reversing }
  var showsReverse: Bool { isReversing || reverseArmed }
  var brake: Float { brakePress == .braking ? 1 : 0 }
  var throttle: Float {
    switch brakePress {
    case .released: return gasPressed ? 1 : 0
    case .braking: return 0
    case .reversing: return -1
    }
  }

  mutating func setGas(pressed: Bool, nos: Bool = false) {
    gasPressed = pressed
    nosPressed = pressed && nos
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

  mutating func observe(standstillHeld: Bool) {
    // Change the label at rest, never the direction of an ongoing press.
    reverseArmed = standstillHeld && !gasPressed && !isReversing
  }
}

enum SteeringInput {
  static func landscape(_ gravity:CMAcceleration, orientation:UIInterfaceOrientation?) -> Double {
    switch orientation {
    case .landscapeLeft: return -gravity.y
    case .landscapeRight: return gravity.y
    default: return gravity.x
    }
  }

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

enum ComicControls {
  static let ink = UIColor(red: 0.08, green: 0.16, blue: 0.19, alpha: 1)
  static let mint = UIColor(red: 0.59, green: 0.83, blue: 0.75, alpha: 1)
  static let lemon = UIColor(red: 0.95, green: 0.81, blue: 0.51, alpha: 1)

  static func lettering(_ size: CGFloat) -> UIFont {
    UIFont(name: "AvenirNext-HeavyItalic", size: size) ?? .systemFont(ofSize: size, weight: .black)
  }

  @MainActor static func outline(_ view: UIView, radius: CGFloat, edge: UIColor) {
    let layer = view.layer
    layer.cornerRadius = radius
    layer.borderWidth = 2.5
    layer.borderColor = edge.cgColor
    layer.shadowColor = ink.cgColor
    layer.shadowRadius = 0
    layer.shadowOpacity = 1
    layer.shadowOffset = CGSize(width: 2, height: 4)
  }
}

private final class RallyCaption: UILabel {
  override var intrinsicContentSize: CGSize {
    let size = super.intrinsicContentSize
    return CGSize(width:size.width+28,height:size.height+8)
  }
  override func drawText(in rect:CGRect) {
    super.drawText(in:rect.insetBy(dx:12,dy:3))
  }
}

// Physical room alignment and logical game worlds are deliberately separate.
// A named marker in the archived coordinate space must appear in a normal
// tracking frame before a saved address can influence gameplay.
private struct RRRoomArchive: Codable, Sendable {
  let id: UUID
  let layout: RallyDistrict.Layout
  let survey: RallyRoomAtlas.Survey
  let alignment: Data

  static func folder(slot:String = RRSlots.current) throws -> URL {
    let fm = FileManager.default
    var folder = try fm.url(for:.applicationSupportDirectory,in:.userDomainMask,
      appropriateFor:nil,create:true).appendingPathComponent(RRSlots.key("RoomRalley-AR-v1",slot:slot),isDirectory:true)
    try fm.createDirectory(at:folder,withIntermediateDirectories:true)
    var flags = URLResourceValues()
    flags.isExcludedFromBackup = true
    try folder.setResourceValues(flags)
    return folder
  }

  static func list(slot:String = RRSlots.current) throws -> [URL] {
    try FileManager.default.contentsOfDirectory(at:folder(slot:slot),includingPropertiesForKeys:[.contentModificationDateKey])
      .filter { $0.pathExtension == "room" && UUID(uuidString:$0.deletingPathExtension().lastPathComponent) != nil }
      .sorted { $0.lastPathComponent < $1.lastPathComponent }
  }

  static func read(_ file:URL) throws -> Self {
    let raw = try Data(contentsOf:file,options:.mappedIfSafe)
    guard raw.count <= 64*1024*1024 else { throw CocoaError(.fileReadTooLarge) }
    let item = try PropertyListDecoder().decode(Self.self,from:raw)
    guard item.id.uuidString == file.deletingPathExtension().lastPathComponent,
      item.layout.valid, item.survey.surfaces.count <= 128, item.survey.heights.count <= 8192, item.survey.doors.count <= 256,
      item.survey.heights.allSatisfy({ (-20000...20000).contains($0.key.x) &&
        (-20000...20000).contains($0.key.z) && abs($0.value) < 1500 })
      else { throw CocoaError(.fileReadCorruptFile) }
    return item
  }

  func write(slot:String) throws {
    let data = try PropertyListEncoder().encode(self)
    guard data.count <= 64*1024*1024 else { throw CocoaError(.fileWriteOutOfSpace) }
    let others = try Self.list(slot:slot).filter { $0.lastPathComponent != id.uuidString+".room" }
    let used = try others.reduce(0) { total,url in
      total + (try url.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? 0)
    }
    guard used + data.count <= 256*1024*1024 else { throw CocoaError(.fileWriteOutOfSpace) }
    try data.write(to: Self.folder(slot:slot).appendingPathComponent(id.uuidString+".room"),
                   options:[.atomic,.completeFileProtection])
  }
}

private extension ArRacingView {
  func chooseRoom(_ notice:String? = nil) {
    guard let host = root.window?.rootViewController else { startSession(); return }
    let own = (try? RRRoomArchive.list()) ?? []
    let files = own + RRSlots.ids.filter { $0 != RRSlots.current }.flatMap { (try? RRRoomArchive.list(slot:$0)) ?? [] }
    guard !files.isEmpty || notice != nil else { startSession(); return }
    let panel = UIAlertController(title:"Meine AR-Welten",
      message:notice ?? "Wähle deine Stadt und scanne den bekannten Bereich. Eine neue Welt hat eine eigene Karte. Punkte und Story bleiben erhalten.",
      preferredStyle:.alert)
    for file in files {
      let date = (try? file.resourceValues(forKeys:[.contentModificationDateKey]))?.contentModificationDate
      let stamp = date.map { DateFormatter.localizedString(from:$0,dateStyle:.short,timeStyle:.short) } ?? ""
      let label = (own.contains(file) ? "Stadt " : "Scan kopieren · ") + String(file.lastPathComponent.prefix(5)) + " · " + stamp
      panel.addAction(UIAlertAction(title:label,style:.default) { [weak self] _ in
        self?.loadRoom(file)
      })
    }
    if !own.isEmpty {
      panel.addAction(UIAlertAction(title:"Raumscan löschen …",style:.destructive) { [weak self] _ in
        self?.deleteRoom(own)
      })
    }
    panel.addAction(UIAlertAction(title:"Neue Welt erstellen",style:.default) { [weak self] _ in
      self?.startSession()
    })
    var top = host
    while let next = top.presentedViewController { top = next }
    top.present(panel,animated:true)
  }

  func deleteRoom(_ own:[URL]) {
    guard let host = root.window?.rootViewController else { return }
    let list = UIAlertController(title:"Scan endgültig löschen?",
      message:"Die Raumkarte, lokale Texturen und abgeleitete Kurse dieses Spielstands werden gelöscht. Rennpunkte bleiben erhalten.",preferredStyle:.alert)
    for url in own {
      guard let id = UUID(uuidString:url.deletingPathExtension().lastPathComponent) else { continue }
      list.addAction(UIAlertAction(title:"Stadt "+String(id.uuidString.prefix(5))+" löschen",style:.destructive) { [weak self] _ in
        do {
          let fm = FileManager.default
          let files = try RallyWorldStore.local().files()
          for file in files where file.lastPathComponent.hasSuffix("-"+id.uuidString+".json") {
            try fm.removeItem(at:file)
          }
          let folder = try fm.url(for:.applicationSupportDirectory,in:.userDomainMask,
            appropriateFor:nil,create:false).appendingPathComponent(RRSlots.key("GrandPrix-v3"))
          if fm.fileExists(atPath:folder.path) {
            for file in try fm.contentsOfDirectory(at:folder,includingPropertiesForKeys:nil)
              where UUID(uuidString:file.deletingPathExtension().lastPathComponent) != nil {
              let track = try JSONDecoder().decode(TrackDescriptor.self,from:Data(contentsOf:file))
              if track.room == id { try fm.removeItem(at:file) }
            }
          }
          try fm.removeItem(at:url)
          self?.chooseRoom("Scan gelöscht")
        } catch { self?.chooseRoom("Scan konnte nicht vollständig gelöscht werden") }
      })
    }
    list.addAction(UIAlertAction(title:"Abbrechen",style:.cancel) { [weak self] _ in self?.chooseRoom() })
    host.present(list,animated:true)
  }

  func loadRoom(_ url:URL) {
    message.text = "Stadt laden …"
    Self.roomFiles.async { [weak self] in
      let item = try? RRRoomArchive.read(url)
      DispatchQueue.main.async {
        guard let self, self.root.window != nil else { return }
        guard let item, let map = try? NSKeyedUnarchiver.unarchivedObject(ofClass:ARWorldMap.self,from:item.alignment),
              map.anchors.contains(where:{ $0.name == item.id.uuidString }) else {
          self.chooseRoom("Karte konnte nicht geladen werden. Die gespeicherte Welt bleibt erhalten.")
          return
        }
        self.reuseScanOnly = url.deletingLastPathComponent().lastPathComponent != RRSlots.key("RoomRalley-AR-v1")
        self.pendingRoom = item
        self.roomDeadline = CACurrentMediaTime()+25
        self.startSession(map)
      }
    }
  }

  func alignRoom(_ time:Double) -> Bool {
    guard let room = pendingRoom else { return true }
    if let frame = arView.session.currentFrame, case .normal = frame.camera.trackingState,
       frame.anchors.contains(where:{ $0.name == room.id.uuidString }) {
      if matchedSince == nil { matchedSince = time }
      if time - (matchedSince ?? time) >= 0.6 {
        if !reuseScanOnly {
          district.restoreLayout(room.layout)
          portal.atlas.worldID = room.id
        }
        portal.atlas.restore(room.survey)
        pendingRoom = nil
        matchedSince = nil
        message.text = "Stadt erkannt · Boden scannen"
        return true
      }
    } else { matchedSince = nil }
    message.text = "Bekannte Ecke langsam scannen"
    if time >= roomDeadline {
      pendingRoom = nil
      matchedSince = nil
      displayLink?.invalidate()
      displayLink = nil
      arView.session.pause()
      chooseRoom("Raum nicht erkannt. Versuche es am ursprünglichen Startpunkt oder wähle eine andere Welt.")
    }
    return false
  }

  func checkpointRoom(_ now:Double) {
    guard !savingRoom, now >= nextRoomSave, now >= pressureUntil, phase == .ready,
          !trackingInterrupted, !recovering, let frame = arView.session.currentFrame,
          case .normal = frame.camera.trackingState else { return }
    nextRoomSave = now+2
    portal.atlas.sampleAppearance(frame,view:arView)
    if let car = currentCar { portal.atlas.observe(frame.anchors,base:car.position.y) }
    guard now >= nextArchive, frame.worldMappingStatus == .mapped ||
          frame.worldMappingStatus == .extending else { return }
    let survey = portal.atlas.survey
    guard !survey.heights.isEmpty else { return }
    nextArchive = now+25
    savingRoom = true
    let slot = RRSlots.current
    let id = portal.atlas.worldID
    let layout = district.archiveLayout()
    arView.session.getCurrentWorldMap { [weak self] map,_ in
      var saved = false
      if let map {
        // Never archive temporary game entities or reconstructed mesh anchors.
        map.anchors = [ARAnchor(name:id.uuidString,transform:matrix_identity_float4x4)]
        if let bytes = try? NSKeyedArchiver.archivedData(withRootObject:map,requiringSecureCoding:true) {
          do {
            try RRRoomArchive(id:id,layout:layout,survey:survey,alignment:bytes).write(slot:slot)
            saved = true
          } catch { saved = false }
        }
      }
      let success = saved
      DispatchQueue.main.async {
        guard let self, self.portal.atlas.worldID == id else { return }
        self.savingRoom = false
        if !success { self.nextArchive = CACurrentMediaTime()+5 }
        if !success || !self.roomSaved {
          self.portal.message(success ? "Stadt lokal gespeichert" : "Speichern fehlgeschlagen")
        }
        self.roomSaved = success
      }
    }
  }
}
