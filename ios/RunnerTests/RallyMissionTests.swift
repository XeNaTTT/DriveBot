import Foundation
import simd
import XCTest
@testable import Runner

final class RallyMissionTests: XCTestCase {
  func testFacadeMustClearPickupAndDestination() throws {
    let definition = try XCTUnwrap(RallyMissionCatalog.template(id:"maya.express.easy"))
    let offer = makeOffer(definition:definition,targets:[[0.2,0,0],[-0.2,0,0]])
    XCTAssertTrue(offer.overlaps(.init(min:[0.22,0,0],max:[0.26,0.1,0.04])))
    XCTAssertTrue(offer.overlaps(.init(min:[-0.18,0,0],max:[-0.14,0.1,0.04])))
    XCTAssertFalse(offer.overlaps(.init(min:[0,0,0],max:[0.04,0.1,0.04])))
  }

  func testStallRequiresContinuousBlockedInput() {
    let monitor = RallyStuckMonitor()
    for i in 0..<60 {
      let point = SIMD3<Float>(Float(min(i,30))*0.01,0,0)
      XCTAssertFalse(monitor.sample(point,time:Double(i)/10,requesting:i<30,delay:1.8))
    }
    XCTAssertFalse(monitor.sample(.zero,time:6,requesting:true,delay:1.8))
    let rescues = (70...110).filter {
      monitor.sample(.zero,time:Double($0)/10,requesting:true,delay:1.8)
    }
    XCTAssertEqual(rescues.count,1)
    XCTAssertGreaterThanOrEqual(rescues.first ?? 0,88)
  }

  func testDisconnectedRoomDoesNotIncreaseLocalOffersOrAttractPickup() throws {
    var map = makeMap(cellsX: -2...2, cellsZ: -2...2)
    for x in 4...20 {
      for z in -8...8 {
        let cell = RallyCell(x,z)
        map.observe(cell, floor: 0, time: 0)
        map.observe(cell, floor: 0, time: 0.4)
      }
    }
    let profile = makeProfile(map: map)
    XCTAssertEqual(profile.confirmedCells, 25)
    XCTAssertEqual(RallyRoomDensity.forCells(profile.confirmedCells).maxMissionOffers, 1)
    let edge = try XCTUnwrap(map.scanEdgePosition(near: .zero, floorY: 0))
    XCTAssertTrue(map.isEdgeCell(edge.cell))
    XCTAssertLessThanOrEqual(edge.cell.x, 2)
    XCTAssertNil(map.scanEdgePosition(near: .zero, floorY: 0) { $0.x > 0.3 })
  }

  @MainActor func testStarterKnifeAndFreeRifle() throws {
    var bag = RallyInventory.starter()
    XCTAssertEqual(bag.weapons.map { $0.title }, ["Messer"])
    let knife = try XCTUnwrap(bag.held?.model())
    XCTAssertNotNil(knife.findEntity(named: "blade"))
    let balance = bag.cash
    XCTAssertTrue(bag.pick(.blaster))
    XCTAssertFalse(bag.pick(.blaster))
    XCTAssertEqual(bag.cash, balance)
    XCTAssertEqual(bag.held, .blaster)
  }

  // MARK: - Synthetic Floor Map Helpers

  private func makeMap(cellsX: ClosedRange<Int>, cellsZ: ClosedRange<Int>, floorY: Float = 0) -> RallyFloorMap {
    var map = RallyFloorMap()
    for z in cellsZ {
      for x in cellsX {
        let cell = RallyCell(x, z)
        map.observe(cell, floor: floorY, time: 0.0)
        map.observe(cell, floor: floorY, time: 0.4)
      }
    }
    return map
  }

  private func makeStore() -> (RallyMissionProgressStore, UserDefaults, String) {
    let suite = "rally.mission.tests.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defaults.removePersistentDomain(forName: suite)
    return (RallyMissionProgressStore(defaults: defaults), defaults, suite)
  }

  private func makeDirector() -> (RallyMissionDirector, RallyMissionProgressStore, RallyMissionRewards, String) {
    let (store, _, suite) = makeStore()
    let rewards = RallyMissionRewards(progress: store)
    let director = RallyMissionDirector(progress: store)
    return (director, store, rewards, suite)
  }

