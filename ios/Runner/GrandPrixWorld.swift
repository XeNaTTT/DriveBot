import Foundation
import RealityKit
import UIKit

@MainActor final class GrandPrixWorld {
  private let store: GrandPrixController
  private let directory: URL
  private var worker: Task<Void,Never>?
  private var next = 0.0
  private var nextTargetCheck = 0.0
  private var capturedCells = 0
  private var generation = UUID()
  private var destination: SIMD3<Float>?
  private var visited = [SIMD3<Float>]()
  private var marker: AnchorEntity?
  private var count: Int { state.checkpoint ?? 0 }
  private var descriptor: TrackDescriptor?
  private(set) var guide: SIMD3<Float>?
  var state: GrandPrixCampaign { store.campaign }
  var phone: Bool { state.mission == .phone }
  var ready: Bool { state.phase == .portalReady && descriptor != nil && worker == nil }
  private let label = UILabel()
  private var status = ""
  private let vehicle: String

  init(vehicle: String) throws {
    self.vehicle = vehicle
    store = try GrandPrixController.current(vehicle:vehicle)
    directory = try FileManager.default.url(for:.applicationSupportDirectory,in:.userDomainMask,
      appropriateFor:nil,create:true).appendingPathComponent(RRSlots.key("GrandPrix-v3"))
    if state.phase == .garage || state.phase == .returnToAR {
      try store.update { try $0.advance(to:.arExploration) }
    }
    if state.phase == .results { try returned() }
    if state.phase == .grandPrixFinished { try newCup() }
    if state.drivers[0].vehicle != vehicle { try store.update { try $0.select(vehicle:vehicle) } }
  }

  func accept() throws {
    try store.update { try $0.complete(.phone) }
  }

  private func prepare(_ atlas: RallyRoomAtlas, now: Double) {
    guard worker == nil, now>=next else { return }
    if descriptor != nil && state.phase != .arMission { return }
    next = now+3
    let round = state.round, id = state.tracks[round]
    let floor = atlas.planningFloor()
    let replacing = descriptor != nil
    if replacing && floor.count < capturedCells + max(40,capturedCells/5) { return }
    let room = atlas.worldID, scenery = atlas.landmarks()
    guard floor.count>=4 || state.build == .saved else { return }
    let file = directory.appendingPathComponent(id.uuidString+".json")
    status = "STRECKENBAU 0 %"
    generation = UUID()
    let token = generation
    let report: @Sendable (Int) -> Void = { [weak self] value in
      Task { @MainActor in
        guard let self, self.generation == token, self.worker != nil else { return }
        self.status = "STRECKENBAU \(value) %"
      }
    }
    worker = Task { [weak self] in
      let plan = Task.detached(priority:.utility) { () throws -> TrackDescriptor in
        if !replacing, let bytes = try? Data(contentsOf:file), bytes.count<131072,
           let saved = try? JSONDecoder().decode(TrackDescriptor.self,from:bytes),
           saved.track == id, saved.round == round, TrackValidator.valid(saved) { return saved }
        let samples = floor.map { FloorSample(x:$0.key.x,z:$0.key.z,height:Double($0.value)) }
        var track = try TrackGenerationPipeline.generate(samples,round:round,track:id,cancelled:{ Task.isCancelled },progress:report)
        track.room = room
        track.scenery = scenery
        try Task.checkCancellation()
        let bytes = try JSONEncoder().encode(track)
        report(90)
        try bytes.write(to:file,options:[.atomic,.completeFileProtection])
        let persisted = try JSONDecoder().decode(TrackDescriptor.self,from:Data(contentsOf:file))
        guard TrackValidator.valid(persisted) else { throw GPError.invalidSave }
        return persisted
      }
      defer { self?.worker = nil }
      do {
        let track = try await withTaskCancellationHandler(operation:{ try await plan.value },onCancel:{ plan.cancel() })
        try Task.checkCancellation()
        guard let self, self.state.tracks[self.state.round] == id else { return }
        if self.state.build != .saved {
          try self.store.update { campaign in
            for stage in GPBuild.allCases.dropFirst() { try campaign.processed(stage,track:id) }
          }
        }
        self.capturedCells = floor.count
        self.descriptor = track
        self.status = "STRECKENBAU 100 %"
      } catch { self?.status = "Mehr Boden erkunden" }
    }
  }

  func suspend() { worker?.cancel() }

