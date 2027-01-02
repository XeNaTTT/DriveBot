import ARKit
import CoreMotion
import Flutter
import DriveBotJolt
import RealityKit
import simd
import UIKit
import XCTest
@testable import Runner

class RunnerTests: XCTestCase {
  @MainActor func testGameSlotAndStoryOrder() throws {
    let name = UUID().uuidString
    let defaults = try XCTUnwrap(UserDefaults(suiteName:name))
    defer { defaults.removePersistentDomain(forName:name) }
    let record = RallyBest(chapter:nil,value:800,vehicle:"",upgrades:[],date:Date())
    defaults.set(try JSONEncoder().encode(["total":record]),forKey:"rally.personal.v1")
    XCTAssertEqual(RRSlots.score(name,defaults:defaults),0)
    XCTAssertEqual(RRSlots.score("original",defaults:defaults),800)
    var story = RallyStoryProgress()
    XCTAssertFalse(story.cityUnlocked)
    XCTAssertFalse(story.canRace(completed:1))
    _ = story.apply(.start)
    for _ in 0..<3 { _ = story.apply(.signal) }
    XCTAssertTrue(story.cityUnlocked)
    _ = story.apply(.pickup)
    _ = story.apply(.delivery)
    for _ in 0..<5 { _ = story.apply(.gate) }
    _ = story.apply(.arrival)
    XCTAssertFalse(story.canRace(completed:0))
    XCTAssertTrue(story.canRace(completed:1))
  }

  @MainActor func testRoomSurveyAndStreetRoundTrip() throws {
    let c = RallyCell(2,-3)
    let survey = RallyRoomAtlas.Survey(heights:[c:0.25],doors:[c],surfaces:[])
    let data = try PropertyListEncoder().encode(survey)
    let atlas = RallyRoomAtlas()
    atlas.restore(try PropertyListDecoder().decode(RallyRoomAtlas.Survey.self,from:data))
    XCTAssertEqual(atlas.point(c),c.point(0.25))
    XCTAssertFalse(atlas.connected(c.point(0.25)))
    var layout = RallyDistrict.Layout()
    layout.streets = [RallyNeighborhood(cell:c,floor:0.25,ordinal:0)]
    layout.collected.insert("0/1")
    let bytes = try PropertyListEncoder().encode(layout)
    let restored = try PropertyListDecoder().decode(RallyDistrict.Layout.self,from:bytes)
    XCTAssertTrue(restored.valid)
    XCTAssertEqual(restored.streets.first?.lots,layout.streets.first?.lots)
    XCTAssertTrue(restored.collected.contains("0/1"))
  }