  private func makeProfile(
    map: RallyFloorMap,
    buildings: [RallyReachableBuilding] = [],
    obstacles: [RallyObstacleBox] = [],
    slopes: [RallySlopeSample] = [],
    systems: RallyMissionRequiredSystem = [.floorMap, .buildings, .traffic, .police, .race, .stunts, .onFoot]
  ) -> RallyEnvironmentProfile {
    RallyMissionPlacement.analyzeEnvironment(
      origin: .zero,
      floorY: 0,
      map: map,
      obstacles: obstacles,
      blockedCellCount: 2,
      buildings: buildings,
      slopeSamples: slopes,
      availableSystems: systems
    )
  }

  private func sampleBuildings() -> [RallyReachableBuilding] {
    [
      RallyReachableBuilding(index: 0, entry: [0.20, 0, 0.04], center: [0.20, 0, 0.0], isShop: true),
      RallyReachableBuilding(index: 1, entry: [-0.20, 0, 0.04], center: [-0.20, 0, 0.0], isShop: false),
      RallyReachableBuilding(index: 2, entry: [0.04, 0, 0.36], center: [0.04, 0, 0.40], isShop: false),
    ]
  }

  private func makeOffer(definition: RallyMissionDefinition, targets: [SIMD3<Float>], timeLimit: TimeInterval = 60,
                         vehicleID: UUID? = nil, ramp: RallyRampCandidate? = nil,
                         precision: RallyPrecisionLayout? = nil, stuntTarget: Double = 1) -> RallyMissionOffer {
    RallyMissionOffer(
      id: UUID(),
      definition: definition,
      state: .offered,
      markerPosition: targets.first ?? [0.2, 0, 0],
      buildingIndex: 0,
      estimatedDistance: 0.4,
      timeLimit: timeLimit,
      targetPoints: targets,
      targetBuildingIndex: 1,
      targetVehicleID: vehicleID,
      targetVehicleModel: vehicleID != nil ? "Ocean Sedan" : nil,
      targetVehicleColor: vehicleID != nil ? "Silber" : nil,
      raceCourse: nil,
      rampCandidate: ramp,
      rampHint: nil,
      precisionLayout: precision,
      stuntTargetValue: stuntTarget,
      createdAtPlayTime: 0
    )
  }

  // MARK: - 1 & 2: Reachable Offers & Unsuitable Environment

  func test01OfferPlacedOnReachableSurface() {
    let map = makeMap(cellsX: -8...8, cellsZ: -8...8)
    let buildings = sampleBuildings()
    let profile = makeProfile(map: map, buildings: buildings)
    let (director, _, _, suite) = makeDirector()
    defer { UserDefaults().removePersistentDomain(forName: suite) }

    let offers = director.refreshOffers(
      profile: profile,
      map: map,
      playerPosition: .zero,
      vehicleProfile: "compact",
      trafficVehicles: [RallyTrafficVehicleDescriptor(id: UUID(), position: [0.16, 0, -0.16], modelName: "Ocean Sedan", colorName: "Silber")],
      currentJumpRecord: 0.1,
      playTime: 10,
      force: true
    )
    XCTAssertGreaterThan(offers.count, 0)
    XCTAssertLessThanOrEqual(offers.count, 3)
    for offer in offers {
      XCTAssertEqual(offer.state, .offered)
      XCTAssertGreaterThan(offer.timeLimit, 0)
    }
  }

  func test02NoOfferInUnsuitableEnvironment() {
    let emptyMap = RallyFloorMap()
    let profile = makeProfile(map: emptyMap, buildings: [])
    let (director, _, _, suite) = makeDirector()
    defer { UserDefaults().removePersistentDomain(forName: suite) }

    let offers = director.refreshOffers(
      profile: profile,
      map: emptyMap,
      playerPosition: .zero,
      vehicleProfile: "compact",
      trafficVehicles: [],
      currentJumpRecord: 0,
      playTime: 10,
      force: true
    )
    XCTAssertTrue(offers.isEmpty)
  }

  // MARK: - 3 & 4: Single Active Mission & Sequential Objectives

  func test03AtMostOneActiveMainMission() {
    let map = makeMap(cellsX: -8...8, cellsZ: -8...8)
    let profile = makeProfile(map: map, buildings: sampleBuildings())
    let (director, _, _, suite) = makeDirector()
    defer { UserDefaults().removePersistentDomain(forName: suite) }

    let offers = director.refreshOffers(
      profile: profile, map: map, playerPosition: .zero, vehicleProfile: "compact",
      trafficVehicles: [], currentJumpRecord: 0, playTime: 10, force: true
    )
    XCTAssertGreaterThanOrEqual(offers.count, 2)
    XCTAssertTrue(director.acceptOffer(id: offers[0].id, initialVehicleID: UUID()))
    XCTAssertTrue(director.hasActiveMission)
    XCTAssertFalse(director.acceptOffer(id: offers[1].id, initialVehicleID: UUID()))
  }