  func clear(_ coordinator: RallySceneCoordinator) {
    coordinator.remove(marker)
    marker = nil
    guide = nil
    destination = nil
  }

  func tick(root: UIView, view: ARView, portal: RallyWorldPortal, district: RallyDistrict,
            coordinator: RallySceneCoordinator, car: SIMD3<Float>, driving: Bool,
            now: Double, allowed: Bool) {
    if label.superview == nil {
      label.textColor = .white
      label.font = .systemFont(ofSize:13,weight:.bold)
      label.textAlignment = .center
      label.backgroundColor = UIColor.black.withAlphaComponent(0.75)
      label.layer.cornerRadius = 9
      label.clipsToBounds = true
      label.translatesAutoresizingMaskIntoConstraints = false
      root.addSubview(label)
      NSLayoutConstraint.activate([label.centerXAnchor.constraint(equalTo:root.centerXAnchor),
        label.topAnchor.constraint(equalTo:root.safeAreaLayoutGuide.topAnchor,constant:6),
        label.heightAnchor.constraint(equalToConstant:34)])
    }
    district.grandPrixCityOpen = state.step >= 2 && state.phase != .grandPrixFinished
    if state.phase == .grandPrixFinished {
      label.text = "  Grand Prix beendet · Neuer GP an der Telefonzelle  "
      return
    }
    if !phone && allowed { prepare(portal.atlas,now:now) }
    let title = GrandPrixCampaign.titles[state.round]
    let mission = state.mission
    let caption: String
    switch mission {
    case .phone: caption = driving ? "Telefonzelle · Aussteigen" : "Anruf annehmen"
    case .survey: caption = "Erkundung \(count+1)/3"
    case .taxi: caption = count == 0 ? "Fahrgast abholen" : "Fahrgast absetzen"
    case .delivery: caption = count == 0 ? "Paket abholen" : "Paket liefern"
    case .transport: caption = count == 0 ? "Fracht laden" : "Fracht abgeben"
    case .portal: caption = ready ? "Durch das Portal fahren" : "Kurs laden"
    case nil: caption = "Boden erkunden"
    }
    label.text = "  \(title) · \(caption)  \(status)  "
    guard driving, let mission, mission != .phone, mission != .portal else { return }
    if let target = destination, !portal.atlas.connected(target) || !district.permits(target) { clear(coordinator) }
    if destination == nil {
      guard now >= nextTargetCheck else { return }
      nextTargetCheck = now+0.6
      let atlas = portal.atlas
      let taxi = mission == .taxi && count>0
      let point = atlas.storyPoint(district,from:car,excluding:visited,passenger:count==0 && mission != .survey,gate:false,taxi:taxi)
        ?? atlas.storyPoint(district,from:car,excluding:[],passenger:false,gate:false)
      guard let point else { return }
      destination = point
      let anchor = AnchorEntity(world:point)
      let pin = ModelEntity(mesh:.generateBox(size:[0.038,0.07,0.038],cornerRadius:0.012),
        materials:[UnlitMaterial(color:mission == .survey ? .systemMint : .systemOrange)])
      pin.position.y = 0.05
      anchor.addChild(pin)
      coordinator.mount(anchor,in:view)
      marker = anchor
    }
    guard let target = destination else { return }
    guide = portal.atlas.guide(to:target,from:car)
    guard simd_distance(car,target)<0.108 else { return }
    do { try store.update { try $0.reach(mission) } }
    catch { status = "Speichern fehlgeschlagen"; return }
    visited.append(target)
    clear(coordinator)
  }

  func payload(_ source: String) throws -> String {
    guard ready, let descriptor else { throw GPError.invalidState }
    return try store.payload(source,descriptor:descriptor)
  }

  var summary: String { store.summary }

  func event(_ event: String, credit: (String,Int)->Void) throws {
    try store.event(event,credit:credit)
  }

  func returned() throws {
    if state.phase == .results {
      try store.update {
        if $0.history.count == 4 { try $0.advance(to:.grandPrixFinished) }
        else { try $0.advance(to:.returnToAR); try $0.advance(to:.arExploration) }
      }
      descriptor = nil
      status = ""
      visited.removeAll()
    } else { try store.update { try $0.recover() } }
  }

  func newCup() throws {
    try store.update { try $0.restart(vehicle:vehicle); try $0.advance(to:.arExploration) }
  }
}