  func testDifferentCitiesShareFloorWithoutOverwriting() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:dir) }
    let store = RallyWorldStore(directory:dir)
    let first = UUID()
    for id in [first,UUID(),first] {
      let map = RallyWorldStore.MapData(cells:[[0,0]],points:10,surfaces:[],worldID:id)
      try store.save(String(decoding:try JSONEncoder().encode(map),as:UTF8.self))
    }
    XCTAssertEqual(try store.files().count,2)
  }

  @MainActor func testFlutterSurfaceDoesNotMountUntilAttachedAndSized() {
    XCTAssertFalse(RallySurfaceHost.usable(.zero))
    XCTAssertFalse(RallySurfaceHost.usable(CGSize(width: CGFloat.nan,height: 100)))
    XCTAssertFalse(RallySurfaceHost.usable(CGSize(width: 100,height: CGFloat.infinity)))
    XCTAssertTrue(RallySurfaceHost.usable(CGSize(width: 840,height: 390)))
    let host = RallySurfaceHost(frame:.zero) { _ in
      preconditionFailure("Detached platform view started RealityKit")
    }
    host.frame = CGRect(x:0,y:0,width:840,height:390)
    host.layoutIfNeeded()
    XCTAssertTrue(host.subviews.isEmpty)
  }

  @MainActor func testRocketTrailRecyclesAndExpires() {
    let parent = Entity()
    let trail = RallyTrail(smoke:true,capacity:4,lifetime:3)
    for _ in 0..<20 { trail.emit(at:.zero,in:parent,time:1) }
    trail.tick(3.9)
    XCTAssertEqual(parent.children.count,4)
    trail.tick(4)
    XCTAssertEqual(parent.children.count,0)
  }

  func testRallyFloorClassification() {
    typealias Surface = ARPlaneAnchor.Classification
    XCTAssertTrue(RallyFloorColliders.accepts(.floor,height:0.08,base:0))
    XCTAssertTrue(RallyFloorColliders.accepts(.none(.unknown),height:0.025,base:0))
    XCTAssertFalse(RallyFloorColliders.accepts(.none(.unknown),height:0.3,base:0))
    XCTAssertFalse(RallyFloorColliders.accepts(.table,height:0.01,base:0))
    XCTAssertTrue(Surface.floor.isRallyFloor(allowUnclassified: false))
    for surface in [Surface.none(.unknown), .none(.undetermined), .none(.notAvailable)] {
      XCTAssertTrue(surface.isRallyFloor())
      XCTAssertFalse(surface.isRallyFloor(allowUnclassified: false))
    }
    for surface in [Surface.wall, .table, .seat, .ceiling, .door, .window] {
      XCTAssertFalse(surface.isRallyFloor())
    }
  }

  @MainActor func testSpeedometerSwitchesBetweenDrivingAndWalking() {
    let hud = RallySpeedometer(frame:.zero)
    hud.showSpeed(1,text:RallyWalking.speedText(1),damage:42,wings:true)
    XCTAssertEqual(hud.intrinsicContentSize,CGSize(width:112,height:112))
    XCTAssertEqual(hud.accessibilityValue,"3.6 km/h, Schaden 42 %, Glider Wings installiert")
    hud.showInventory(cash:250,item:"Gewehr")
    XCTAssertEqual(hud.intrinsicContentSize.height,46)
    XCTAssertEqual(hud.accessibilityValue,"250 Dollar, Gewehr")
    hud.showSpeed(0,text:RallyWalking.speedText(0),damage:0,wings:false)
    XCTAssertEqual(hud.accessibilityValue,"0.0 km/h, Schaden 0 %")
  }

  @MainActor func testSceneRejectsLateAndNestedWork() {
    let owner = RallySceneCoordinator()
    var applied = [Int]()
    for i in 0..<100 {
      let late: @MainActor (Int) -> Void = owner.delivery("step") { applied.append($0) }
      late(i)
      owner.invalidate()
      late(i)
      owner.frame(time:Double(i)) {
        owner.frame(time:Double(i)) { XCTFail("reentrant frame") }
      }
      XCTAssertEqual(owner.pendingCount,0)
    }
    for i in 0..<50 {
      owner.submit("step",generation:owner.generation) { applied.append(i) }
    }
    owner.frame(time:101) {}
    XCTAssertEqual(applied,[49])
    owner.submit("a",generation:owner.generation) { [weak owner] in owner?.invalidate() }
    owner.submit("b",generation:owner.generation) { XCTFail("stale batch") }
    owner.frame(time:102) { XCTFail("invalidated update") }
  }

  @MainActor func testSceneReleasesAnchorsAndDepartedDrivers() throws {
    let view = ARView(frame:.zero,cameraMode:.nonAR,automaticallyConfigureSession:false)
    let owner = RallySceneCoordinator()
    let fleet = RallyTraffic(coordinator:owner)
    let floor = RallyWalkingSurface(view:view)
    for _ in 0..<12 {
      let anchor = AnchorEntity(world:SIMD3<Float>.zero)
      owner.mount(anchor,in:view)
      for i in 0..<3 {
        XCTAssertTrue(fleet.addFloorStop([Float(i)*0.18,0,0],in:anchor,yaw:0))
      }
      let car = try XCTUnwrap(fleet.cars.first)
      let driver = RallyWalker()
      anchor.addChild(driver.root)
      car.departed = driver
      car.walkingAway = 0.01
      fleet.walkAway(dt:0.02,surface:floor,reconstruction:false,allowed:{ _ in false })
      XCTAssertNil(car.departed)
      XCTAssertNil(driver.root.parent)
      fleet.reset()
      owner.remove(anchor)
      owner.invalidate()
      owner.frame(time:CACurrentMediaTime()+1) {}
      XCTAssertTrue(view.scene.anchors.isEmpty)
      XCTAssertTrue(fleet.cars.isEmpty)
      XCTAssertEqual(owner.pendingCount,0)
    }
  }

  @MainActor func testSceneSnapshotSurvivesBridgeMutationAndRejectsDetachedWheel() throws {
    let world = DBJoltWorld()
    installGround(in:world)
    try world.prepareVehicle(at:.zero,heading:0,profile:"offroad")
    let state = world.step(0)
    let frame = RallyPhysicsFrame(state)
    let transform = try XCTUnwrap(frame.chassis?.matrix)
    state.chassis?.rotationW = .nan
    XCTAssertNil(state.chassis?.matrix)
    XCTAssertNotNil(frame.chassis?.matrix)
    let pose = Entity(), visual = Entity()
    pose.addChild(visual)
    let wheels = (0..<4).map { _ in Entity() }
    for wheel in wheels { visual.addChild(wheel) }
    wheels[0].removeFromParent()
    XCTAssertFalse(RallyRenderSystem.apply(frame,wheels:wheels,chassisTransform:transform,pose:pose,visualRoot:visual))
  }

  func testSessionJournalRecoversOnlyForegroundSessionsAndCountsOnce() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:dir) }
    for (state,expected) in [("active","suspected"),("background","lifecycle"),("inactive","lifecycle")] {
      let store = RallySessionJournal(directory:dir), id = UUID()
      try store.prepare()
      try store.begin(id:id,metadata:["build":"1"],active:true,now:1000)
      store.live?.status = state
      try store.flush()
      let next = RallySessionJournal(directory:dir)
      try next.finishInterruptedSessions()
      try next.countIncidents()
      try next.countIncidents()
      XCTAssertEqual(next.read(id)?.outcome,expected)
      XCTAssertEqual(next.read(id)?.needsNotice,state == "active")
    }
    let store = RallySessionJournal(directory:dir)
    XCTAssertEqual(store.incidentCount,1)
    try store.begin(id:UUID(),metadata:[:],active:true,now:2000)
    for i in 0..<1500 { store.live?.append("e",at:Double(i)+2000) }
    XCTAssertEqual(store.live?.events.count,121)
    let id = try XCTUnwrap(store.live?.id)
    try store.close(at:3500)
    try store.finishInterruptedSessions()
    XCTAssertEqual(store.read(id)?.outcome,"normal")
    try store.clear()
    XCTAssertTrue(store.records().isEmpty)
    XCTAssertEqual(store.incidentCount,0)
  }

  func testDiagnosticBurstIsBoundedAndDeletionKeepsLiveMonitoring() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:dir) }
    let store = RallySessionJournal(directory:dir), id = UUID()
    try store.prepare()
    try store.begin(id:id,metadata:["build":"42"],active:true,now:100)
    for i in 0..<600 { store.live?.append("Burst \(i)",at:101) }
    try store.flush()
    XCTAssertEqual(store.read(id)?.events.count,512)
    XCTAssertEqual(store.read(id)?.events.last?.message,"Burst 599")
    try store.clear()
    XCTAssertEqual(store.read(id)?.events.count,0)
    store.live?.append("Neue Ereignisse",at:102)
    try store.flush()
    XCTAssertEqual(store.read(id)?.events.first?.message,"Neue Ereignisse")
  }

  @MainActor func testPressureMonitorRegistersOnceAndCountsEveryDelivery() {
    let center = NotificationCenter()
    let monitor = RallyPressureMonitor(center:center)
    monitor.register(); monitor.register()
    XCTAssertEqual(monitor.observerCount,1)
    for _ in 0..<9 { center.post(name:UIApplication.didReceiveMemoryWarningNotification,object:nil) }
    XCTAssertEqual(monitor.received,9)
  }

  @MainActor func testOpenFloorTrafficDepartsWithoutBuildingsAndObservesLimits() throws {
    let fleet = RallyTraffic(), parent = Entity()
    for i in 0..<3 {
      XCTAssertTrue(fleet.addFloorStop([Float(i)*0.18,0,0],in:parent,yaw:0))
    }
    XCTAssertFalse(fleet.addFloorStop([0.36,0,0],in:parent,yaw:0))
    let car = try XCTUnwrap(fleet.cars.first)
    let start = car.position
    for tick in 0..<250 {
      fleet.advance(dt:0.02,time:Double(tick)*0.02,camera:.zero,obstacles:[],buildings:[],
        publish:{ _,_,_,_ in }) { _,_,_ in true }
    }
    XCTAssertGreaterThan(simd_distance(start,car.position),0.05)
    for i in 3..<48 {
      XCTAssertTrue(fleet.addFloorStop([Float(i)*0.18,0,0],in:parent,yaw:0))
    }
    XCTAssertEqual(fleet.cars.count,RallyTraffic.carLimit)
    XCTAssertFalse(fleet.hasFloorStopCapacity)
    fleet.reset()
    XCTAssertTrue(fleet.cars.isEmpty)
    XCTAssertTrue(parent.children.isEmpty)
    XCTAssertTrue(fleet.hasFloorStopCapacity)
  }

  func testCollisionDamageSmokeAndTerminalState() {
    var damage = RallyCarDamage()
    XCTAssertEqual(damage.percent, 0)
    XCTAssertTrue(damage.hit(at: 0))
    XCTAssertFalse(damage.hit(at: 0.1))
    XCTAssertEqual(damage.smokeLevel, 0)
    for (second, expectedSmoke) in [0, 0, 1, 2, 2].enumerated() {
      XCTAssertTrue(damage.hit(at: Double(second + 1)))
      XCTAssertEqual(damage.smokeLevel, expectedSmoke)
    }
    XCTAssertEqual(damage.percent, 100)
    XCTAssertFalse(damage.hit(at: 10))
  }

  func testImpactSpeedAndExactHealthBoundaries() {
    var slow = RallyCarDamage(), fast = RallyCarDamage()
    XCTAssertFalse(slow.impact(speed:.nan,at:0))
    XCTAssertFalse(slow.impact(speed:.infinity,at:0))
    XCTAssertTrue(slow.impact(speed:0.1,at:1))
    XCTAssertTrue(fast.impact(speed:0.8,at:1))
    XCTAssertGreaterThan(fast.percent,slow.percent)
    var d = RallyCarDamage()
    for (time,amount) in [30,1,29,1,9,1].enumerated() {
      XCTAssertTrue(d.hit(at:Double(time),amount:amount))
      XCTAssertEqual(d.bodyState,["intact","dented","dented","dented","dented","wreck"][time])
      XCTAssertEqual(d.smokeLevel,time < 3 ? 0 : 1)
    }
  }

  func testScanRequiresStableGroundAndResetsAfterLoss() {
    var scan = RallyScanCoverage()
    for _ in 0..<4 { XCTAssertFalse(scan.sample(center:.zero,mask:0x1f)) }
    XCTAssertFalse(scan.sample(center:.zero,mask:0xff))
    XCTAssertFalse(scan.sample(center:[0.2,0,0],mask:0xff))
    XCTAssertFalse(scan.sample(center:[0.2,0,0],mask:0x3f))
    XCTAssertTrue(scan.sample(center:[0.2,0,0],mask:0x3f))
    XCTAssertFalse(scan.sample(center:nil,mask:0xff))
    XCTAssertFalse(scan.sample(center:.zero,mask:0xff))
  }

  func testSprintFatigueRecoveryAndSpeedUnit() {
    var stamina = RallyStamina()
    for _ in 0..<100 { stamina.advance(dt:0.05,running:true) }
    XCTAssertTrue(stamina.exhausted)
    XCTAssertEqual(stamina.level,0)
    stamina.advance(dt:.nan,running:false)
    XCTAssertEqual(stamina.level,0)
    for _ in 0..<160 { stamina.advance(dt:0.05,running:false) }
    XCTAssertFalse(stamina.exhausted)
    XCTAssertEqual(stamina.level,1,accuracy:0.0001)
    XCTAssertEqual(RallyWalking.speedText(1),"3.6 km/h")
  }

  func testSplitGasPedalAndBrakePriority() {
    var pedal = RacingPedals()
    pedal.setGas(pressed:true,nos:true)
    XCTAssertEqual(pedal.throttle,1)
    XCTAssertTrue(pedal.requestsNOS)
    pedal.pressBrake()
    XCTAssertFalse(pedal.requestsNOS)
    pedal.releaseBrake()
    XCTAssertTrue(pedal.requestsNOS)
    pedal.setGas(pressed:true)
    XCTAssertEqual(pedal.throttle,1)
    XCTAssertFalse(pedal.requestsNOS)
    pedal.setGas(pressed:false)
    XCTAssertEqual(pedal.throttle,0)
    XCTAssertFalse(pedal.requestsNOS)
  }

  @MainActor func testRoomBudgetFollowsCameraAndRemainsBounded() {
    let rows = (0..<12).map { RallyNeighborhood(cell:RallyCell($0-6,0),floor:0,ordinal:$0) }
    XCTAssertEqual(RallyDistrict.remainingLots(near:.zero,streets:rows),0)
    XCTAssertEqual(RallyDistrict.remainingLots(near:[4,0,0],streets:rows),36)
    XCTAssertEqual(RallyDistrict.remainingLots(near:[8,0,0],streets:rows+rows+rows),0)
  }

  @MainActor func testRoomDensityScalesBuildingsTrafficAndMissionsWithFloorArea() {
    let compact = RallyRoomDensity.forCells(30)
    let small = RallyRoomDensity.forCells(90)
    let medium = RallyRoomDensity.forCells(180)
    let large = RallyRoomDensity.forCells(360)
    XCTAssertEqual(compact.tier, .compact)
    XCTAssertEqual(small.tier, .small)
    XCTAssertEqual(medium.tier, .medium)
    XCTAssertEqual(large.tier, .large)
    XCTAssertLessThan(compact.localLotCap, small.localLotCap)
    XCTAssertLessThan(small.localLotCap, medium.localLotCap)
    XCTAssertLessThan(medium.localLotCap, large.localLotCap)
    XCTAssertLessThan(compact.streetCarCap, small.streetCarCap)
    XCTAssertLessThan(small.streetCarCap, medium.streetCarCap)
    XCTAssertLessThan(medium.streetCarCap, large.streetCarCap)
    XCTAssertLessThanOrEqual(compact.maxMissionOffers, 1)
    XCTAssertEqual(small.maxMissionOffers, 1)
    XCTAssertEqual(medium.maxMissionOffers, 2)
    XCTAssertEqual(large.maxMissionOffers, 3)
    XCTAssertEqual(RallyRoomDensity.forCells(8).maxMissionOffers, 0)
    let rows = (0..<2).map { RallyNeighborhood(cell:RallyCell($0,0),floor:0,ordinal:$0,count:2) }
    XCTAssertEqual(RallyDistrict.remainingLots(near:.zero,streets:rows,density:compact),0)
    XCTAssertGreaterThan(RallyDistrict.remainingLots(near:.zero,streets:rows,density:large),0)
  }

  func testMemoryGuardHysteresisAndPermanentGrowthFreezeAfterWarning() {
    var guardState = RallyMemoryGuard()
    XCTAssertTrue(guardState.allowCityGrowth)
    XCTAssertTrue(guardState.allowOcclusion)
    XCTAssertEqual(guardState.observe(memoryMB: 900, now: 10), .none)
    XCTAssertTrue(guardState.allowCityGrowth)

    XCTAssertEqual(guardState.observe(memoryMB: 1250, now: 11), .softThrottle)
    XCTAssertFalse(guardState.allowCityGrowth)
    XCTAssertTrue(guardState.allowOcclusion)

    // Inside hysteresis band (1000..<1200) remains throttled
    XCTAssertEqual(guardState.observe(memoryMB: 1100, now: 12), .softThrottle)
    XCTAssertFalse(guardState.allowCityGrowth)

    // Drops below releaseThresholdMB -> recovers
    XCTAssertEqual(guardState.observe(memoryMB: 950, now: 13), .none)
    XCTAssertTrue(guardState.allowCityGrowth)

    // Hard threshold triggers reduction & disables occlusion; cooldown avoids spamming
    XCTAssertEqual(guardState.observe(memoryMB: 1550, now: 20), .hardReduce)
    XCTAssertFalse(guardState.allowOcclusion)
    XCTAssertEqual(guardState.observe(memoryMB: 1560, now: 25), .softThrottle)
    XCTAssertEqual(guardState.observe(memoryMB: 1560, now: 36), .hardReduce)

    // OS memory warning permanently freezes city growth for the remainder of the session
    guardState.recordMemoryWarning(now: 40)
    XCTAssertEqual(guardState.warningsReceived, 1)
    XCTAssertEqual(guardState.observe(memoryMB: 800, now: 60), .none)
    XCTAssertFalse(guardState.allowCityGrowth)
    XCTAssertFalse(guardState.allowOcclusion)
  }

  func testFloorMapEdgeCellsFindScanBoundaryAndExcludeInterior() throws {
    var map = RallyFloorMap()
    for z in -3...3 {
      for x in -3...3 {
        let cell = RallyCell(x, z)
        map.observe(cell, floor: 0, time: 0.0)
        map.observe(cell, floor: 0, time: 0.5)
      }
    }
    XCTAssertFalse(map.isEdgeCell(RallyCell(0, 0)))
    XCTAssertTrue(map.isEdgeCell(RallyCell(3, 0)))
    XCTAssertTrue(map.isEdgeCell(RallyCell(-3, -3)))
    let edges = map.edgeCells(floorY: 0)
    XCTAssertEqual(edges.count, 24)
    XCTAssertFalse(edges.contains { $0.cell == RallyCell(0, 0) })
    let spot = try XCTUnwrap(map.scanEdgePosition(near: .zero, floorY: 0) { $0.x >= 0 })
    XCTAssertTrue(map.isEdgeCell(spot.cell))
    XCTAssertGreaterThanOrEqual(spot.point.x, 0)
  }

  @MainActor func testPlayerWalkerHasDistinctVisualMarkerUnlikeNPC() {
    let player = RallyWalker(background: false)
    let npc = RallyWalker(background: true)
    XCTAssertNotNil(player.root.findEntity(named: "player.marker"))
    XCTAssertNotNil(player.root.findEntity(named: "player.ring"))
    XCTAssertNotNil(player.root.findEntity(named: "player.pip"))
    XCTAssertNil(npc.root.findEntity(named: "player.marker"))
  }

  func testVehicleAccessAroundBodyAndSirenClearance() throws {
    let half = SIMD3<Float>(0.013,0.012,0.025)
    for p:SIMD3<Float> in [[0.03,0,0],[-0.03,0,0],[0,0,0.041],[0,0,-0.041],[0.022,0,0.033]] {
      XCTAssertTrue(StreetMotion.inReach(p,half:half))
    }
    XCTAssertFalse(StreetMotion.inReach([0,0,0.065],half:half))
    XCTAssertFalse(StreetMotion.inReach([0,0.05,0],half:half))
    let lane = RallyPriorityLane(origin:.zero,yaw:0)
    XCTAssertLessThan(try XCTUnwrap(lane.escape(from:[-0.01,0,0.25])).x,0)
    XCTAssertGreaterThan(try XCTUnwrap(lane.escape(from:[0.02,0,0.25])).x,0)
    XCTAssertEqual(lane.escape(from:[0.09,0,0.25]),SIMD3<Float>.zero)
    XCTAssertNil(lane.escape(from:[0,0,-0.20]))
    XCTAssertNil(lane.escape(from:[0,0.1,0.20]))
  }

  @MainActor func testShopUnlocksPreserveFreeWeaponsAndWheelSelection() throws {
    var bag = RallyInventory.starter()
    XCTAssertEqual(bag.held,.sword)
    XCTAssertEqual(bag.weapons,[.sword])
    XCTAssertFalse(bag.purchase(.motorcycle))
    bag.toggleSiren()
    XCTAssertFalse(bag.sirenActive)
    for _ in 0..<8 { bag.collectBill() }
    XCTAssertTrue(bag.purchase(.siren))
    XCTAssertTrue(bag.sirenActive)
    XCTAssertFalse(bag.purchase(.siren))
    bag.toggleSiren()
    XCTAssertFalse(bag.sirenActive)
    XCTAssertTrue(bag.purchase(.motorcycle))
    XCTAssertEqual(bag.cash,0)
    XCTAssertEqual(bag.held,.sword)
    XCTAssertEqual(bag.weapons,[.sword])
    XCTAssertTrue(bag.pick(.blaster))
    XCTAssertEqual(bag.cash,0)
    XCTAssertEqual(bag.held,.blaster)
    XCTAssertEqual(bag.weapons,[.sword,.blaster])
    let wheel = RallyWeaponWheel(frame:CGRect(x:0,y:0,width:650,height:320))
    wheel.present(bag) { item in if let item { bag.select(item) } }
    let buttons = wheel.subviews.compactMap { $0 as? UIButton }
    XCTAssertEqual(buttons.count,3)
    let sword = try XCTUnwrap(buttons.first { $0.accessibilityLabel == RallyItem.sword.title })
    sword.sendActions(for:.touchUpInside)
    XCTAssertEqual(bag.held,.sword)
    bag.select(.rocket)
    XCTAssertEqual(bag.held,.sword)
    XCTAssertNotNil(Bundle.main.url(forResource:"siren",withExtension:"wav",subdirectory:"RallyAssets"))
  }

  @MainActor func testMotorcycleHasTwoVisibleWheelsAndFourJoltContactsAvailable() throws {
    let bike = RallyVehicleVisual.motorcycle()
    XCTAssertEqual(bike.wheels.count,4)
    XCTAssertEqual(bike.wheels.filter { !$0.children.isEmpty }.count,2)
    XCTAssertNotNil(bike.root.findEntity(named:"rider"))
    let world = DBJoltWorld()
    installGround(in:world)
    try world.prepareVehicle(at:.zero,heading:0,profile:"motorcycle")
    world.setPaused(false)
    for _ in 0..<60 { _ = world.step(1.0/60) }
    let state = world.step(1.0/60)
    XCTAssertTrue(state.success)
    XCTAssertEqual(state.wheels.count,4)
    XCTAssertGreaterThan(state.groundedWheelCount,0)
  }

  func testVictoryPaidOncePerRaceIncludingReplay() {
    var bag = RallyInventory.starter()
    let race = UUID()
    for _ in 0..<120 { bag.awardVictory(race) }
    XCTAssertEqual(bag.cash,250)
    bag.awardVictory(UUID())
    XCTAssertEqual(bag.cash,500)
  }

  func testStarterWalletAndOneTimePurchase() {
    var bag = RallyGameWorld().inventory
    XCTAssertEqual(bag.weapons,[.sword])
    XCTAssertEqual(bag.held,.sword)
    for _ in 0..<5 { bag.collectBill() }
    XCTAssertFalse(bag.purchase(.rocket))
    XCTAssertEqual(bag.cash,250)
    bag.collectBill()
    XCTAssertTrue(bag.purchase(.rocket))
    XCTAssertEqual(bag.cash,0)
    XCTAssertEqual(bag.held,.rocket)
    for _ in 0..<6 { bag.collectBill() }
    XCTAssertFalse(bag.purchase(.rocket))
    XCTAssertEqual(bag.cash,300)
  }

  @MainActor func testAngledShopExitAvoidsBlockedSurface() throws {
    let district = RallyDistrict()
    let view = ARView(frame:.zero,cameraMode:.nonAR,automaticallyConfigureSession:false)
    XCTAssertTrue(district.addLot(center:.zero,angle:.pi/4,district:0,kind:0,item:.nos,in:view,install:{ _,_,_ in }))
    let route = RallyVisit(index:0,start:[0,0,0.2],entry:.zero,exit:.zero,began:0)
    var probes = 0
    let exit = district.exitPosition(route) { p in
      probes += 1
      return probes == 1 ? nil : p
    }
    XCTAssertNotEqual(exit,route.start)
    XCTAssertTrue(district.permits(exit))
  }

  @MainActor func testLauncherPickupCyclesAndSurvivesTransfer() {
    var bag = RallyInventory()
    XCTAssertNotNil(RallyItem.rocket.model())
    XCTAssertTrue(bag.pick(.blaster))
    XCTAssertTrue(bag.pick(.rocket))
    XCTAssertFalse(bag.pick(.rocket))
    bag.enterVehicle()
    XCTAssertEqual(bag.held,.rocket)
    bag.cycle()
    XCTAssertEqual(bag.held,.blaster)
    bag.cycle()
    XCTAssertEqual(bag.held,.rocket)
  }

  @MainActor func testRocketHasOneImpactAndResetCancelsFlight() {
    let effects = RallyDestruction(), stage = Entity()
    let destination = SIMD3<Float>(0,0,1)
    effects.launch(from:.zero,to:destination,target:5,stage:stage)
    effects.launch(from:.zero,to:destination,target:6,stage:stage)
    XCTAssertEqual(stage.children.count,1)
    var hits = 0
    effects.tick(time:CACurrentMediaTime()+2) { target,point in
      XCTAssertEqual(target,5)
      XCTAssertEqual(point,destination)
      hits += 1
    }
    XCTAssertEqual(hits,1)
    XCTAssertTrue(stage.children.isEmpty)
    effects.reset()
    effects.launch(from:.zero,to:destination,target:7,stage:stage)
    effects.reset()
    effects.tick(time:CACurrentMediaTime()+3) { _,_ in XCTFail() }
    XCTAssertTrue(stage.children.isEmpty)
  }

  @MainActor func testDemolitionSurvivesStreamingAndPreservesRewardShop() throws {
    let district = RallyDistrict(), effects = RallyDestruction()
    let view = ARView(frame:.zero,cameraMode:.nonAR,automaticallyConfigureSession:false)
    let stage = AnchorEntity(world:SIMD3<Float>.zero)
    view.scene.addAnchor(stage)
    var lengths: [Int] = []
    let install: (UUID,[SIMD3<Float>],[UInt32])->Void = { _,_,i in lengths.append(i.count) }
    XCTAssertTrue(district.addLot(center:.zero,angle:0,district:0,kind:0,item:.rocket,in:view,install:install))
    XCTAssertEqual(district.buildings.count,1)
    XCTAssertTrue(district.addLot(center:[0.094,0,0],angle:0,district:0,kind:1,item:nil,slot:1,floors:7,in:view,install:install))
    XCTAssertEqual(district.buildings.count,2)
    let point = try XCTUnwrap(district.buildings.last?.center)
    let id = try XCTUnwrap(district.colliderIDs.last)
    let index = try XCTUnwrap(district.contactBox(collider:id,point:point))
    XCTAssertEqual(district.rocketTarget(origin:point-[0,0,0.12],direction:[0,0,1],range:1).0,index)
    var retired: [UUID] = []
    XCTAssertTrue(district.demolish(index,at:point,stage:stage,effects:effects,unload:{ retired.append($0) }))
    XCTAssertEqual(retired,[id])
    XCTAssertEqual(lengths,[36,36])
    XCTAssertEqual(stage.children.filter { ($0 as? ModelEntity)?.physicsBody?.mode == .dynamic }.count,12)
    district.updateScenery(camera:[8,0,0],time:1)
    district.updateScenery(camera:.zero,time:2)
    XCTAssertEqual(district.buildings.count,1)
    XCTAssertEqual(district.reward(0),.rocket)
    XCTAssertFalse(district.demolish(0,at:point,stage:stage,effects:effects,unload:{ _ in }))
    effects.tick(time:CACurrentMediaTime()+7) { _,_ in XCTFail() }
    XCTAssertTrue(stage.children.isEmpty)
  }

  func testTrafficStopsAndRestartsWithoutSpeedJumps() {
    var speed: Float = 0
    for _ in 0..<100 { speed = StreetMotion.advance(speed: speed,target: 0.045,dt: 0.02) }
    XCTAssertEqual(speed,0.045,accuracy: 0.00001)
    let slowing = StreetMotion.advance(speed: speed,target: 0,dt: 0.02)
    XCTAssertGreaterThan(slowing,0)
    XCTAssertLessThan(slowing,speed)
    for _ in 0..<100 { speed = StreetMotion.advance(speed: speed,target: 0,dt: 0.02) }
    XCTAssertEqual(speed,0)
    XCTAssertGreaterThan(StreetMotion.advance(speed: speed,target: 0.045,dt: 0.02),0)
  }

  func testStreetRouteDetoursAroundBuilding() {
    let goal = SIMD3<Float>(0.15,0,0)
    let building = BoundingBox(min: [0.05,0,-0.024],max: [0.10,0.04,0.024])
    let route = StreetRoute.plan(from: .zero,to: goal,clearance: 0.008,buildings: [building],obstacles: [])
    XCTAssertEqual(route.last,goal)
    XCTAssertTrue(route.contains { abs($0.z) > 0.032 })
  }

  @MainActor func testFleetOwnershipAndDriverDoor() throws {
    let fleet = RallyTraffic()
    let tile = AnchorEntity(world: SIMD3<Float>.zero)
    fleet.spawn(tile: tile,block: 0,count: 2)
    let car = try XCTUnwrap(fleet.cars.first)
    let door = car.pose.convert(position: car.door, to: nil)
    XCTAssertTrue(fleet.nearby(door) === car)
    XCTAssertNotNil(car.driver)
    for state: StreetControl in [.driving,.reserved,.player] {
      car.control = state
      XCTAssertNil(fleet.nearby(door))
    }
    car.control = .vacant
    XCTAssertTrue(fleet.nearby(door) === car)
    fleet.reset()
    XCTAssertNil(fleet.nearby(door))
  }

  @MainActor func testOffscreenTrafficWaitsRestartsAndParksAtAnotherBay() throws {
    let fleet = RallyTraffic()
    let tile = Entity()
    fleet.spawn(tile: tile,block: 0,count: 1)
    let car = try XCTUnwrap(fleet.cars.first)
    let start = car.position
    var time = 0.0
    func tick(clear: Bool) {
      time += 0.02
      fleet.advance(dt: 0.02,time: time,camera: [10,2,10],obstacles: [],buildings: [],
        publish: { _,_,_,_ in }) { _,_,_ in clear }
    }
    for _ in 0..<150 { tick(clear: false) }
    XCTAssertEqual(car.control,.waiting)
    XCTAssertEqual(car.position,start)
    for _ in 0..<1500 {
      tick(clear: true)
      if car.control == .parked { break }
    }
    XCTAssertEqual(car.control,.parked)
    XCTAssertGreaterThan(simd_distance(start,car.position),0.08)
    let parked = car.position
    car.control = .reserved
    for _ in 0..<100 { tick(clear: true) }
    XCTAssertEqual(car.position,parked)
  }

  func testInstalledUpgradesStayWithCarAcrossRepeatedSwitches() {
    var inventory = RallyInventory()
    XCTAssertTrue(inventory.pick(.nos))
    XCTAssertTrue(inventory.pick(.wings))
    XCTAssertTrue(inventory.pick(.sword))
    inventory.enterVehicle()
    let original = inventory.switchGear(to: RallyInstalledGear())
    inventory.enterVehicle()
    XCTAssertFalse(inventory.wings)
    XCTAssertEqual(inventory.remaining,0)
    XCTAssertTrue(inventory.collected.contains(.sword))
    _ = inventory.switchGear(to: original)
    inventory.enterVehicle()
    XCTAssertTrue(inventory.wings)
    XCTAssertEqual(inventory.remaining,10)
  }

  func testPlacementWithChangingFloorsAndKinematicTraffic() throws {
    let world = DBJoltWorld()
    let floorID = UUID()
    let actors = (0..<14).map { _ in UUID() }
    world.replaceFloor(at:.zero,extent:[1,1],heading:0,identifier:floorID)
    try world.prepareVehicle(at:.zero,heading:0,profile:"compact")
    world.setPaused(false)
    for step in 0..<1200 {
      if step.isMultiple(of:10) {
        let width = step.isMultiple(of:20) ? Float(1.01) : Float(1)
        world.replaceFloor(at:.zero,extent:[width,1],heading:0.01,identifier:floorID)
      }
      for (i,id) in actors.enumerated() {
        if step.isMultiple(of:30) { world.removeStaticMesh(id) }
        world.updateActor(id,center:[Float(i)*0.035,0.008,0.2+0.02*sin(Float(step)*0.04)],
                          halfSize:[0.008,0.006,0.017],heading:0.2)
      }
      let state = world.step(1.0/60)
      XCTAssertTrue(state.success)
      XCTAssertTrue(state.transformsFinite)
      XCTAssertEqual(state.wheels.count,4)
      if step == 1199 { XCTAssertGreaterThan(state.groundedWheelCount,0) }
    }
  }

  func testSparseColliderRetainsTriangleWindingAndCoordinates() {
    var points = (0..<12).map { SIMD3<Float>(Float($0),0,0) }
    var indices: [UInt32] = [8,1,5,5,1,8]
    let original = indices.map { points[Int($0)] }
    RallyMeshSnapshot.compactReferenced(points:&points,indices:&indices)
    XCTAssertEqual(points.count,3)
    XCTAssertEqual(indices.map { points[Int($0)] },original)
  }

  func testMeshFacesRejectInvalidIndicesAndDegenerateGeometry() {
    let points: [SIMD3<Float>] = [.zero,[1,0,0],[0,1,0],[2,0,0],[.infinity,0,0]]
    XCTAssertTrue(RallyMeshSnapshot.validFace(0,1,2,points:points))
    for index: UInt32 in [0,1,3,4,.max] {
      XCTAssertFalse(RallyMeshSnapshot.validFace(0,1,index,points:points))
    }
  }

  func testPackedMeshLastVertexEndsAtBufferBoundary() {
    let coordinates = (0..<192).map { Float($0) }
    coordinates.withUnsafeBytes { bytes in
      XCTAssertEqual(bytes.count, 768)
      XCTAssertEqual(RallyMeshSnapshot.packedVertex(bytes, offset: 63 * 12), SIMD3(189, 190, 191))
    }
  }

  @MainActor func testMiniatureScaleAndBuildingClearances() {
    XCTAssertEqual(RallyScale.metres(6.5), 0.05, accuracy: 0.00001)
    XCTAssertLessThan(RallyScale.metres(1.8), RallyScale.metres(2.1))
    XCTAssertTrue(RallyDistrict.canReach([0.009,0,0], item: .zero))
    XCTAssertFalse(RallyDistrict.canReach([0.011,0,0], item: .zero))
    let far = SIMD3<Float>(1,0,0)
    XCTAssertTrue(RallyDistrict.clearSite(.zero, player: far, car: far, occupied: []))
    XCTAssertFalse(RallyDistrict.clearSite(.zero, player: .zero, car: far, occupied: []))
    XCTAssertFalse(RallyDistrict.clearSite(.zero, player: far, car: far, occupied: [[0.08,0,0]]))
  }

  func testRoomMapRequiresRepeatedSupportAndSkipsBlockedCorridors() throws {
    var map = RallyFloorMap()
    let cell = RallyCell(-3,0)
    map.observe(cell,floor:0,time:0)
    XCTAssertNil(map.floor(cell))
    map.observe(cell,floor:0,time:0.5)
    XCTAssertEqual(map.floor(cell),0)
    let a = cell.point(0), b = RallyCell(3,0).point(0)
    XCTAssertNil(map.path(from:a,to:b,clear:{ _ in true }))
    for z in -4...4 {
      for x in -5...5 {
        map.observe(RallyCell(x,z),floor:0,time:1)
        map.observe(RallyCell(x,z),floor:0,time:2)
      }
    }
    let road = try XCTUnwrap(map.path(from:a,to:b,clear:{ _ in true }))
    XCTAssertEqual(road.first,a)
    XCTAssertEqual(road.last,b)
    XCTAssertGreaterThan(road.count,2)
    for z in -4...4 { map.observe(RallyCell(0,z),floor:nil,time:3) }
    XCTAssertNil(map.path(from:a,to:b,clear:{ _ in true }))
  }

  func testStreetPlansRespectFootprintsAndReservations() {
    var map = RallyFloorMap()
    for x in -8...8 {
      for z in -8...8 {
        for t in [1.0,2.0] { map.observe(RallyCell(x,z),floor:0,time:t) }
      }
    }
    for count in 3...7 {
      let row = RallyNeighborhood(cell:RallyCell(0,0),floor:0,ordinal:1,count:count)
      XCTAssertEqual(row.lots.count,count)
      XCTAssertNotEqual(row.angles.first,row.angles.last)
      XCTAssertTrue(row.fits(map:map,existing:[],available:{ _ in true }))
      XCTAssertFalse(row.fits(map:map,existing:[row],available:{ _ in true }))
      XCTAssertFalse(row.fits(map:map,existing:[],available:{ $0 != row.lots[1] }))
      for i in 1..<count {
        XCTAssertEqual(simd_distance(row.lots[i-1],row.lots[i]),RallyNeighborhood.spacing,accuracy:0.002)
        XCTAssertFalse(row.isShop(i-1) && row.isShop(i))
        func vertex(_ slot:Int,_ k:Int) -> SIMD3<Float> {
          let rotation = simd_quatf(angle:row.angles[slot],axis:[0,1,0])
          return row.lots[slot] + rotation.act(row.paving(slot)[k])
        }
        XCTAssertLessThan(simd_distance(vertex(i-1,2),vertex(i,0)),0.00001)
        XCTAssertLessThan(simd_distance(vertex(i-1,3),vertex(i,1)),0.00001)
      }
    }
    let straight = RallyNeighborhood(cell:RallyCell(0,0),floor:0,ordinal:0,count:5)
    XCTAssertEqual(Set(straight.angles).count,1)
    map.observe(RallyCell(straight.sidewalk(2)),floor:nil,time:3)
    XCTAssertFalse(straight.fits(map:map,existing:[],available:{ _ in true }))
  }

  func testStreetStylesReachAllSeventeenHouseAssets() {
    var variants = Set<Int>()
    for ordinal in 0..<6 {
      let row = RallyNeighborhood(cell:RallyCell(ordinal,0),floor:0,ordinal:ordinal,count:7)
      for i in row.lots.indices {
        let style = row.style(i)
        variants.insert(style.kind*10+style.floors)
      }
    }
    XCTAssertEqual(variants.count,17)
  }

  func testSeededLotsRemainStableWithoutRoadConnections() throws {
    let cell = RallyCell(-7,12)
    let original = RallyNeighborhood(cell:cell,floor:0,ordinal:1)
    let same = RallyNeighborhood(cell:cell,floor:0,ordinal:1)
    XCTAssertEqual(original.lots,same.lots)
    XCTAssertEqual(original.angles,same.angles)
    XCTAssertEqual(original.kind,1)
    XCTAssertEqual(original.lots.count,3)
  }

  @MainActor func testPedestrianCircuit() {
    for radius: Float in [0.070, 0.056] {
      let (start, _) = RallyDistrict.loop(0, radius: radius)
      let (corner, _) = RallyDistrict.loop(2 * radius, radius: radius)
      let (end, _) = RallyDistrict.loop(8 * radius, radius: radius)
      XCTAssertEqual(start, SIMD3(-radius,0,-radius))
      XCTAssertEqual(corner, SIMD3(radius,0,-radius))
      XCTAssertEqual(end, start)
    }
  }

  func testPlayerSpeedTargets() {
    let targets = ["sport","compact","offroad"].map { DBJoltWorld.normalSpeed(for:$0) }
    XCTAssertEqual(targets.reduce(0,+)/3,1.04*0.75,accuracy:0.0001)
    XCTAssertGreaterThan(targets[0]-targets[1],0.1)
    XCTAssertGreaterThan(targets[1]-targets[2],0.1)
    for model in StreetModel.allCases {
      XCTAssertGreaterThan(model.topSpeed,0)
      XCTAssertLessThan(model.topSpeed,1)
    }
  }

  @MainActor func testDriverRigMovesAndKeepsWeaponInRootSpace() throws {
    let driver = RallyWalker()
    let boot = try XCTUnwrap(driver.root.findEntity(named:"BootR"))
    XCTAssertEqual(boot.parent?.name,"ThighR")
    XCTAssertTrue(driver.handAnchor.parent === driver.root)
    let grip = driver.handAnchor.position
    for _ in 0..<12 { driver.animate(dt:1.0/60,velocity:[0,0,0.030]) }
    XCTAssertGreaterThan(simd_distance(grip,driver.handAnchor.position),0.00001)
    driver.animate(dt:1.0/60,velocity:.zero)
    XCTAssertLessThan(simd_distance(grip,driver.handAnchor.position),0.00001)
    driver.stop()
  }

  func testBoostChangesEngineLimitAndRestoresItForEachVehicle() throws {
    let world = DBJoltWorld()
    for profile in ["compact","sport","offroad","sedan","pickup","convertible"] {
      try world.prepareVehicle(at: .zero, heading: 0, profile: profile)
      let baseline = world.step(0)
      XCTAssertTrue(baseline.success)
      XCTAssertGreaterThan(baseline.engineLimitRPM, 0)
      world.setBoostEnabled(true)
      XCTAssertEqual(world.step(0).engineLimitRPM, baseline.engineLimitRPM * 1.5)
      world.setBoostEnabled(false)
      XCTAssertEqual(world.step(0).engineLimitRPM, baseline.engineLimitRPM)
    }
  }

  @MainActor func testBundledArtLoadsWithPositiveBounds() throws {
    for name in ["compact","sport","offroad","RallyPilot","SunsetDriver","StreetDriver","Shop0","Shop1","Shop2","Shop3","Shop4","DistantFacade","Item0","Item1","Item2","Item3","Item4"] {
      let url = try XCTUnwrap(Bundle.main.url(forResource: name, withExtension: "usdz", subdirectory: "RallyAssets"))
      let entity = try Entity.load(contentsOf: url)
      XCTAssertGreaterThan(entity.visualBounds(relativeTo: entity).extents.y, 0, name)
    }
  }

  @MainActor func testScultaCarClonesKeepIndependentDriverAndWheelPivots() throws {
    var cache: [StreetModel:Entity] = [:]
    for model in StreetModel.allCases {
      let a = RallyVehicleVisual.street(model,cache:&cache)
      let b = RallyVehicleVisual.street(model,cache:&cache)
      XCTAssertNotNil(a.root.findEntity(named:"car_intact"),model.rawValue)
      XCTAssertEqual(a.wheels.count,4)
      XCTAssertEqual(a.root.scale.x,model.length,accuracy:0.00001)
      for (i,wheel) in a.wheels.enumerated() {
        XCTAssertTrue(wheel.parent === a.root)
        XCTAssertEqual(wheel.position.x,i.isMultiple(of:2) ? 0.23 : -0.23,accuracy:0.0001)
        XCTAssertEqual(wheel.position.z,i < 2 ? 0.33 : -0.33,accuracy:0.0001)
        XCTAssertEqual(wheel.position.y,-0.13,accuracy:0.0001)
      }
      let driver = try XCTUnwrap(a.root.findEntity(named:"driver"))
      driver.isEnabled = false
      XCTAssertTrue(try XCTUnwrap(b.root.findEntity(named:"driver")).isEnabled)
    }
    XCTAssertEqual(cache.count,StreetModel.allCases.count)
  }

  @MainActor func testScultaHousesCoverEveryGeneratedLotHeight() throws {
    for (kind,style) in RallyDistrict.houseStyles.enumerated() {
      let floors = kind == 1 ? 5...7 : kind == 2 ? 1...2 : 2...4
      for level in floors {
        let name = "House_\(style)_\(level)"
        let url = try XCTUnwrap(Bundle.main.url(forResource:name,withExtension:"usdz",subdirectory:"RallyAssets"))
        let model = try Entity.load(contentsOf:url)
        let bounds = model.visualBounds(relativeTo:model)
        XCTAssertEqual(bounds.min.y,0,accuracy:0.00001,name)
        XCTAssertTrue((0.052...0.059).contains(bounds.extents.x),name)
        XCTAssertGreaterThanOrEqual(bounds.max.y,Float(level)*0.016-0.0001,name)
      }
    }
  }

  @MainActor func testEntranceRangeUsesFrontAndMatchingFloor() {
    XCTAssertTrue(RallyDistrict.nearEntrance([0,0,RallyScale.metres(2)]))
    for side in [-1, 1] as [Float] {
      XCTAssertTrue(RallyDistrict.nearEntrance([side * RallyScale.metres(4.5), 0, RallyScale.metres(5)]))
      XCTAssertFalse(RallyDistrict.nearEntrance([side * RallyScale.metres(4.6), 0, 0]))
    }
    XCTAssertFalse(RallyDistrict.nearEntrance([0, 0, RallyScale.metres(5.1)]))
    XCTAssertFalse(RallyDistrict.nearEntrance([0,0,-0.01]))
    XCTAssertFalse(RallyDistrict.nearEntrance([0,0.02,0]))
  }

  func testAutomaticVisitWaitsTwoSecondsFromActualEntry() {
    let threshold = SIMD3<Float>(0,0,0.02)
    let outside = SIMD3<Float>(0,0,0.04)
    var visit = RallyVisit(index: 2, start: [0.01,0,0.05], entry: threshold, exit: outside, began: 10)
    XCTAssertFalse(visit.sample(at: 10.1).hidden)
    XCTAssertTrue(visit.sample(at: 12).hidden)
    XCTAssertTrue(visit.sample(at: 13.999).hidden)
    let emerging = visit.sample(at: 14)
    XCTAssertFalse(emerging.hidden)
    XCTAssertFalse(emerging.done)
    XCTAssertEqual(emerging.position, threshold)
    let restored = visit.sample(at: 15)
    XCTAssertTrue(restored.done)
    XCTAssertEqual(restored.position, outside)
    var bag = RallyInventory()
    XCTAssertTrue(bag.pick(.blaster))
    XCTAssertFalse(bag.pick(.blaster))
    XCTAssertEqual(bag.held, .blaster)
  }

  func testTransportInstallConsumptionAndLanding() {
    var bag = RallyInventory()
    XCTAssertTrue(bag.pick(.nos))
    XCTAssertFalse(bag.pick(.nos))
    XCTAssertTrue(bag.pick(.wings))
    XCTAssertEqual(bag.remaining, 0)
    XCTAssertFalse(bag.shouldGlide(groundedWheels: 0))
    bag.enterVehicle()
    XCTAssertEqual(bag.remaining, 10)
    XCTAssertTrue(bag.shouldGlide(groundedWheels: 0))
    XCTAssertFalse(bag.shouldGlide(groundedWheels: 1))
    bag.boosting = true
    for step in 0...10 { bag.sample([Float(step) * 0.1,0], elapsed: 0.1, speed: 1) }
    XCTAssertEqual(bag.remaining, 9, accuracy: 0.0001)
    bag.sample([20,0], elapsed: 0.1, speed: 1)
    XCTAssertEqual(bag.remaining, 9, accuracy: 0.0001)
    bag.stopBoost()
    bag.sample([30,0], elapsed: 0.1, speed: 1)
    XCTAssertEqual(bag.remaining, 9, accuracy: 0.0001)
    bag.boosting = true
    for step in 0...100 { bag.sample([Float(step) * 0.1,0], elapsed: 0.1, speed: 1) }
    XCTAssertFalse(bag.boosting)
    bag.enterVehicle()
    XCTAssertEqual(bag.remaining, 0)
    XCTAssertTrue(bag.wings)
  }

  func testWalkingEquipmentSurvivesReentry() {
    var bag = RallyInventory()
    XCTAssertTrue(bag.pick(.sword))
    XCTAssertTrue(bag.pick(.blaster))
    bag.enterVehicle()
    XCTAssertEqual(bag.held, .blaster)
    bag.cycle()
    XCTAssertEqual(bag.held, .sword)
  }

  func testStoppedCarOffersReverseWithoutPriorBraking() {
    var pedals = RacingPedals()
    pedals.observe(standstillHeld:true)
    XCTAssertTrue(pedals.showsReverse)
    XCTAssertEqual(pedals.throttle,0)
    pedals.pressBrake()
    XCTAssertEqual(pedals.throttle,-1)
    pedals.releaseBrake()
    pedals.observe(standstillHeld:false)
    XCTAssertFalse(pedals.showsReverse)
  }

  func testReverseRequiresReleasingBrakeAfterStandstillAndPressingAgain() {
    var pedals = RacingPedals()
    pedals.setGas(pressed: true)
    XCTAssertEqual(pedals.throttle, 1)
    pedals.pressBrake()
    XCTAssertEqual(pedals.throttle, 0)
    XCTAssertEqual(pedals.brake, 1)
    pedals.setGas(pressed: false)

    pedals.observe(standstillHeld:false)
    pedals.releaseBrake()
    pedals.pressBrake()
    XCTAssertEqual(pedals.brake, 1)

    pedals.observe(standstillHeld:true)
    XCTAssertTrue(pedals.showsReverse)
    pedals.pressBrake()
    XCTAssertFalse(pedals.isReversing)
    XCTAssertEqual(pedals.brake, 1)

    pedals.releaseBrake()
    pedals.pressBrake()
    XCTAssertTrue(pedals.isReversing)
    XCTAssertEqual(pedals.throttle, -1)
    XCTAssertEqual(pedals.brake, 0)

    pedals.releaseBrake()
    XCTAssertFalse(pedals.isReversing)
    XCTAssertEqual(pedals.throttle, 0)
    pedals.observe(standstillHeld:false)
    pedals.pressBrake()
    XCTAssertEqual(pedals.brake, 1)
  }

  func testCancelledBrakePressAndResumingGasDisarmReverse() {
    var pedals = RacingPedals()
    pedals.pressBrake()
    pedals.observe(standstillHeld:true)
    pedals.releaseBrake(cancelled: true)
    pedals.pressBrake()
    XCTAssertEqual(pedals.brake, 1)

    pedals.observe(standstillHeld:true)
    pedals.releaseBrake()
    pedals.setGas(pressed: true)
    pedals.setGas(pressed: false)
    pedals.pressBrake()
    XCTAssertEqual(pedals.brake, 1)
  }

  func testHeldPedalsAccelerateCoastAndBrakeOnDetectedFloor() throws {
    let world = DBJoltWorld()
    let ground: SIMD3<Float> = [0.8, -1.1, -0.6]
    world.replaceFloor(at: ground, extent: [6, 6], heading: 0.4, identifier: UUID())
    try world.prepareVehicle(at: ground, heading: 0, profile: "compact")
    world.setPaused(false)
    func advance(_ frames: Int, file: StaticString = #filePath, line: UInt = #line) -> DBJoltVehicleState {
      var state = world.step(0)
      let initialStep = state.simulationStep
      for _ in 0..<frames {
        state = world.step(1.0 / 60.0)
        guard state.success else {
          XCTFail(state.errorMessage ?? "Jolt step failed", file: file, line: line)
          return state
        }
      }
      XCTAssertEqual(state.simulationStep, initialStep + frames, file: file, line: line)
      print("Pedal phase at line \(line): step=\(state.simulationStep) speed=\(state.speedMetersPerSecond) throttle=\(state.appliedThrottle) brake=\(state.appliedBrake) contacts=\(state.groundedWheelCount) z=\(String(describing: state.chassis?.positionZ))")
      return state
    }
    let parked = advance(60)
    XCTAssertEqual(parked.groundedWheelCount, 4)
    XCTAssertLessThan(parked.speedMetersPerSecond, 0.01)
    world.setThrottle(1, brake: 0, steering: 0)
    let early = advance(12)
    let accelerating = advance(24)
    XCTAssertEqual(accelerating.appliedThrottle, 1)
    XCTAssertGreaterThan(accelerating.speedMetersPerSecond, early.speedMetersPerSecond + 0.01)
    XCTAssertGreaterThan(try XCTUnwrap(accelerating.chassis).positionZ, ground.z + 0.01)
    world.setThrottle(0, brake: 0, steering: 0)
    let justReleased = advance(12)
    XCTAssertEqual(justReleased.appliedThrottle, 0)
    XCTAssertEqual(justReleased.appliedBrake, 0)
    XCTAssertGreaterThan(justReleased.speedMetersPerSecond, 0.01)
    XCTAssertGreaterThan(try XCTUnwrap(justReleased.chassis).positionZ,
                         try XCTUnwrap(accelerating.chassis).positionZ)
    // The driven wheels can still transfer momentum just after throttle release.
    // Measure deceleration over one second of coasting on the level floor.
    let coasting = advance(48)
    XCTAssertEqual(coasting.appliedThrottle, 0)
    XCTAssertEqual(coasting.appliedBrake, 0)
    XCTAssertGreaterThan(coasting.speedMetersPerSecond, 0.01)
    XCTAssertLessThan(coasting.speedMetersPerSecond, justReleased.speedMetersPerSecond)
    XCTAssertLessThan(coasting.speedMetersPerSecond, accelerating.speedMetersPerSecond)
    world.setThrottle(1, brake: 1, steering: 0)
    let onset = advance(1)
    XCTAssertGreaterThan(onset.appliedBrake,0)
    XCTAssertLessThan(onset.appliedBrake,0.1)
    let stopped = advance(59)
    XCTAssertTrue(stopped.standstillHeld)
    XCTAssertEqual(stopped.speedMetersPerSecond,0)
    XCTAssertEqual(stopped.appliedThrottle, 0)
    XCTAssertEqual(stopped.appliedBrake, 1)
    XCTAssertLessThan(stopped.speedMetersPerSecond, coasting.speedMetersPerSecond * 0.5)
    world.setThrottle(0, brake: 0, steering: 0)
    let released = advance(120)
    XCTAssertTrue(released.standstillHeld)
    XCTAssertEqual(released.speedMetersPerSecond,0)
    XCTAssertEqual(try XCTUnwrap(released.chassis).positionZ,try XCTUnwrap(stopped.chassis).positionZ,accuracy:0.0001)
    XCTAssertEqual(released.appliedBrake, 0)
    XCTAssertLessThan(released.speedMetersPerSecond, 0.01)
    XCTAssertEqual(released.groundedWheelCount, 4)

    world.setThrottle(-1, brake: 0, steering: 0)
    let reversing = advance(90)
    XCTAssertTrue(reversing.success, reversing.errorMessage ?? "Reverse step failed")
    XCTAssertEqual(reversing.appliedThrottle, -1)
    XCTAssertEqual(reversing.appliedBrake, 0)
    XCTAssertGreaterThan(reversing.speedMetersPerSecond, 0.01)
    XCTAssertLessThan(try XCTUnwrap(reversing.chassis).positionZ,
                      try XCTUnwrap(released.chassis).positionZ - 0.01)
  }

  func testDetectedFloorSupportsAllMiniaturesAndCanBeRefined() throws {
    // A nonzero world origin and rotated finite surface match the AR path.
    let floor = SIMD3<Float>(0.82, -1.15, -0.63)
    for profile in ["compact", "sport", "offroad"] {
      let world = DBJoltWorld()
      let id = UUID()
      world.replaceFloor(at: floor, extent: [0.65, 0.44], heading: 0.48, identifier: id)
      try world.prepareVehicle(at: floor, heading: 0, profile: profile)
      world.setPaused(false)
      var state = world.step(1.0 / 60.0)
      for frame in 1...150 {
        if frame == 50 {
          world.replaceFloor(at: floor, extent: [0.82, 0.53], heading: 0.45, identifier: id)
        }
        state = world.step(1.0 / 60.0)
        XCTAssertTrue(state.success, state.errorMessage ?? profile)
        XCTAssertGreaterThan(try XCTUnwrap(state.chassis).positionY, floor.y)
      }
      XCTAssertEqual(state.groundedWheelCount, 4, profile)
    }
  }

  func testRallyWheelModelTransformScalesOffsetWithoutScalingWheelBasis() {
    var local = matrix_identity_float4x4
    local.columns.3 = SIMD4(0.0115, -0.006, 0.0165, 1)
    let model = rallyWheelModelTransform(chassisLocal: local, visualScale: 0.05)
    XCTAssertEqual(model.columns.0, local.columns.0)
    XCTAssertEqual(model.columns.1, local.columns.1)
    XCTAssertEqual(model.columns.2, local.columns.2)
    XCTAssertEqual(model.columns.3.x, 0.23, accuracy: 0.0001)
    XCTAssertEqual(model.columns.3.y, -0.12, accuracy: 0.0001)
    XCTAssertEqual(model.columns.3.z, 0.33, accuracy: 0.0001)
  }
  @MainActor
  func testRallyVehicleVisualsHaveDistinctBodiesAndFourWheelPivots() {
    let variants = [
      ("compact", "car_intact"),
      ("sport", "hood"),
      ("offroad", "bumper"),
    ]
    for (profile, feature) in variants {
      let visual = RallyVehicleVisual.build(profile: profile)
      XCTAssertNotNil(visual.root.findEntity(named: feature))
      XCTAssertEqual(visual.wheels.map(\.name),
                     ["front right", "front left", "rear right", "rear left"])
      for wheel in visual.wheels {
        XCTAssertTrue(wheel.parent === visual.root)
        XCTAssertGreaterThanOrEqual(wheel.children.count, 2)
      }
      let bounds = visual.root.visualBounds(relativeTo: visual.root)
      XCTAssertEqual(bounds.extents.z, 1, accuracy: 0.025)
      XCTAssertGreaterThan(bounds.max.y, 0.24)
      XCTAssertEqual(bounds.min.y, -0.22, accuracy: 0.005)
    }
  }

  func testAppleGeoProjectionUsesEastNorthAxes() throws {
    let projection = try XCTUnwrap(AppleGeoProjection(latitude: 52.52, longitude: 13.405))
    let east = try XCTUnwrap(projection.eastNorthMeters(latitude: 52.52, longitude: 13.406))
    let north = try XCTUnwrap(projection.eastNorthMeters(latitude: 52.521, longitude: 13.405))

    XCTAssertGreaterThan(east.east, 60)
    XCTAssertEqual(east.north, 0, accuracy: 0.01)
    XCTAssertGreaterThan(north.north, 100)
    XCTAssertEqual(north.east, 0, accuracy: 0.01)
  }

  func testAppleGeoProjectionUsesShortestDatelineDistance() throws {
    let projection = try XCTUnwrap(AppleGeoProjection(latitude: 0, longitude: 179.999))
    let offset = try XCTUnwrap(projection.eastNorthMeters(latitude: 0, longitude: -179.999))
    let distance = try XCTUnwrap(projection.distanceMeters(latitude: 0, longitude: -179.999))

    // A 0.002-degree equatorial arc is about 222.64 m on WGS84.
    // At the equator the parallel is also a geodesic.
    XCTAssertEqual(offset.east, 222.64, accuracy: 0.01)
    XCTAssertEqual(offset.north, 0, accuracy: 0.01)
    XCTAssertEqual(distance, offset.east, accuracy: 0.01)
    let reverse = try XCTUnwrap(AppleGeoProjection(latitude: 0, longitude: -179.999))
    let west = try XCTUnwrap(reverse.eastNorthMeters(latitude: 0, longitude: 179.999))
    XCTAssertEqual(west.east, -offset.east, accuracy: 0.01)
  }

  func testJoltBridgeProducesStableTypedStateAndCanReset() throws {
    let world = DBJoltWorld()
    XCTAssertTrue(world.isOperational())
    installGround(in: world)
    try world.prepareVehicle(at: SIMD3<Float>(0, 0, 0), heading: 0, profile: "compact")

    let first = world.step(0)
    assertCompleteFiniteState(first, expectedStep: 0)
    world.setPaused(false)

    world.setThrottle(1, brake: 0, steering: 0)
    var peakSpeed: Float = 0
    for step in 1...120 {
      let state = world.step(1.0 / 60.0)
      assertCompleteFiniteState(state, expectedStep: step)
      peakSpeed = max(peakSpeed, state.speedMetersPerSecond)
    }
    XCTAssertGreaterThan(peakSpeed, 0.001, "Throttle must move the real Jolt vehicle")

    world.setThrottle(1, brake: 0, steering: -1)
    let left = world.step(1.0 / 60.0)
    XCTAssertLessThan(left.appliedSteering, 0)
    world.setThrottle(1, brake: 0, steering: 1)
    let right = world.step(1.0 / 60.0)
    XCTAssertGreaterThan(right.appliedSteering, 0)

    let speedBeforeBrake = right.speedMetersPerSecond
    world.setThrottle(1, brake: 1, steering: 0)
    var braking = right
    for _ in 0..<60 { braking = world.step(1.0 / 60.0) }
    XCTAssertEqual(braking.appliedThrottle, 0)
    XCTAssertEqual(braking.appliedBrake, 1)
    XCTAssertLessThan(braking.speedMetersPerSecond, speedBeforeBrake)

    world.removeVehicle()
    let missing = world.step(1.0 / 60.0)
    XCTAssertFalse(missing.success)
    XCTAssertEqual(missing.errorCode, 11)
    XCTAssertTrue(missing.errorMessage?.contains("vier Räder") == true)

    try world.prepareVehicle(at: SIMD3<Float>(0, 0, 0), heading: 0, profile: "compact")
    assertCompleteFiniteState(world.step(0), expectedStep: 0)
  }

  func testFiveCentimetreVehicleHasOneChassisAndPlausibleWheelLayout() throws {
    let world = DBJoltWorld()
    installGround(in: world)
    try world.prepareVehicle(at: .zero, heading: 0, profile: "compact")
    let state = world.step(0)
    XCTAssertNotNil(state.chassis)
    XCTAssertEqual(state.wheels.count, 4)
    let xs = state.wheels.map(\.positionX)
    let zs = state.wheels.map(\.positionZ)
    XCTAssertLessThanOrEqual((xs.max() ?? 0) - (xs.min() ?? 0), 0.03)
    XCTAssertLessThanOrEqual((zs.max() ?? 0) - (zs.min() ?? 0), 0.04)

    world.setPaused(false)
    var settled = state
    for _ in 0..<120 { settled = world.step(1.0 / 60.0) }
    XCTAssertTrue(settled.success)
    XCTAssertGreaterThan(try XCTUnwrap(settled.chassis).positionY, 0)
  }

  @MainActor func testRepeatedPulsesPreserveWalkingAndDoorEligibility() throws {
    let effects = RallyPulseEffects()
    let stick = SIMD2<Float>(0.3,-0.8)
    let right = SIMD3<Float>(1,0,0)
    let walking = RallyWalking.velocity(input: stick, cameraRight: right)
    XCTAssertGreaterThan(simd_length(walking),0)
    for (time, accepted) in [(1.0,true),(1.01,false),(1.2,true),(1.4,true)] {
      XCTAssertEqual(effects.acceptShot(at: time), accepted)
      let retained = RallyWalking.horizontalRight([0,1,0], previous: right)
      XCTAssertEqual(RallyWalking.velocity(input: stick, cameraRight: retained), walking)
    }
    XCTAssertTrue(RallyWalking.canEnter(distance: 0.02, localX: -0.023))
    let heading = try XCTUnwrap(RallyPulseEffects.heading([3,0,4]))
    XCTAssertEqual(heading.y, 0)
    XCTAssertEqual(RallyPulseEffects.heading([3,8,4]),heading)
    XCTAssertEqual(RallyPulseEffects.heading([3,-12,4]),heading)
    XCTAssertNil(RallyPulseEffects.heading([0,1,0]))
  }

  func testWalkerUsesCameraAxesAndDoorSide() {
    let forward = RallyWalking.velocity(input: [0,-1], cameraRight: [0,0,1])
    XCTAssertEqual(forward.x, 0.030, accuracy: 0.0001)
    XCTAssertEqual(forward.y, 0)
    let diagonal = RallyWalking.velocity(input: [1,1], cameraRight: [1,0,0])
    XCTAssertEqual(simd_length(diagonal), 0.030, accuracy: 0.0001)
    XCTAssertEqual(RallyWalking.velocity(input: .zero, cameraRight: [1,0,0]), .zero)
    XCTAssertEqual(RallyWalking.velocity(input: [.nan,1], cameraRight: [1,0,0]), .zero)
    XCTAssertTrue(RallyWalking.canEnter(distance: 0.02, localX: -0.023))
    XCTAssertFalse(RallyWalking.canEnter(distance: 0.04, localX: -0.023))
    XCTAssertFalse(RallyWalking.canEnter(distance: 0.02, localX: 0.023))
  }

  @MainActor
  func testSteeringPanelPersistsControlEventsAndCloses() throws {
    let suite = UUID().uuidString
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let preferences = RallySteeringPreferences(defaults: defaults)
    var closed = false
    var exported = false
    let panel = RallySteeringPanel(controls: preferences, export: { _ in exported = true }) { closed = true }
    let row = try XCTUnwrap(panel.arrangedSubviews.compactMap { $0 as? UIStackView }.first)
    let toggle = try XCTUnwrap(row.arrangedSubviews.compactMap { $0 as? UISwitch }.first)
    let slider = try XCTUnwrap(panel.arrangedSubviews.compactMap { $0 as? UISlider }.first)
    toggle.isOn = true
    toggle.sendActions(for: .valueChanged)
    slider.value = 2
    slider.sendActions(for: .valueChanged)
    let restored = RallySteeringPreferences(defaults: defaults)
    XCTAssertTrue(restored.inverted)
    XCTAssertEqual(restored.sensitivity, 2)
    let buttons = panel.arrangedSubviews.compactMap { $0 as? UIButton }
    try XCTUnwrap(buttons.first { $0.currentTitle == "Support" }).sendActions(for: .touchUpInside)
    XCTAssertTrue(exported)
    let done = try XCTUnwrap(buttons.first { $0.currentTitle == "Fertig" })
    done.sendActions(for: .touchUpInside)
    XCTAssertTrue(closed)
  }

  func testDropFromMappedEdgeAndRampLanding() {
    XCTAssertTrue(RallyFloorBreach.offEdge(previous:-0.06,current:-0.09,support:0,base:0))
    XCTAssertFalse(RallyFloorBreach.offEdge(previous:0.03,current:0.01,support:0.14,base:0))
    XCTAssertFalse(RallyFloorBreach.offEdge(previous:-0.12,current:-0.09,support:0,base:0))
  }

  func testRescueTrailSkipsLipAndResetsBetweenCars() {
    var trail = RallySupportTrail()
    for i in 0...100 { trail.record([Float(i)*0.05,0,0]) }
    let candidates = trail.candidates(near:[5,0,0])
    XCTAssertEqual(candidates.first?.x ?? 0,4.95,accuracy:0.001)
    XCTAssertLessThanOrEqual(candidates.count,7)
    trail.reset()
    XCTAssertTrue(trail.candidates(near:[5,0,0]).isEmpty)
  }

  func testSteeringPreferencesSurviveRecreation() throws {
    let suite = UUID().uuidString
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let initial = RallySteeringPreferences(defaults: defaults)
    XCTAssertEqual(initial.sensitivity, 1)
    XCTAssertTrue(initial.inverted)
    initial.inverted = false
    XCTAssertFalse(initial.inverted)
    initial.sensitivity = 1.5
    let restored = RallySteeringPreferences(defaults: defaults)
    XCTAssertTrue(restored.inverted)
    XCTAssertEqual(restored.sensitivity, 1.5)
  }

  func testSteeringGainAndInversionSaturateInBothDirections() {
    XCTAssertEqual(SteeringInput.angle(0.5, sensitivity: 0.5, inverted: false), 0.25)
    XCTAssertEqual(SteeringInput.angle(0.5, sensitivity: 1, inverted: false), 0.5)
    XCTAssertEqual(SteeringInput.angle(0.5, sensitivity: 1.5, inverted: true), -0.75)
    XCTAssertEqual(SteeringInput.angle(-0.9, sensitivity: 2, inverted: true), 1)
  }

  func testSteeringMappingDeadZoneAndBothLandscapeSigns() {
    let gravity = CMAcceleration(x:0.1,y:0.35,z:-0.8)
    XCTAssertEqual(SteeringInput.landscape(gravity,orientation:.landscapeLeft),-0.35)
    XCTAssertEqual(SteeringInput.landscape(gravity,orientation:.landscapeRight),0.35)
    XCTAssertEqual(SteeringInput.normalizedTilt(0), 0)
    XCTAssertEqual(SteeringInput.normalizedTilt(SteeringInput.deadZone * 0.5), 0)
    XCTAssertLessThan(SteeringInput.normalizedTilt(-0.3), 0)
    XCTAssertGreaterThan(SteeringInput.normalizedTilt(0.3), 0)
  }

  func testContactPanelsAndRestingDamage() {
    let hits: [(SIMD3<Float>,RallyPanel)] = [
      ([0,0,2],.front),([0,0,-2],.rear),([-1,0,0],.left),([1,0,0],.right),([0,1,0],.roof)
    ]
    for (point,panel) in hits {
      XCTAssertEqual(RallyPanel.nearest(point,half:[1,1,2]),panel)
      var damage = RallyCarDamage()
      for i in 0..<600 { XCTAssertFalse(damage.impact(speed:0.01,at:Double(i)/60,panel:panel)) }
      XCTAssertEqual(damage.percent,0)
      XCTAssertTrue(damage.impact(speed:0.7,at:11,panel:panel))
      XCTAssertFalse(damage.impact(speed:0.7,at:11.1,panel:panel))
      XCTAssertEqual(damage.panels,[panel:48])
      XCTAssertLessThan(damage.power,1)
      XCTAssertTrue(damage.impact(speed:1,at:12,panel:panel))
      XCTAssertEqual(damage.power,0)
    }
  }

  @MainActor func testTrafficHandoffPreservesIdentityMomentumAndDamage() throws {
    let fleet = RallyTraffic()
    let tile = AnchorEntity(world:SIMD3<Float>.zero)
    fleet.spawn(tile:tile,block:0,count:1)
    let car = try XCTUnwrap(fleet.cars.first)
    car.speed = 0.04
    XCTAssertTrue(car.damage.impact(speed:0.3,at:1,panel:.rear))
    let start = car.position
    fleet.selectPhysics(around:[start],pressured:false)
    let command = try XCTUnwrap(fleet.commands.first)
    XCTAssertEqual(simd_length(command.velocity),0.04,accuracy:0.0001)
    fleet.selectPhysics(around:[start+[0.6,0,0]],pressured:false)
    XCTAssertTrue(car.simulated)
    fleet.selectPhysics(around:[start+[0.75,0,0]],pressured:false)
    XCTAssertTrue(car.coasting)
    XCTAssertTrue(fleet.commands.isEmpty)
    fleet.selectPhysics(around:[start],pressured:false)
    let next = try XCTUnwrap(fleet.commands.first)
    XCTAssertEqual(next.id,command.id)
    XCTAssertEqual(next.position,start)
    XCTAssertEqual(next.rotation,command.rotation)
    XCTAssertEqual(next.velocity,command.velocity)
    XCTAssertEqual(car.damage.panels[.rear],20)
    fleet.selectPhysics(around:[start+[0.50,0,0]],pressured:true)
    XCTAssertFalse(car.simulated)
  }

  func testDynamicTrafficCollisionThenVehicleReplacement() throws {
    let world = DBJoltWorld(), id = UUID()
    installGround(in:world)
    try world.prepareVehicle(at:.zero,heading:0,profile:"compact")
    world.setPaused(false)
    world.driveTraffic(id,at:[0,0.009,-0.09],rotation:[0,0,0,1],
                       velocity:[0,0,0.65],spin:.zero,profile:"sedan",input:.zero)
    var struck = false
    for _ in 0..<30 {
      let state = world.step(1.0/60)
      XCTAssertTrue(state.success)
      let other = try XCTUnwrap(state.opponents[id.uuidString])
      XCTAssertEqual(other.axles?.count,4)
      if state.collided && state.metalImpact && other.contactSpeed > 0 {
        XCTAssertFalse(state.playerInitiated)
        XCTAssertEqual(state.impactCollider,id.uuidString)
        struck = true
      }
    }
    XCTAssertTrue(struck)
    world.removeStaticMesh(id)
    try world.prepareVehicle(at:[0.3,0,0],heading:0,profile:"offroad")
    world.setPaused(false)
    let next = world.step(1.0/60)
    XCTAssertTrue(next.success)
    XCTAssertEqual(next.vehicleCount,1)
    XCTAssertEqual(next.wheels.count,4)
    XCTAssertTrue(next.opponents.isEmpty)
  }

  @MainActor func testPersonalRecordsSurviveRestartAndRejectLowerScores() throws {
    let name = "stunts."+UUID().uuidString
    let defaults = try XCTUnwrap(UserDefaults(suiteName:name))
    defer { defaults.removePersistentDomain(forName:name) }
    let first = RallyRecords(defaults:defaults)
    let record = first.improve("long",value:0.80,vehicle:"Urban Camper",upgrades:["NOS"])
    XCTAssertNil(record?.previous)
    XCTAssertNil(first.improve("long",value:0.75,vehicle:"Pickup",upgrades:[]))
    XCTAssertNil(first.improve("long",value:Double.nan,vehicle:"Pickup",upgrades:[]))
    first.flush()
    let second = RallyRecords(defaults:defaults)
    XCTAssertEqual(second.best["long"]?.value,0.8)
    XCTAssertEqual(second.best["long"]?.vehicle,"Urban Camper")
    XCTAssertEqual(second.best["long"]?.upgrades,["NOS"])
    XCTAssertEqual(second.improve("long",value:1.04,vehicle:"Pickup",upgrades:[])?.previous,0.8)
    XCTAssertEqual(RallyTrick.format("long",0.8),"80 cm")
    XCTAssertEqual(RallyTrick.format("long",1.04),"1,04 m")
  }

  @MainActor func testOnlyBankedPointsPersistAndRecordsAreGrouped() throws {
    let name = "stunts."+UUID().uuidString
    let defaults = try XCTUnwrap(UserDefaults(suiteName:name))
    defer { defaults.removePersistentDomain(forName:name) }
    let records = RallyRecords(defaults:defaults)
    let state = DBJoltVehicleState()
    let stunt = DBStuntEvent()
    stunt.kind = "back"; stunt.value = 2; stunt.points = 1200
    state.stuntEvents = [stunt]
    state.stuntDistance = 1.25
    let notice = records.receive(RallyStuntFrame(state),car:"Moto",inventory:.starter(),time:1)
    XCTAssertEqual(notice?.key,"flips")
    XCTAssertNil(records.best["total"])
    state.stuntDistance = 0
    stunt.kind = "bank"; stunt.value = 3; stunt.points = 3700; state.bankedFactor = 2
    _ = records.receive(RallyStuntFrame(state),car:"Moto",inventory:.starter(),time:4)
    let stored = RallyRecords(defaults:defaults)
    XCTAssertEqual(stored.best["total"]?.value,3700)
    XCTAssertEqual(stored.best["distance"]?.value,1.25)
    XCTAssertEqual(stored.best["factor"]?.value,2)
    XCTAssertEqual(stored.best["single"]?.value,1200)
    let view = RallyRecordsView(style:.insetGrouped)
    view.loadViewIfNeeded()
    XCTAssertEqual(view.numberOfSections(in:view.tableView),3)
    XCTAssertEqual(view.tableView(view.tableView,numberOfRowsInSection:1),7)
  }

  @MainActor func testStuntHUDYieldsToRaceAndControls() {
    let root = UIView(frame:CGRect(x:0,y:0,width:844,height:390))
    let hud = RallyStuntHUD()
    root.addSubview(hud)
    let state = DBJoltVehicleState()
    let event = DBStuntEvent()
    event.kind = "drift"; event.value = 0.8; event.points = 350
    state.stuntEvents = [event]
    state.stuntChain = 1; state.stuntTotal = 350; state.stuntFactor = 1
    var sounds: [String] = []
    hud.accept(RallyStuntFrame(state),notice:nil,time:10) { sounds.append($0) }
    hud.place(in:root,time:10,race:true,avoiding:[root.bounds])
    XCTAssertTrue(hud.isHidden)
    let panel = CGRect(x:270,y:0,width:304,height:65)
    hud.place(in:root,time:10,race:true,avoiding:[panel])
    XCTAssertFalse(hud.isHidden)
    XCTAssertFalse(hud.frame.intersects(panel))
    XCTAssertFalse(hud.isUserInteractionEnabled)
    XCTAssertEqual(sounds,["trick"])
    hud.clear()
    XCTAssertTrue(hud.isHidden)
  }

  @MainActor func testBayPatrolReusesModelsAndSharesTrafficSlots() throws {
    let director=RallyPoliceDirector()
    let anchor=AnchorEntity(world:SIMD3<Float>.zero)
    let fleet=RallyTraffic()
    fleet.spawn(tile:anchor,block:0,count:3)
    for model in PoliceModel.allCases {
      let car=director.models.make(model,at:[0.3,0,0],yaw:0,parent:anchor)
      XCTAssertEqual(car.visual.wheels.count,4)
      XCTAssertNotNil(car.pose.findEntity(named:"blue"))
      let old=car.visual.root
      director.models.recycle(car,model)
      XCTAssertNil(car.pose.parent)
      let next=director.models.make(model,at:[0.3,0,0],yaw:0,parent:anchor)
      XCTAssertTrue(next.visual.root === old)
      XCTAssertNotEqual(next.id,car.id)
      director.units.append(PoliceUnit(next,model))
    }
    fleet.selectPhysics(around:fleet.cars.map { $0.position },pressured:false,slots:4-director.units.count)
    XCTAssertLessThanOrEqual(fleet.commands.count+director.commands.count,4)
    let id=try XCTUnwrap(director.units.first?.car.id)
    XCTAssertTrue(director.isolate(id))
    XCTAssertFalse(director.isolate(id))
    XCTAssertEqual(director.units.count,2)
  }

  @MainActor func testWantedHUDHiddenAtRestAndDuringRaces() {
    let root=UIView(frame:CGRect(x:0,y:0,width:844,height:390))
    let speed=UIView()
    root.addSubview(speed)
    let hud=RallyWantedHUD(root:root,speed:speed)
    let police=RallyPoliceDirector()
    hud.update(police,listener:.zero,right:[1,0,0],now:1,playing:true,bonus:nil)
    XCTAssertTrue(hud.isHidden)
    police.offence(Int(RRTheft),at:.zero)
    hud.update(police,listener:.zero,right:[1,0,0],now:2,playing:true,bonus:nil)
    XCTAssertFalse(hud.isHidden)
    police.wanted.paused=true
    hud.update(police,listener:.zero,right:[1,0,0],now:3,playing:true,bonus:nil)
    XCTAssertTrue(hud.isHidden)
    XCTAssertEqual(police.stars,1)
  }
  private func installGround(in world: DBJoltWorld) {
    let vertices: [SIMD3<Float>] = [[-5, 0, -5], [5, 0, -5], [5, 0, 5], [-5, 0, 5]]
    let indices: [UInt32] = [0, 2, 1, 0, 3, 2]
    world.replaceStaticMesh(UUID(), vertices: vertices.withUnsafeBytes { Data($0) },
      indices: indices.withUnsafeBytes { Data($0) })
  }

  private func assertCompleteFiniteState(_ state: DBJoltVehicleState, expectedStep: Int) {
    XCTAssertTrue(state.success, state.errorMessage ?? "Jolt step failed")
    XCTAssertEqual(state.simulationStep, expectedStep)
    XCTAssertNotNil(state.chassis)
    XCTAssertTrue(isFinite(state.chassis!))
    XCTAssertEqual(state.expectedWheelCount, 4)
    XCTAssertEqual(state.outputWheelCount, 4)
    XCTAssertEqual(state.wheels.map(\.wheelIndex), [0, 1, 2, 3])
    XCTAssertTrue(state.transformsFinite)
    for wheel in state.wheels { XCTAssertTrue(isFinite(wheel)) }
  }

  private func isFinite(_ value: DBJoltTransform) -> Bool {
    [value.positionX, value.positionY, value.positionZ, value.rotationX,
      value.rotationY, value.rotationZ, value.rotationW].allSatisfy { $0.isFinite }
  }

  func testKinematicTrafficStopsAtSampleAcrossFourCatchUpSteps() throws {
    let world = DBJoltWorld(), id = UUID()
    installGround(in:world)
    try world.prepareVehicle(at:.zero,heading:0,profile:"compact")
    world.setPaused(false)
    for sample in 0..<100 {
      let target = Float(0.25)+0.005*sin(Float(sample)*0.04)
      world.updateActor(id,center:[target,0.01,0],halfSize:[0.008,0.006,0.017],heading:0)
      XCTAssertTrue(world.step(4.0/60).success)
      let actor = try XCTUnwrap(world.actorPose(id))
      XCTAssertEqual(actor.positionX,target,accuracy:0.00001)
    }
    world.removeStaticMesh(id)
    XCTAssertNil(world.actorPose(id))
  }

  func testCrossingRivalYieldsBeforePathsSeparateAgain() {
    let rival = RallyRaceNeighbor(position:[-0.05,0,0.05],forward:[1,0,0],speed:0.5,radius:0.022,priority:0)
    XCTAssertEqual(rival.followingLimit(from:.zero,direction:[0,0,1],speed:0.5,
                                        style:RallyDrivingStyle.opponents[1],priority:1),0)
  }

  @MainActor func testRebuildingDistrictAfterResetPreservesEntrancesAndReleasesLots() {
    let district = RallyDistrict()
    let view = ARView(frame:.zero,cameraMode:.nonAR,automaticallyConfigureSession:false)
    for _ in 0..<3 {
      var installs = 0
      XCTAssertTrue(district.addLot(center:.zero,angle:0,district:0,kind:1,item:nil,in:view) { _,v,i in
        installs += 1
        XCTAssertFalse(v.isEmpty)
        XCTAssertFalse(i.isEmpty)
      })
      XCTAssertEqual(installs,1)
      XCTAssertNotNil(view.scene.anchors.first?.findEntity(named:"Rally entry"))
      XCTAssertEqual(district.colliderIDs.count,1)
      district.reset()
      XCTAssertTrue(view.scene.anchors.isEmpty)
      XCTAssertTrue(district.colliderIDs.isEmpty)
    }
  }

  func testFloorSelectionUsesOrientedExtentElevationAndUpdateTolerance() throws {
    let floor = try XCTUnwrap(RallyFloorSlab(center:[8,1,0],extent:[1,20],heading:.pi/2))
    XCTAssertEqual(floor.distanceSquared(to:[0,1,0]),0,accuracy:0.00001)
    XCTAssertEqual(floor.distanceSquared(to:[0,3,0]),4,accuracy:0.00001)
    XCTAssertEqual(floor.distanceSquared(to:[8,1,1.5]),1,accuracy:0.00001)
    let noise = try XCTUnwrap(RallyFloorSlab(center:[8,1.0001,0],extent:[1,20],heading:.pi/2+2 * .pi))
    XCTAssertTrue(floor.matches(noise))
    XCTAssertNil(RallyFloorSlab(center:.zero,extent:[0,20],heading:0))
    XCTAssertNil(RallyFloorSlab(center:[.nan,0,0],extent:[1,20],heading:0))
  }

  @MainActor func testStreamingKeepsEntranceAndColliderRecipeAcrossRaces() throws {
    let district = RallyDistrict()
    let view = ARView(frame:.zero,cameraMode:.nonAR,automaticallyConfigureSession:false)
    let far = SIMD3<Float>(8,0,0)
    var installed: [(UUID,[SIMD3<Float>],[UInt32])] = []
    let install: (UUID,[SIMD3<Float>],[UInt32])->Void = { installed.append(($0,$1,$2)) }
    var removed: [UUID] = []
    let unload: (UUID)->Void = { removed.append($0) }
    XCTAssertTrue(district.addLot(center:.zero,angle:0.52,district:0,kind:0,item:.nos,in:view,install:install))
    let recipe = try XCTUnwrap(installed.first)
    XCTAssertFalse(recipe.1.isEmpty)
    XCTAssertFalse(recipe.2.isEmpty)
    let marker = try XCTUnwrap(view.scene.anchors.first?.findEntity(named:"Rally entry"))
    let start = marker.convert(position:[0,0,RallyScale.metres(0.5)],to:nil)
    let original = try XCTUnwrap(district.visit(0,from:start,now:0))
    marker.removeFromParent()
    for lap in 1...10 {
      district.updateScenery(camera:far,time:Double(lap))
      XCTAssertNotNil(view.scene.anchors.first?.findEntity(named:"Street silhouette"))
      district.streamColliders(near:[far,start],install:install,unload:unload)
      XCTAssertEqual(district.residentLotCount,1)
      district.streamColliders(near:[far],install:install,unload:unload)
      district.streamColliders(near:[far],install:install,unload:unload)
      XCTAssertEqual(removed.count,lap)
      XCTAssertEqual(removed.last,recipe.0)
      XCTAssertEqual(district.residentLotCount,0)
      let entry = try XCTUnwrap(district.entry(at:start))
      XCTAssertEqual(entry,original.index)
      district.updateScenery(camera:start,time:Double(lap)+0.5)
      XCTAssertNil(view.scene.anchors.first?.findEntity(named:"Street silhouette"))
      district.streamColliders(near:[start],install:install,unload:unload)
      let restored = try XCTUnwrap(installed.last)
      XCTAssertEqual(installed.count,lap+1)
      XCTAssertEqual(restored.0,recipe.0)
      XCTAssertEqual(restored.1,recipe.1)
      XCTAssertEqual(restored.2,recipe.2)
      let visit = try XCTUnwrap(district.visit(entry,from:start,now:Double(lap)))
      XCTAssertEqual(visit.entry,original.entry)
      XCTAssertEqual(visit.exit,original.exit)
    }
    district.reset()
    XCTAssertTrue(view.scene.anchors.isEmpty)
  }

  @MainActor func testRenderRejectsInvalidScaleWithoutApplyingPartialPose() throws {
    let physics = DBJoltWorld()
    installGround(in:physics)
    try physics.prepareVehicle(at:.zero,heading:0,profile:"offroad")
    let state = physics.step(0)
    let transform = try XCTUnwrap(state.chassis?.matrix)
    let pose = Entity(), visual = Entity(), wheels = (0..<4).map { _ in Entity() }
    pose.position = [1,2,3]
    pose.addChild(visual)
    for wheel in wheels { visual.addChild(wheel) }
    visual.scale = .zero
    XCTAssertFalse(RallyRenderSystem.apply(RallyPhysicsFrame(state),wheels:wheels,chassisTransform:transform,pose:pose,visualRoot:visual))
    XCTAssertEqual(pose.position,[1,2,3])
    visual.scale = SIMD3(repeating:1)
    XCTAssertTrue(RallyRenderSystem.apply(RallyPhysicsFrame(state),wheels:wheels,chassisTransform:transform,pose:pose,visualRoot:visual))
    XCTAssertTrue(wheels.allSatisfy { isFiniteTransform($0.transform.matrix) })
  }

  @MainActor func testPressurePreservesCurrentGateAcrossReplay() {
    let gate = RallyGateVisual(), anchor = AnchorEntity(world:SIMD3<Float>.zero)
    for final in [false,true,false,true] {
      gate.place(in:anchor,at:.zero,normal:[0,0,1],halfWidth:0.09,final:final)
      gate.releaseUnusedResources()
      gate.update(time:1)
      XCTAssertEqual(anchor.children.first?.children.count,1)
      gate.detach()
      XCTAssertEqual(anchor.children.count,0)
    }
  }

  func testFourOpponentChassisShareThePlayerWorldAndCanRestart() throws {
    let world = DBJoltWorld()
    installGround(in:world)
    try world.prepareVehicle(at:.zero,heading:0,profile:"compact")
    world.setPaused(false)
    let stress = ProcessInfo.processInfo.environment["RALLY_STRESS"] == "1"
    let initialBodies = world.step(0).bodyCount
    for _ in 0..<(stress ? 40 : 2) {
      let ids = (0..<4).map { _ in UUID() }
      for (i,id) in ids.enumerated() {
        world.driveOpponent(id,from:[Float(i+1)*0.06,0,0],heading:0,profile:"sedan",throttle:0.32,steering:0.3,brake:0)
      }
      for _ in 0..<(stress ? 5400 : 30) {
        let state = world.step(1.0/60)
        XCTAssertTrue(state.success); XCTAssertEqual(state.opponents.count,4)
        XCTAssertEqual(state.vehicleCount,5)
        XCTAssertTrue(state.opponents.values.allSatisfy(isFinite))
      }
      for id in ids { world.removeStaticMesh(id) }
      let cleared = world.step(0)
      XCTAssertTrue(cleared.opponents.isEmpty)
      XCTAssertEqual(cleared.vehicleCount,1)
      XCTAssertEqual(cleared.bodyCount,initialBodies)
    }
  }

  func testConcurrentGeometryAndPhysicsUseOneQueue() {
    let world = SerializedJoltWorld()
    let ready = expectation(description: "settled car")
    world.replaceFloor(at:.zero,extent:[2,2],heading:0,identifier:UUID())
    world.prepareVehicle(at:.zero,heading:0,profile:"compact") { result in
      if case .failure(let error) = result { XCTFail(error.localizedDescription) }
      ready.fulfill()
    }
    wait(for:[ready],timeout:10)
    world.setPaused(false)
    let steps = expectation(description:"finite states during collider churn")
    steps.expectedFulfillmentCount = 24
    let vertices = [SIMD3<Float>(0.3,0,0.3),[0.4,0,0.3],[0.3,0.1,0.3]].withUnsafeBytes { Data($0) }
    let faces = [UInt32(0),1,2].withUnsafeBytes { Data($0) }
    DispatchQueue.concurrentPerform(iterations:24) { _ in
      let id = UUID()
      world.replaceStaticMesh(id,vertices:vertices,indices:faces)
      world.step(1.0/60,opponents:[]) { result in
        if case .failure(let error) = result { XCTFail(error.localizedDescription) }
        steps.fulfill()
      }
      world.removeStaticMesh(id)
    }
    wait(for:[steps],timeout:10)
  }

  func testNonFiniteControlsStayOutsideJoltSolver() throws {
    let world = DBJoltWorld()
    installGround(in:world)
    try world.prepareVehicle(at:.zero,heading:0,profile:"compact")
    world.setPaused(false)
    world.setThrottle(.nan,brake:.infinity,steering:.nan)
    let state = world.step(1.0/60)
    assertCompleteFiniteState(state,expectedStep:1)
    XCTAssertEqual(state.appliedSteering,0)
    XCTAssertEqual(state.appliedBrake,0)
  }

  func testScanBarNeedsStableCoverageAndNoPan() {
    var scan = RallyScanCoverage()
    XCTAssertEqual(scan.progress(span:0,mask:0),0)
    for _ in 0..<2 {
      XCTAssertFalse(scan.sample(center:.zero,mask:0x3f))
      XCTAssertTrue(scan.progress(span:0.4,mask:0x3f)<1)
    }
    XCTAssertTrue(scan.sample(center:.zero,mask:0x3f))
    XCTAssertEqual(scan.progress(span:0.4,mask:0x3f),1)
    XCTAssertFalse(scan.sample(center:nil,mask:0))
    XCTAssertEqual(scan.progress(span:0,mask:0),0)
  }

  @MainActor func testCoastalLightLimitsAndFallback() {
    XCTAssertEqual(ArRacingView.coastalIntensity(nil),900)
    XCTAssertEqual(ArRacingView.coastalIntensity(.nan),900)
    XCTAssertEqual(ArRacingView.coastalIntensity(100),360)
    XCTAssertEqual(ArRacingView.coastalIntensity(1000),900)
    XCTAssertEqual(ArRacingView.coastalIntensity(5000),1250)
  }

  func testStoryLayoutLeavesDrivingControlsClear() {
    for width: CGFloat in [480,568,640,713,800,1024,1194] {
      let safe = CGRect(x:44,y:8,width:width,height:320)
      let drift = CGRect(x:safe.minX+20,y:safe.maxY-74,width:106,height:58)
      let brake = CGRect(x:safe.maxX-268,y:safe.maxY-74,width:92,height:58)
      let gauge = CGRect(x:safe.maxX-172,y:safe.minY+8,width:112,height:112)
      let exit = CGRect(x:safe.maxX-190,y:safe.maxY-126,width:170,height:44)
      let ui = RallyStoryLayout(safe:safe,drift:drift,brake:brake)
      for rect in [ui.mission,ui.score,ui.radio] {
        XCTAssertTrue(safe.contains(rect))
        for button in [drift,brake,gauge,exit] { XCTAssertFalse(button.intersects(rect)) }
      }
      XCTAssertFalse(ui.mission.intersects(ui.score))
      XCTAssertFalse(ui.radio.intersects(ui.score))
    }
  }

  func testStoryLandmarkSurvivesIntermittentFloorUpdates() {
    var check = RallyLandmarkCheck()
    for _ in 0..<12 {
      for _ in 0..<9 { XCTAssertFalse(check.shouldReplace(valid:false)) }
      XCTAssertFalse(check.shouldReplace(valid:true))
    }
    for _ in 0..<9 { XCTAssertFalse(check.shouldReplace(valid:false)) }
    XCTAssertTrue(check.shouldReplace(valid:false))
    XCTAssertFalse(check.shouldReplace(valid:true))
  }

  @MainActor func testStoryRadioKeepsGuidanceBeyondOneMinute() {
    let root = UIView(frame:CGRect(x:0,y:0,width:900,height:420))
    let hud = RallyStoryHUD()
    hud.say("Drei Signale")
    for _ in 0..<70 {
      hud.update(root,1,"Ghost Signal",drift:.zero,brake:.zero,signalHint:"Zum Funkgerät")
    }
    XCTAssertTrue(hud.views.allSatisfy { !$0.isHidden })
    hud.hide()
    XCTAssertTrue(hud.views.allSatisfy { $0.isHidden })
  }

  @MainActor func testStoryStartsInFreeDriveOnlyWhenAnswering() {
    let booth = RallyPhoneBooth()
    let story = RallyStoryDirector()
    XCTAssertFalse(story.active)
    XCTAssertTrue(booth.answer.isHidden)
    let root = UIView(frame:CGRect(x:0,y:0,width:900,height:420))
    booth.show(in:root) { _ in XCTFail("No call away from the booth") }
    XCTAssertFalse(booth.presenting)
    booth.answer.isHidden=false
    booth.show(in:root) { _ in }
    XCTAssertTrue(booth.presenting)
    XCTAssertEqual(root.subviews.count,1)
  }

  @MainActor func testPortalBadgeChangesAtUnlock() {
    let label = UILabel()
    RallyWorldPortal.formatScore(label,value:3500,open:false)
    XCTAssertTrue(label.text?.contains("10.000") == true)
    XCTAssertTrue(label.attributedText?.attribute(.attachment,at:(label.attributedText?.length ?? 1)-1,
      effectiveRange:nil) is NSTextAttachment)
    RallyWorldPortal.formatScore(label,value:9500,open:true)
    XCTAssertEqual(label.accessibilityLabel,"Portal geöffnet")
  }

  func testArrestRemovesPurchasesButKeepsFreeGear() {
    let key="room_rallye.native.cash.v1"
    let cash=UserDefaults.standard.object(forKey:key)
    defer { UserDefaults.standard.set(cash,forKey:key) }
    var bag=RallyInventory()
    XCTAssertTrue(bag.pick(.sword))
    XCTAssertTrue(bag.pick(.blaster))
    for item in RallyItem.allCases where item.price>0 { XCTAssertTrue(bag.purchase(item)) }
    bag.enterVehicle()
    bag.boosting=true
    bag.confiscate()
    XCTAssertEqual(bag.cash,0)
    XCTAssertEqual(RallyInventory.starter().cash,0)
    XCTAssertEqual(bag.weapons,[.sword,.blaster])
    XCTAssertEqual(bag.collected.count,2)
    XCTAssertFalse(bag.wings || bag.sirenActive || bag.boosting)
    XCTAssertEqual(bag.remaining,0)
    XCTAssertFalse(bag.purchase(.nos))
  }

  @MainActor func testArrestKeepsStoryAndPermanentUnlock() {
    let name="arrest."+UUID().uuidString
    let defaults=UserDefaults(suiteName:name)!
    defer { defaults.removePersistentDomain(forName:name) }
    let records=RallyRecords(defaults:defaults)
    records.advanceStory(.start)
    records.advanceStory(.signal)
    records.awardPursuit(130)
    XCTAssertEqual(records.deductArrestPenalty(),130)
    XCTAssertEqual(records.best["total"]?.value,0)
    XCTAssertEqual(records.deductArrestPenalty(),0)
    records.awardPursuit(10000)
    XCTAssertEqual(records.deductArrestPenalty(),500)
    let saved=RallyRecords(defaults:defaults)
    XCTAssertEqual(saved.best["total"]?.value,9500)
    XCTAssertEqual(saved.chapter.signals,1)
    XCTAssertTrue(defaults.bool(forKey:"rally.portal"))
  }

  func testRaceUsesShortVerifiedStripWhenDistantGateIsMissing() throws {
    let course = RallyCourse(start:.zero,gates:[[0,0,0.72]],normals:[[0,0,1]])
    var map = RallyFloorMap()
    var driver = RallyRaceDriver(RallyDrivingStyle.opponents[0])
    let p = SIMD3<Float>(0.053,0,0.08)
    for x in -2...2 { for z in -2...3 {
      let cell = RallyCell(x,z)
      map.observe(cell,floor:0.006,time:0)
      map.observe(cell,floor:0.006,time:1)
    } }
    XCTAssertFalse(course.supports(course.gates[0],radius:0.015,map:map))
    driver.plan(from:p,gate:0,track:course,half:[0.01,0.008,0.02],neighbors:[],map:map,boxes:[])
    let next = try XCTUnwrap(driver.waypoint)
    XCTAssertGreaterThan(next.z,p.z)
    XCTAssertEqual(simd_distance(p,next),0.09,accuracy:0.001)
    driver.plan(from:p,gate:0,track:course,half:[0.01,0.008,0.02],neighbors:[],map:RallyFloorMap(),boxes:[])
    XCTAssertNil(driver.waypoint)
  }

  func testRivalsLeaveBrakedGridUnderJoltPower() throws {
    let course = RallyCourse(start:.zero,gates:[[0,0,0.72]],normals:[[0,0,1]])
    let world = DBJoltWorld()
    installGround(in:world)
    try world.prepareVehicle(at:.zero,heading:0,profile:"compact")
    world.setPaused(false)
    var inputs = [RaceDriverInput]()
    for (i,lane) in RallyCourse.lanes.enumerated() {
      let spawn = course.gridPosition(lane)
      var driver = RallyRaceDriver(RallyDrivingStyle.opponents[i])
      XCTAssertTrue(driver.updateLaunch(position:spawn,gate:0,lane:lane,track:course))
      let aim = try XCTUnwrap(driver.waypoint)
      XCTAssertEqual(aim.x,spawn.x,accuracy:0.0001)
      XCTAssertGreaterThan(aim.z,spawn.z)
      XCTAssertFalse(course.gridIsClear { simd_distance($0,aim) > 0.005 })
      XCTAssertFalse(driver.updateLaunch(position:aim,gate:0,lane:lane,track:course))
      inputs.append(RaceDriverInput(id:UUID(),spawn:spawn,heading:0,profile:StreetModel.allCases[i%3].rawValue))
    }
    func send(_ input: RaceDriverInput) {
      world.driveOpponent(input.id,from:input.spawn,heading:0,profile:input.profile,
        throttle:input.throttle,steering:input.steer,brake:input.brake)
    }
    inputs.forEach(send)
    for _ in 0..<60 { _ = world.step(1.0/60) }
    let grid = world.step(0)
    for _ in 0..<15 {
      for i in inputs.indices {
        inputs[i].pedals(gas:0.6,braking:0,dt:1.0/15)
        XCTAssertEqual(inputs[i].brake,0)
        XCTAssertGreaterThan(inputs[i].throttle,0)
        send(inputs[i])
      }
      for _ in 0..<4 { _ = world.step(1.0/60) }
    }
    let moving = world.step(0)
    for input in inputs {
      let key = input.id.uuidString
      let start = try XCTUnwrap(grid.opponents[key])
      let end = try XCTUnwrap(moving.opponents[key])
      XCTAssertGreaterThan(end.positionZ,start.positionZ+0.005)
    }
  }

  func testRaceStartKeepsFourOpponentsBehindPlayerAndLaneOpen() {
    for n: SIMD3<Float> in [[0,0,1],[0,0,-1],[1,0,0],[-1,0,0]] {
      let course = RallyCourse(start:.zero,gates:[n*0.72],normals:[n])
      let slots = [-2,-1,1,2].map { course.gridPosition($0) }
      for (i,p) in slots.enumerated() {
        XCTAssertLessThan(simd_dot(p,n),0)
        XCTAssertGreaterThan(abs(simd_dot(p,[n.z,0,-n.x])),0.04)
        for q in slots.dropFirst(i+1) { XCTAssertGreaterThan(simd_distance(p,q),0.06) }
      }
      XCTAssertFalse(course.gridIsClear { simd_distance($0,n*0.085) > 0.01 })
    }
  }

  func testRacePlansOnConnectedFloorWithoutBuildings() throws {
    var map = RallyFloorMap()
    XCTAssertNil(RallyCourse.plan(near:.zero,map:map,clear:{ _ in true }))
    for x in -10...10 { for z in -10...10 {
      let cell = RallyCell(x,z)
      map.observe(cell,floor:0,time:0); map.observe(cell,floor:0,time:1)
    } }
    let course = try XCTUnwrap(RallyCourse.plan(near:.zero,map:map,clear:{ _ in true }))
    XCTAssertGreaterThanOrEqual(course.gates.count,8)
    var previous = course.start
    for gate in course.gates {
      XCTAssertGreaterThanOrEqual(simd_distance(previous,gate),0.319)
      previous = gate
    }
    XCTAssertEqual(simd_distance(course.start,course.gates[0]),0.72,accuracy:0.001)
    XCTAssertLessThanOrEqual(course.gates.count,15)
    XCTAssertTrue(course.gates.allSatisfy { map.covers($0,radius:0.048) })
    XCTAssertNil(RallyCourse.plan(near:.zero,map:map,clear:{ _ in false }))
  }

  func testRacingStylesBrakeAheadOfBendsAndChooseDistinctLines() throws {
    let styles = RallyDrivingStyle.opponents
    XCTAssertEqual(Set(styles.map(\.line)).count, 4)
    let course = RallyCourse(start:.zero, gates:[[0,0,0.2],[0.2,0,0.2]], normals:[[0,0,1],[1,0,0]])
    var map = RallyFloorMap()
    for x in -4...4 { for z in -4...4 {
      let cell = RallyCell(x,z)
      map.observe(cell,floor:0,time:0)
      map.observe(cell,floor:0,time:1)
    } }
    var targets: [Float] = []
    for style in styles {
      XCTAssertLessThan(style.targetSpeed(bend:1,distance:0.05,headingError:0), style.cruise)
      var driver = RallyRaceDriver(style)
      driver.plan(from:.zero,gate:0,track:course,half:[0.01,0.008,0.02],
                  neighbors:[],map:map,boxes:[])
      let target = try XCTUnwrap(driver.waypoint)
      XCTAssertLessThan(abs(target.x),course.halfWidth(at:0))
      targets.append(target.x)
    }
    XCTAssertEqual(Set(targets).count,4)
  }

  func testStoppedVehicleAheadLimitsSpeedWhilePassingLaneStaysClear() {
    let style = RallyDrivingStyle.opponents[0]
    let forward = SIMD3<Float>(0,0,1)
    let leader = RallyRaceNeighbor(position:[0,0,0.04],forward:forward,speed:0,radius:0.02,priority:-1)
    XCTAssertEqual(leader.followingLimit(from:.zero,direction:forward,speed:0.2,style:style,priority:0),0)
    XCTAssertEqual(leader.followingLimit(from:[0.08,0,0],direction:forward,speed:0.2,style:style,priority:0),style.cruise)
  }

  func testGatePlacementChecksPostsAndRunoutBeforeChoosingWidth() {
    var map = RallyFloorMap()
    for x in -4...4 { for z in -4...4 {
      let cell = RallyCell(x,z)
      map.observe(cell,floor:0,time:0)
      map.observe(cell,floor:0,time:1)
    } }
    let normal = SIMD3<Float>(0,0,1)
    let nearFurniture: (SIMD3<Float>) -> Bool = { $0.x < 0.08 }
    XCTAssertFalse(RallyCourse.fitsGate(at:.zero,normal:normal,halfWidth:0.092,map:map,clear:nearFurniture))
    XCTAssertTrue(RallyCourse.fitsGate(at:.zero,normal:normal,halfWidth:0.062,map:map,clear:nearFurniture))
    XCTAssertFalse(RallyCourse.fitsGate(at:.zero,normal:normal,halfWidth:0.062,map:map,clear:{ $0.z < 0.03 }))
  }

  func testSweptCheckpointAtBoostSpeedInEitherDirection() {
    let course = RallyCourse(start:[0,0,-1],gates:[[0,0,0]],normals:[[0,0,1]])
    XCTAssertTrue(course.crossed(0,from:[0,0.012,-0.25],to:[0,0.012,0.25]))
    XCTAssertTrue(course.crossed(0,from:[0,0.012,0.25],to:[0,0.012,-0.25]))
    XCTAssertFalse(course.crossed(0,from:[0.2,0.012,-0.25],to:[0.2,0.012,0.25]))
  }

  func testFloorBreachRequiresCrossingASolidSlabInsideItsFootprint() {
    func crossed(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Bool {
      RallyFloorBreach.crossed(from:a,to:b,center:.zero,extent:[1,1],yaw:0)
    }
    XCTAssertFalse(crossed([0,0.2,0],[0,0.012,0]))
    XCTAssertFalse(crossed([0,0.01,0],[0,-0.026,0]))
    XCTAssertFalse(crossed([0.55,0.01,0],[0.49,-0.08,0]))
    XCTAssertTrue(crossed([0,-0.04,0],[0,-0.06,0]))
  }

  func testOffroadWithoutFloorKeepsAllWheelsAndSkipsZeroStep() throws {
    let world = DBJoltWorld()
    try world.prepareVehicle(at:[0,0.5,0],heading:0,profile:"offroad")
    world.setPaused(false)
    let initial = world.step(0)
    XCTAssertEqual(initial.simulationStep,0)
    XCTAssertEqual(initial.timeStep,0)
    for _ in 0..<20 {
      let airborne = world.step(1.0/60)
      XCTAssertTrue(airborne.success)
      XCTAssertEqual(airborne.wheels.count,4)
      XCTAssertEqual(airborne.groundedWheelCount,0)
      XCTAssertNotNil(airborne.chassis?.matrix)
      XCTAssertTrue(airborne.wheels.allSatisfy { $0.matrix != nil })
    }
    let before = world.step(0)
    let delayed = world.step(5)
    XCTAssertEqual(delayed.simulationStep-before.simulationStep,4)
    XCTAssertEqual(world.step(0).simulationStep,delayed.simulationStep)
  }

  func testOffroadLandsWithFourValidWheelTransformsAfterGliding() throws {
    let world = DBJoltWorld()
    installGround(in:world)
    try world.prepareVehicle(at:[0,0.12,0],heading:0,profile:"offroad")
    world.setWingsInstalled(true)
    world.setPaused(false)
    var state = world.step(1.0/60)
    XCTAssertEqual(state.groundedWheelCount,0)
    for _ in 0..<120 {
      state = try SerializedJoltWorld.decode(world.step(1.0/60)).get()
      XCTAssertEqual(state.wheels.count,4)
    }
    XCTAssertEqual(state.groundedWheelCount,4)
  }

  func testSideAndInvertedOrientationsDecodeWithUnloadedWheels() throws {
    for angle in [Float.pi/2,Float.pi,Float.pi*1.5] {
      let state = DBJoltVehicleState()
      func pose(_ index: Int) -> DBJoltTransform {
        let t = DBJoltTransform()
        t.wheelIndex = index
        t.rotationZ = sin(angle/2)
        t.rotationW = cos(angle/2)
        return t
      }
      state.chassis = pose(-1)
      state.wheels = (0..<4).map(pose)
      state.success = true
      XCTAssertEqual(try SerializedJoltWorld.decode(state).get().groundedWheelCount,0)
    }
  }

  func testRejectedWheelSnapshotCanBeRebuiltAtLastGroundContact() throws {
    let world = DBJoltWorld()
    installGround(in:world)
    try world.prepareVehicle(at:.zero,heading:0,profile:"offroad")
    world.setPaused(false)
    var valid = world.step(1.0/60)
    for _ in 0..<60 { valid = world.step(1.0/60) }
    let chassis = try XCTUnwrap(valid.chassis)
    XCTAssertEqual(valid.groundedWheelCount,4)
    let restart = SIMD3<Float>(chassis.positionX,valid.supportHeight,chassis.positionZ)
    valid.wheels[2].rotationW = .nan
    XCTAssertThrowsError(try SerializedJoltWorld.decode(valid).get())
    try world.prepareVehicle(at:restart,heading:0,profile:"offroad")
    world.setPaused(false)
    let repaired = try SerializedJoltWorld.decode(world.step(1.0/60)).get()
    XCTAssertEqual(repaired.vehicleCount,1)
    XCTAssertEqual(repaired.bodyCount,valid.bodyCount)
    XCTAssertEqual(repaired.wheels.count,4)
  }

  func testRecoveryIsBoundedAndInvalidRotationsStayOutOfRealityKit() {
    var budget = RallyRecoveryBudget()
    XCTAssertTrue(budget.take(at:0))
    XCTAssertFalse(budget.take(at:2))
    XCTAssertTrue(budget.take(at:15))
    XCTAssertTrue(budget.take(at:30))
    XCTAssertFalse(budget.take(at:100))
    let t = DBJoltTransform()
    t.rotationW = 0
    XCTAssertNil(t.matrix)
    t.rotationW = .nan
    XCTAssertNil(t.matrix)
    t.rotationW = 1
    t.positionY = .infinity
    XCTAssertNil(t.matrix)
  }

  func testInvalidScalarBridgeDataIsDetectableBySwift() {
    let value = DBJoltTransform()
    value.rotationW = .nan
    XCTAssertFalse(isFinite(value))
    let norm = value.rotationX * value.rotationX + value.rotationY * value.rotationY
      + value.rotationZ * value.rotationZ + value.rotationW * value.rotationW
    XCTAssertFalse(norm.isFinite)
  }

  func testStepWithoutVehicleReturnsSpecificBridgeError() {
    let state = DBJoltWorld().step(1.0 / 60.0)
    XCTAssertFalse(state.success)
    XCTAssertEqual(state.errorCode, 11)
    XCTAssertEqual(state.operation, "step.validate-vehicle")
    XCTAssertEqual(state.expectedWheelCount, 4)
    XCTAssertEqual(state.outputWheelCount, 0)
  }

}