  func test04ObjectivesProgressSequentially() {
    let (director, _, _, suite) = makeDirector()
    defer { UserDefaults().removePersistentDomain(forName: suite) }

    let def = RallyMissionCatalog.template(id: "maya.express.easy")!
    let offer = makeOffer(definition: def, targets: [[0.2, 0, 0], [-0.2, 0, 0]])
    director.openOfferPreview(id: offer.id) // Not in offers yet; test builder directly
    let steps = director.buildObjectives(for: offer)
    XCTAssertEqual(steps.map(\.kind), [.collectItem, .deliverItem])
  }

  // MARK: - 5, 6, 7, 8, 9: Completion, Once-Only Reward, Race Double-Payout, Cancel, Retry

  func test05And06CompletionAndOnceOnlyReward() {
    let map = makeMap(cellsX: -8...8, cellsZ: -8...8)
    let profile = makeProfile(map: map, buildings: sampleBuildings(), systems: [.floorMap, .buildings])
    let (director, store, rewards, suite) = makeDirector()
    defer { UserDefaults().removePersistentDomain(forName: suite) }

    var paidTotal = 0
    var payoutCalls = 0
    var capturedID = ""
    var capturedResult: RallyMissionResult?

    director.onMissionCompleted = { result, rewardID in
      capturedID = rewardID
      capturedResult = result
      if let record = rewards.payoutMission(result: result, rewardID: rewardID, credit: { _, amount in
        paidTotal += amount
        payoutCalls += 1
        return true
      }) {
        XCTAssertGreaterThan(record.totalAmount, 0)
      }
    }

    let offers = director.refreshOffers(
      profile: profile, map: map, playerPosition: .zero, vehicleProfile: "compact",
      trafficVehicles: [], currentJumpRecord: 0, playTime: 1, force: true
    )
    let delivery = offers.first { $0.definition.kind == .expressDelivery } ?? offers[0]
    XCTAssertTrue(director.acceptOffer(id: delivery.id, initialVehicleID: nil))
    director.completeActiveMission(playTime: 20)
    XCTAssertNotNil(capturedResult)
    XCTAssertEqual(payoutCalls, 1)
    XCTAssertTrue(store.wasRewardPaid(capturedID))

    // Attempt duplicate payout with same reward ID
    let dup = rewards.payoutMission(result: capturedResult!, rewardID: capturedID) { _, _ in
      payoutCalls += 1
      return true
    }
    XCTAssertNil(dup)
    XCTAssertEqual(payoutCalls, 1)
    XCTAssertGreaterThan(paidTotal, 0)
  }

  func test07NoDoubleRaceReward() {
    let map = makeMap(cellsX: -8...8, cellsZ: -8...8)
    let profile = makeProfile(map: map, buildings: sampleBuildings(), systems: [.floorMap, .race])
    let (director, _, _, suite) = makeDirector()
    defer { UserDefaults().removePersistentDomain(forName: suite) }

    let offers = director.refreshOffers(
      profile: profile, map: map, playerPosition: .zero, vehicleProfile: "compact",
      trafficVehicles: [], currentJumpRecord: 0, playTime: 1, force: true
    )
    guard let raceOffer = offers.first(where: { $0.definition.kind == .raceChallenge }) else {
      XCTFail("Expected race challenge offer")
      return
    }
    XCTAssertTrue(director.acceptOffer(id: raceOffer.id, initialVehicleID: nil))
    XCTAssertTrue(director.suppressesStandaloneRaceReward)
  }

  func test08CancelWithoutReward() {
    let map = makeMap(cellsX: -8...8, cellsZ: -8...8)
    let profile = makeProfile(map: map, buildings: sampleBuildings())
    let (director, _, _, suite) = makeDirector()
    defer { UserDefaults().removePersistentDomain(forName: suite) }

    var paid = false
    director.onMissionCompleted = { _, _ in paid = true }

    let offers = director.refreshOffers(
      profile: profile, map: map, playerPosition: .zero, vehicleProfile: "compact",
      trafficVehicles: [], currentJumpRecord: 0, playTime: 1, force: true
    )
    XCTAssertTrue(director.acceptOffer(id: offers[0].id, initialVehicleID: nil))
    XCTAssertTrue(director.cancelActiveMission())
    XCTAssertFalse(director.hasActiveMission)
    XCTAssertFalse(paid)
  }