final class RallyRaceHUDTests: XCTestCase {
  @MainActor
  func testRacePanelFitsBesideVehicleTelemetryInLandscape() {
    for width: CGFloat in [568, 667, 812, 932] {
      let root = UIView(frame: CGRect(x: 0, y: 0, width: width, height: 320))
      let telemetry = UIView()
      root.addSubview(telemetry)
      telemetry.translatesAutoresizingMaskIntoConstraints = false
      NSLayoutConstraint.activate([
        telemetry.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -60),
        telemetry.widthAnchor.constraint(equalToConstant: 112),
        telemetry.topAnchor.constraint(equalTo: root.topAnchor, constant: 8),
        telemetry.heightAnchor.constraint(equalToConstant: 46)
      ])
      let race = RallyRace(root: root, telemetry: telemetry)
      race.overlay.isHidden = false
      root.layoutIfNeeded()
      let bounds = race.overlay.frame
      XCTAssertGreaterThanOrEqual(bounds.width, 190)
      XCTAssertEqual(bounds.midX, root.bounds.midX, accuracy: 1)
      XCTAssertLessThanOrEqual(bounds.maxX + 8, telemetry.frame.minX + 1)
    }
  }
}

extension RunnerTests {
  func testDigitalBillsPayOnlyOnceInOrder() {
    var bills = RallyDigitalBills()
    var ids = Set<String>()
    var total = 0
    func credit(_ id: String, _ amount: Int) -> Bool {
      total += amount
      return ids.insert(id).inserted
    }
    XCTAssertFalse(bills.collect("bill:1000", credit:credit))
    XCTAssertFalse(bills.collect("bill:1:500", credit:credit))
    XCTAssertTrue(bills.collect("bill:1", credit:credit))
    XCTAssertFalse(bills.collect("bill:1", credit:credit))
    XCTAssertTrue(bills.collect("bill:2", credit:credit))
    XCTAssertEqual(total,100)
    XCTAssertEqual(ids.count,2)
  }