  func test09RetryAfterFailure() {
    let map = makeMap(cellsX: -8...8, cellsZ: -8...8)
    let profile = makeProfile(map: map, buildings: sampleBuildings())
    let (director, _, _, suite) = makeDirector()
    defer { UserDefaults().removePersistentDomain(forName: suite) }

    let offers = director.refreshOffers(
      profile: profile, map: map, playerPosition: .zero, vehicleProfile: "compact",
      trafficVehicles: [], currentJumpRecord: 0, playTime: 1, force: true
    )
    XCTAssertTrue(director.acceptOffer(id: offers[0].id, initialVehicleID: nil))
    director.failActiveMission(reason: .timeExpired, playTime: 30)
    XCTAssertFalse(director.hasActiveMission)
    XCTAssertTrue(director.lastResult?.canRetry ?? false)
    XCTAssertTrue(director.retryLastMission(initialVehicleID: nil))
    XCTAssertTrue(director.hasActiveMission)
  }

  // MARK: - 10 & 11: Tracking Pause & Unreachable Objective

  func test10PauseOnTrackingLossFreezesCountdown() {
    let map = makeMap(cellsX: -8...8, cellsZ: -8...8)
    let profile = makeProfile(map: map, buildings: sampleBuildings())
    let (director, _, _, suite) = makeDirector()
    defer { UserDefaults().removePersistentDomain(forName: suite) }

    let offers = director.refreshOffers(
      profile: profile, map: map, playerPosition: .zero, vehicleProfile: "compact",
      trafficVehicles: [], currentJumpRecord: 0, playTime: 1, force: true
    )
    XCTAssertTrue(director.acceptOffer(id: offers[0].id, initialVehicleID: nil))
    let before = director.activeMission?.elapsedActiveTime ?? 0
    director.tick(RallyMissionTelemetry(playTime: 2, dt: 0.2, position: .zero, trackingNormal: false))
    director.tick(RallyMissionTelemetry(playTime: 10, dt: 0.2, position: .zero, trackingNormal: false))
    XCTAssertEqual(director.activeMission?.state, .paused)
    XCTAssertEqual(director.activeMission?.elapsedActiveTime, before)
    director.tick(RallyMissionTelemetry(playTime: 10.1, dt: 0.05, position: .zero, trackingNormal: true))
    XCTAssertEqual(director.activeMission?.state, .active)
  }

  func test11UnreachableObjectiveRelocatesOrCancelsFairly() {
    let map = makeMap(cellsX: -8...8, cellsZ: -8...8)
    let profile = makeProfile(map: map, buildings: sampleBuildings())
    let (director, _, _, suite) = makeDirector()
    defer { UserDefaults().removePersistentDomain(forName: suite) }

    let offers = director.refreshOffers(
      profile: profile, map: map, playerPosition: .zero, vehicleProfile: "compact",
      trafficVehicles: [], currentJumpRecord: 0, playTime: 1, force: true
    )
    XCTAssertTrue(director.acceptOffer(id: offers[0].id, initialVehicleID: nil))
    let emptyMap = RallyFloorMap()
    let kept = director.handleEnvironmentChange(playerPosition: .zero, map: emptyMap, obstacles: [], buildings: [])
    XCTAssertFalse(kept)
    XCTAssertFalse(director.hasActiveMission)
  }

  // MARK: - 12, 13, 14: Vehicle Switch, Vehicle ID, Building Interaction

  func test12And13VehicleSwitchAndTargetVehicleID() {
    let map = makeMap(cellsX: -8...8, cellsZ: -8...8)
    let targetCarID = UUID()
    let wrongCarID = UUID()
    let profile = makeProfile(map: map, buildings: sampleBuildings(), systems: [.floorMap, .traffic])
    let (store, _, suite) = makeStore()
    defer { UserDefaults().removePersistentDomain(forName: suite) }
    let director = RallyMissionDirector(
      generator: RallyMissionGenerator(catalog: [RallyMissionCatalog.template(id: "rico.acquisition.medium")!]),
      progress: store
    )

    let offers = director.refreshOffers(
      profile: profile, map: map, playerPosition: .zero, vehicleProfile: "compact",
      trafficVehicles: [RallyTrafficVehicleDescriptor(id: targetCarID, position: [0.16, 0, 0.16], modelName: "Ocean Sedan", colorName: "Silber")],
      currentJumpRecord: 0, playTime: 1, force: true
    )
    guard let acq = offers.first(where: { $0.definition.kind == .vehicleAcquisition }) else {
      XCTFail("Expected vehicle acquisition offer")
      return
    }
    XCTAssertEqual(acq.targetVehicleID, targetCarID)
    XCTAssertTrue(director.acceptOffer(id: acq.id, initialVehicleID: wrongCarID))
    // Driving wrong car must NOT complete acquireVehicle
    director.tick(RallyMissionTelemetry(playTime: 2, dt: 0.05, position: [0.16, 0, 0.16], vehicleID: wrongCarID))
    XCTAssertEqual(director.activeMission?.currentObjectiveIndex, 0)
    // Driving exact target vehicle ID MUST advance
    director.tick(RallyMissionTelemetry(playTime: 2.1, dt: 0.05, position: [0.16, 0, 0.16], vehicleID: targetCarID))
    XCTAssertEqual(director.activeMission?.currentObjectiveIndex, 1)
    XCTAssertTrue(director.activeMission?.switchedVehicle ?? false)
  }

  func test14BuildingInteractionForCashTransport() {
    let def = RallyMissionCatalog.template(id: "frankie.cash.medium")!
    let offer = makeOffer(definition: def, targets: [[0.2, 0, 0], [-0.2, 0, 0]])
    let steps = RallyMissionDirector().buildObjectives(for: offer)
    XCTAssertEqual(steps.map(\.kind), [.driveToLocation, .exitVehicle, .enterBuilding, .enterVehicle, .escapePolice, .deliverItem])
  }

  // MARK: - 15, 16, 17, 18: Path Time Limit, Real Stunt, Teleport, Reset

  func test15TimeLimitFromDrivablePath() {
    let short = RallyMissionPlacement.computeTimeLimit(pathLength: 0.3, vehicleProfile: "sport", turnCount: 1, obstacleCount: 0, difficulty: .easy)
    let long = RallyMissionPlacement.computeTimeLimit(pathLength: 2.0, vehicleProfile: "pickup", turnCount: 6, obstacleCount: 4, difficulty: .easy)
    XCTAssertGreaterThan(long, short)
    XCTAssertGreaterThanOrEqual(short, 18)
  }

  func test16StuntGoalRequiresRealManoeuvre() {
    let map = makeMap(cellsX: -8...8, cellsZ: -8...8)
    let profile = makeProfile(map: map, buildings: [], systems: [.floorMap, .stunts])
    let (store, _, suite) = makeStore()
    defer { UserDefaults().removePersistentDomain(forName: suite) }
    let director = RallyMissionDirector(
      generator: RallyMissionGenerator(catalog: [RallyMissionCatalog.template(id: "valentina.stunt.drift")!]),
      progress: store
    )

    let offers = director.refreshOffers(
      profile: profile, map: map, playerPosition: .zero, vehicleProfile: "compact",
      trafficVehicles: [], currentJumpRecord: 0, playTime: 1, force: true
    )
    guard let drift = offers.first(where: { $0.definition.stuntVariant == .controlledDrift }) else {
      XCTFail("Expected drift challenge")
      return
    }
    XCTAssertTrue(director.acceptOffer(id: drift.id, initialVehicleID: nil))
    director.tick(RallyMissionTelemetry(playTime: 2, dt: 0.05, position: .zero, stuntDriftDistance: 0.01))
    XCTAssertTrue(director.hasActiveMission)
    director.tick(RallyMissionTelemetry(playTime: 2.1, dt: 0.05, position: [0.01, 0, 0], stuntDriftDistance: 0.30))
    XCTAssertFalse(director.hasActiveMission)
  }