  @MainActor func testDigitalPayloadIncludesGarageAndMissionCatalog() throws {
    var inventory = RallyInventory.starter()
    XCTAssertTrue(inventory.pick(.siren))
    let source = try XCTUnwrap(RallyDigitalView.payload(map: #"{"preset":"living-room","points":10}"#,
      vehicle:"offroad", progress:RallyMissionProgressStore(), inventory:inventory))
    let payload = try JSONSerialization.jsonObject(with: Data(source.utf8)) as? [String: Any]
    XCTAssertEqual(payload?["vehicle"] as? String, "offroad")
    XCTAssertEqual(payload?["gear"] as? [Int], [2])
    XCTAssertEqual(payload?["points"] as? Int, 10)
    let catalog = try XCTUnwrap(payload?["catalog"] as? [[String:Any]])
    XCTAssertEqual(catalog.compactMap { $0["id"] as? String }, RallyMissionCatalog.all.map(\.id))
  }

  @MainActor func testBuiltInLivingRoomUsesCurrentPointsWithoutASavedMap() throws {
    let source = try RallyWorldMenu.map(for: "living-room", points: 150)
    let payload = try JSONSerialization.jsonObject(with: Data(source.utf8)) as? [String: Any]
    XCTAssertEqual(payload?["preset"] as? String, "living-room")
    XCTAssertEqual(payload?["points"] as? Int, 150)
    XCTAssertNil(payload?["cells"])
  }