  func test17NoCompletionByTeleportation() {
    let map = makeMap(cellsX: -8...8, cellsZ: -8...8)
    let profile = makeProfile(map: map, buildings: sampleBuildings(), systems: [.floorMap, .buildings])
    let (director, _, _, suite) = makeDirector()
    defer { UserDefaults().removePersistentDomain(forName: suite) }

    let offers = director.refreshOffers(
      profile: profile, map: map, playerPosition: .zero, vehicleProfile: "compact",
      trafficVehicles: [], currentJumpRecord: 0, playTime: 1, force: true
    )
    XCTAssertTrue(director.acceptOffer(id: offers[0].id, initialVehicleID: nil))
    director.tick(RallyMissionTelemetry(playTime: 1.0, dt: 0.05, position: .zero))
    // Sudden 2.5 m teleport in 50 ms must be flagged & ignored
    director.tick(RallyMissionTelemetry(playTime: 1.05, dt: 0.05, position: [2.5, 0, 0]))
    XCTAssertTrue(director.activeMission?.cheatFlagged ?? false)
  }

  func test18NoRewardAfterVehicleReset() {
    let map = makeMap(cellsX: -8...8, cellsZ: -8...8)
    let profile = makeProfile(map: map, buildings: sampleBuildings())
    let (director, _, _, suite) = makeDirector()
    defer { UserDefaults().removePersistentDomain(forName: suite) }

    var paid = false
    director.onMissionCompleted = { _, _ in paid = true }

    let offers = director.refreshOffers(
      profile: profile, map: map, playerPosition: .zero, vehicleProfile: "compact",
      trafficVehicles: [], currentJumpRecord: 0, playTime: 1, force: true
    )
    XCTAssertTrue(director.acceptOffer(id: offers[0].id, initialVehicleID: nil))
    director.notifyVehicleReset()
    director.completeActiveMission(playTime: 5)
    XCTAssertFalse(paid)
  }

  // MARK: - 19, 20, 21: Giver Levels, Missing Systems, Cleanup

  func test19GiverProgressionLevels() {
    let (store, _, suite) = makeStore()
    defer { UserDefaults().removePersistentDomain(forName: suite) }
    let def = RallyMissionCatalog.template(id: "maya.express.easy")!
    XCTAssertEqual(store.level(for: .maya), 1)
    for _ in 0..<3 { store.recordCompletion(definition: def, cosmeticID: nil) }
    XCTAssertEqual(store.level(for: .maya), 2)
    for _ in 0..<5 { store.recordCompletion(definition: def, cosmeticID: nil) }
    XCTAssertEqual(store.level(for: .maya), 3)
  }

  func test20UnavailablePoliceHidesGetawayMissions() {
    let map = makeMap(cellsX: -8...8, cellsZ: -8...8)
    let profile = makeProfile(map: map, buildings: sampleBuildings(), systems: [.floorMap, .buildings])
    let (director, _, _, suite) = makeDirector()
    defer { UserDefaults().removePersistentDomain(forName: suite) }

    let offers = director.refreshOffers(
      profile: profile, map: map, playerPosition: .zero, vehicleProfile: "compact",
      trafficVehicles: [], currentJumpRecord: 0, playTime: 1, force: true
    )
    XCTAssertFalse(offers.contains { $0.definition.kind == .getawayDriver })
  }

  func test21TemporaryEntityCleanupTriggeredOnFinish() {
    let map = makeMap(cellsX: -8...8, cellsZ: -8...8)
    let profile = makeProfile(map: map, buildings: sampleBuildings())
    let (director, _, _, suite) = makeDirector()
    defer { UserDefaults().removePersistentDomain(forName: suite) }

    var cleanups = 0
    director.onMissionCleanup = { _ in cleanups += 1 }
    let offers = director.refreshOffers(
      profile: profile, map: map, playerPosition: .zero, vehicleProfile: "compact",
      trafficVehicles: [], currentJumpRecord: 0, playTime: 1, force: true
    )
    XCTAssertTrue(director.acceptOffer(id: offers[0].id, initialVehicleID: nil))
    _ = director.cancelActiveMission()
    XCTAssertEqual(cleanups, 1)
    XCTAssertEqual(director.cleanupCount, 1)
  }

  // MARK: - 22, 23, 24, 25: World Events Limit, Memory Bound, Persistence, Taxi/Ramp

  func test22SpontaneousWorldEventLimitsAndSuppression() {
    let map = makeMap(cellsX: -8...8, cellsZ: -8...8)
    let profile = makeProfile(map: map, buildings: sampleBuildings())
    let events = RallyWorldEventDirector()
    // Suppressed during active mission or pursuit
    for _ in 0..<1200 {
      events.tick(dt: 0.1, playerPosition: .zero, profile: profile,
                  hasActiveMission: true, raceActive: false, wantedStars: 0, visitingBuilding: false, trackingNormal: true)
    }
    XCTAssertNil(events.activeEvent)
    // Allowed during free roam after cooldown
    for _ in 0..<20 {
      events.tick(dt: 0.1, playerPosition: .zero, profile: profile,
                  hasActiveMission: false, raceActive: false, wantedStars: 0, visitingBuilding: false, trackingNormal: true)
    }
    XCTAssertNotNil(events.activeEvent)
    XCTAssertEqual(events.spawnedCount, 1)
  }

  func test23RepeatCyclesStayBounded() {
    let (store, _, suite) = makeStore()
    defer { UserDefaults().removePersistentDomain(forName: suite) }
    let def = RallyMissionCatalog.template(id: "rico.roadside.easy")!
    for i in 0..<320 {
      store.markRewardPaid("reward-\(i)")
      store.recordCompletion(definition: def, cosmeticID: nil)
    }
    XCTAssertLessThanOrEqual(store.snapshot.paidRewardIDs.count, RallyMissionConfiguration.default.maxRewardHistory)
    XCTAssertLessThanOrEqual(store.recentTemplateIDs.count, RallyMissionConfiguration.default.maxRecentTemplateHistory)
  }

  func test24PersistenceAcrossStoreReload() {
    let suite = "rally.mission.persist.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    let def = RallyMissionCatalog.template(id: "maya.treasure.rim")!
    let storeA = RallyMissionProgressStore(defaults: defaults)
    storeA.recordCompletion(definition: def, cosmeticID: "wheel.gold_spoke")
    storeA.markRewardPaid("r-42")

    let storeB = RallyMissionProgressStore(defaults: defaults)
    XCTAssertEqual(storeB.totalCompleted, 1)
    XCTAssertTrue(storeB.wasRewardPaid("r-42"))
    XCTAssertTrue(storeB.unlockedCosmetics.contains("wheel.gold_spoke"))
  }

  func test25TaxiTipAndRampDetection() {
    var rating = RallyTaxiRating(hardCollisions: 0, rollovers: 0, damageTaken: 0, targetDuration: 45, actualDuration: 30)
    XCTAssertEqual(rating.tip(), 300)
    rating.hardCollisions = 2
    rating.rollovers = 1
    XCTAssertLessThan(rating.tip(), 100)

    let map = makeMap(cellsX: -8...8, cellsZ: -8...8)
    let rampSample = RallySlopeSample(position: [0.1, 0.03, 0.1], normal: simd_normalize(SIMD3<Float>(0, 0.92, -0.39)), area: 0.02, verifiedApproach: true, verifiedLanding: true)
    let candidate = RallyMissionPlacement.analyzeRamp(samples: [rampSample], map: map, obstacles: [])
    XCTAssertNotNil(candidate)
  }

  func test26SmallRoomReceivesFewerMissionOffersThanLargeRoom() {
    let smallMap = makeMap(cellsX: -3...3, cellsZ: -3...3) // 49 cells (compact)
    let largeMap = makeMap(cellsX: -8...8, cellsZ: -8...8) // 289 cells (large)
    let buildings = sampleBuildings()
    let smallProfile = makeProfile(map: smallMap, buildings: buildings)
    let largeProfile = makeProfile(map: largeMap, buildings: buildings)

    let (smallDirector, _, _, smallSuite) = makeDirector()
    let (largeDirector, _, _, largeSuite) = makeDirector()
    defer {
      UserDefaults().removePersistentDomain(forName: smallSuite)
      UserDefaults().removePersistentDomain(forName: largeSuite)
    }

    let smallOffers = smallDirector.refreshOffers(
      profile: smallProfile,
      map: smallMap,
      playerPosition: .zero,
      vehicleProfile: "compact",
      trafficVehicles: [],
      currentJumpRecord: 0.1,
      playTime: 10,
      force: true
    )
    let largeOffers = largeDirector.refreshOffers(
      profile: largeProfile,
      map: largeMap,
      playerPosition: .zero,
      vehicleProfile: "compact",
      trafficVehicles: [],
      currentJumpRecord: 0.1,
      playTime: 10,
      force: true
    )
    XCTAssertLessThanOrEqual(smallOffers.count, 1)
    XCTAssertGreaterThanOrEqual(largeOffers.count, 2)
    XCTAssertLessThanOrEqual(largeOffers.count, 3)
  }
}