  func testApartmentReplacesLegacyGeometryWithoutDuplicatingSave() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = RallyWorldStore(directory: directory)
    try store.save(#"{"cells":[[0,0]],"points":10000}"#)
    try store.save(#"{"cells":[[0,0]],"points":10000,"floorPhoto":"floor","surfaces":[{"photo":"surface","kind":"table","x":1,"z":2,"width":0.8,"depth":1.1,"height":0.75,"yaw":0.6}]}"#)
    let files = try store.files()
    XCTAssertEqual(files.count,1)
    let replay = try store.replay(id:files[0].lastPathComponent,points:13000)
    let map = try JSONDecoder().decode(RallyWorldStore.MapData.self,from:Data(replay.utf8))
    XCTAssertEqual(map.points,13000)
    XCTAssertEqual(map.surfaces?.first?.kind,"table")
    XCTAssertEqual(map.surfaces?.first?.yaw,0.6)
    XCTAssertEqual(map.surfaces?.first?.photo,"surface")
    XCTAssertEqual(map.floorPhoto,"floor")
  }

  func testSavedWorldsSurviveRestartAndIgnoreScoreAndCellOrder() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = RallyWorldStore(directory: directory)
    XCTAssertTrue(try store.files().isEmpty)
    XCTAssertThrowsError(try store.save(#"{"cells":[[1,2]],"points":0}"#))
    try store.save(#"{"cells":[[0,0],[1,0]],"points":10000}"#)
    try store.save(#"{"cells":[[1,0],[0,0]],"points":10150}"#)
    try store.save(#"{"cells":[[0,0],[0,1]],"points":10150}"#)
    let reopened = RallyWorldStore(directory: directory)
    let files = try reopened.files()
    XCTAssertEqual(files.count, 2)
    let id = try XCTUnwrap(files.first?.lastPathComponent)
    let map = try reopened.replay(id: id, points: 10300)
    let data = try JSONSerialization.jsonObject(with: Data(map.utf8)) as? [String: Any]
    XCTAssertEqual(data?["points"] as? Int, 10300)
    XCTAssertEqual(data?["cells"] as? [[Int]], [[0,0],[1,0]])
    XCTAssertThrowsError(try reopened.replay(id: "../missing", points: 0))
  }
}

extension RunnerTests {
  @MainActor func testStoryCheckpointsAndPortalRetry() {
    for seed in [0, 12450] {
      let name = "story."+UUID().uuidString
      let defaults = UserDefaults(suiteName:name)!
      defer { defaults.removePersistentDomain(forName:name) }
      if seed > 0 {
        let legacy = #"{"total":{"value":12450,"vehicle":"sport","upgrades":[],"date":0}}"#
        defaults.set(Data(legacy.utf8),forKey:"rally.personal.v1")
      }
      var records = RallyRecords(defaults:defaults)
      let steps: [RallyStoryProgress.Step] = [.start,.pickup,.signal,.signal,.gate,.signal,
        .signal,.delivery,.pickup,.pickup,.delivery,.delivery,.gate,.gate,.gate,.gate,.arrival,.gate,.gate]
      for (index,step) in steps.enumerated() {
        records.advanceStory(step)
        let saved = records.chapter
        records = RallyRecords(defaults:defaults)
        XCTAssertEqual(records.chapter,saved)
        XCTAssertEqual(saved.mission,index < 5 ? 0 : index < 10 ? 1 : 2)
        XCTAssertEqual(saved.boarded,index >= 8)
        XCTAssertEqual(saved.key,index >= 10)
        XCTAssertEqual(saved.open,index >= 17)
        let award = index < 5 ? 0 : index < 10 ? 2000 : index < 17 ? 5000 : 10000
        XCTAssertEqual(records.best["total"]?.value,Double(seed+award))
      }
      var callbacks = 0
      let ready = { callbacks += 1; records.advanceStory(.arrival) }
      var crossing = RallyStoryCrossing(arrival:ready)
      crossing.close()
      crossing.ready()
      XCTAssertFalse(records.chapter.arrived)
      XCTAssertTrue(records.chapter.open)
      crossing.arrival = ready
      crossing.ready()
      crossing.ready()
      crossing.close()
      XCTAssertEqual(callbacks,1)
      records.advanceStory(.arrival)
      records.advanceStory(.start)
      records.awardPursuit(5)
      let restored = RallyRecords(defaults:defaults)
      XCTAssertEqual(restored.chapter.mission,3)
      XCTAssertTrue(restored.chapter.arrived)
      XCTAssertEqual(restored.best["total"]?.value,Double(seed+10005))
    }
  }

  func testStoryTrackingAndSingleRoom() {
    let old = SIMD3<Float>(2,0,0), fresh = SIMD3<Float>(0,0,1)
    XCTAssertEqual(RallyStoryProgress.destination([old,fresh],from:.zero,excluding:[old]) { _ in true },fresh)
    XCTAssertEqual(RallyStoryProgress.destination([old,fresh],from:.zero,excluding:[]) { $0 != old },fresh)
    XCTAssertEqual(RallyStoryProgress.destination([old],from:.zero,excluding:[]) { _ in false },nil)
    var p = RallyStoryProgress()
    _ = p.apply(.start)
    _ = p.apply(.signal,tracking:false)
    XCTAssertEqual(p.signals,0)
    for _ in 0..<3 { _ = p.apply(.signal) }
    _ = p.apply(.pickup)
    XCTAssertFalse(p.mayPlaceLocal(after:23.9))
    XCTAssertTrue(p.mayPlaceLocal(after:24))
    _ = p.apply(.delivery)
    XCTAssertEqual(p.apply(.gate,tracking:false),0)
    XCTAssertEqual(p.gates,0)
  }
}
