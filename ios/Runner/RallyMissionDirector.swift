import Foundation
import simd

struct RallyMissionPursuitRequest: Equatable, Sendable {
  let stars: Int
  let origin: SIMD3<Float>
}

struct RallyMissionRaceLaunchRequest: Sendable {
  let missionID: UUID
  let course: RallyCourse
  let variant: RallyMissionRaceVariant
}

/// Event-driven mission state machine & orchestrator.
/// Pure Swift/Foundation/simd — zero ARView or ARSession dependency so all 25+ tests run deterministically.
final class RallyMissionDirector {
  let config: RallyMissionConfiguration
  let generator: RallyMissionGenerator
  let progress: RallyMissionProgressStore

  private(set) var offers: [RallyMissionOffer] = []
  private(set) var previewedOffer: RallyMissionOffer?
  private(set) var activeMission: RallyMissionInstance?
  private(set) var lastResult: RallyMissionResult?
  private(set) var pendingActionPrompt: RallyMissionActionPrompt?
  private(set) var pendingPursuitRequest: RallyMissionPursuitRequest?
  private(set) var pendingRaceLaunch: RallyMissionRaceLaunchRequest?
  private(set) var lastOfferGenerationTime: TimeInterval = -.infinity
  private(set) var resultExpiresAt: TimeInterval = 0
  private(set) var activeMissionVehicleID: UUID?
  private(set) var cleanupCount = 0
  private var lastAcceptedOffer: RallyMissionOffer?

  func reserves(_ box: RallyObstacleBox) -> Bool {
    if offers.contains(where: { $0.overlaps(box) }) { return true }
    guard hasActiveMission, let mission = activeMission else { return false }
    if lastAcceptedOffer?.overlaps(box) == true { return true }
    return mission.objectives.contains { objective in
      guard let p = objective.targetPoint else { return false }
      return box.blocks(p,margin:0.046)
    }
  }
  private var resultSeed = 0

  /// Optional external hooks (wired by ArRacingView in Commit 9).
  var onMissionCompleted: ((RallyMissionResult, String) -> Void)?
  var onMissionFailed: ((RallyMissionResult) -> Void)?
  var onMissionCleanup: ((UUID?) -> Void)?

  init(
    config: RallyMissionConfiguration = .default,
    generator: RallyMissionGenerator? = nil,
    progress: RallyMissionProgressStore = RallyMissionProgressStore()
  ) {
    self.config = config
    self.generator = generator ?? RallyMissionGenerator(config: config)
    self.progress = progress
  }

  // MARK: - Queries

  var hasActiveMission: Bool {
    guard let m = activeMission else { return false }
    return m.state == .accepted || m.state == .active || m.state == .paused
  }

  var suppressesStandaloneRaceReward: Bool {
    guard let m = activeMission, hasActiveMission else { return false }
    return m.definition.kind == .raceChallenge
  }

  var activeGiverColorHex: UInt32? {
    guard let m = activeMission else { return nil }
    return RallyMissionGiver.giver(for: m.definition.giverID).colorHex
  }

  var activeTargetPoint: SIMD3<Float>? {
    guard let m = activeMission, hasActiveMission, let obj = m.currentObjective else { return nil }
    return obj.targetPoint
  }

  var treasurePingInterval: TimeInterval? {
    guard let m = activeMission, m.state == .active,
          m.definition.kind == .treasureHunt,
          let target = m.currentObjective?.targetPoint,
          let pos = m.lastSamplePosition else { return nil }
    let dist = simd_distance(pos, target)
    guard dist <= config.treasurePingMaxRadius else { return nil }
    let ratio = Double(max(0, min(1, dist / config.treasurePingMaxRadius)))
    return 0.22 + ratio * 1.25
  }

  var treasureGlowIntensity: Float? {
    guard let m = activeMission, m.state == .active,
          m.definition.kind == .treasureHunt,
          let target = m.currentObjective?.targetPoint,
          let pos = m.lastSamplePosition else { return nil }
    let dist = simd_distance(pos, target)
    guard dist <= config.treasurePingMaxRadius else { return nil }
    return max(0, min(1, 1 - dist / config.treasurePingMaxRadius))
  }

  var repairProgressFraction: Double {
    guard let m = activeMission, m.repairing else { return 0 }
    return min(1, max(0, m.repairElapsed / max(0.1, config.repairDuration)))
  }

  var activePrecisionLayout: RallyPrecisionLayout? {
    guard let m = activeMission, hasActiveMission else { return nil }
    return m.precisionLayout
  }

  /// Checks whether the player's chassis brushed any virtual precision cone.
  /// Avoids adding extra Jolt rigid bodies for temporary cones.
  @discardableResult
  func checkPrecisionConeHits(at position: SIMD3<Float>, vehicleRadius: Float = 0.022) -> Int? {
    guard var mission = activeMission, mission.state == .active,
          let layout = mission.precisionLayout else { return nil }
    for (index, cone) in layout.cones.enumerated() where !mission.hitConeIndices.contains(index) {
      if hypot(position.x - cone.x, position.z - cone.z) < vehicleRadius + 0.008 {
        mission.hitConeIndices.insert(index)
        mission.coneHits += 1
        for i in mission.bonuses.indices where mission.bonuses[i].kind == .flawlessPrecision {
          mission.bonuses[i].status = .failed
        }
        activeMission = mission
        return index
      }
    }
    return nil
  }

  // MARK: - Offer Refresh & Preview (NEVER auto-starts)

  @discardableResult
  func refreshOffers(
    profile: RallyEnvironmentProfile,
    map: RallyFloorMap,
    playerPosition: SIMD3<Float>,
    vehicleProfile: String,
    vehicleWidth: Float = 0.026,
    turnRadius: Float = 0.085,
    brakingDistance: Float = 0.06,
    trafficVehicles: [RallyTrafficVehicleDescriptor],
    currentJumpRecord: Double,
    playTime: TimeInterval,
    force: Bool = false, limit: Int = Int.max, allowRace: Bool = true
  ) -> [RallyMissionOffer] {
    guard !hasActiveMission else { return [] }
    guard force || playTime - lastOfferGenerationTime >= config.maxOfferGenerationCooldown else { return [] }
    lastOfferGenerationTime = playTime
    let maxOffers = min(max(0,limit),config.maxWorldOffers, RallyRoomDensity.forCells(profile.confirmedCells).maxMissionOffers)
    if offers.count > maxOffers {
      let previewID = previewedOffer?.id
      while offers.count > maxOffers {
        let removable = offers.indices.filter { maxOffers == 0 || offers[$0].id != previewID }
        guard let dropIndex = removable.max(by: { lhs, rhs in
          simd_distance_squared(offers[lhs].markerPosition, playerPosition) <
            simd_distance_squared(offers[rhs].markerPosition, playerPosition)
        }) else { break }
        if offers[dropIndex].id == previewID { previewedOffer = nil }
        offers.remove(at: dropIndex)
      }
    }
    guard offers.count < maxOffers else { return [] }

    let candidates = generator.generateOffers(
      profile: profile,
      map: map,
      playerPosition: playerPosition,
      vehicleProfile: vehicleProfile,
      vehicleWidth: vehicleWidth,
      turnRadius: turnRadius,
      brakingDistance: brakingDistance,
      trafficVehicles: trafficVehicles,
      progress: progress,
      existingOffers: offers,
      currentJumpRecord: currentJumpRecord,
      playTime: playTime
    )
    let created = Array(candidates.filter { allowRace || $0.definition.kind != .raceChallenge }
      .prefix(maxOffers - offers.count))
    offers.append(contentsOf: created)
    return created
  }

  /// Opens offer details only after conscious user action (button tap).
  @discardableResult
  func openOfferPreview(id: UUID) -> RallyMissionOffer? {
    guard !hasActiveMission, let offer = offers.first(where: { $0.id == id }) else { return nil }
    previewedOffer = offer
    return offer
  }

  func dismissOfferPreview() {
    previewedOffer = nil
  }

  // MARK: - Accept / Cancel / Retry

  @discardableResult
  func acceptOffer(
    id: UUID,
    initialVehicleID: UUID?,
    currentJumpRecord: Double = 0,
    currentStuntTotal: Int = 0
  ) -> Bool {
    guard !hasActiveMission,
          let index = offers.firstIndex(where: { $0.id == id }) else { return false }
    let offer = offers[index]
    guard offer.state.canTransition(to: .accepted) else { return false }

    let objectives = buildObjectives(for: offer)
    guard !objectives.isEmpty else { return false }
    let bonuses = buildBonuses(for: offer)

    var instance = RallyMissionInstance(
      id: UUID(),
      offerID: offer.id,
      rewardID: "mission.\(offer.definition.id).\(UUID().uuidString)",
      definition: offer.definition,
      state: .accepted,
      objectives: objectives,
      bonuses: bonuses,
      timeLimit: offer.timeLimit,
      missionVehicleID: offer.targetVehicleID,
      initialVehicleID: initialVehicleID,
      baselineJumpRecord: currentJumpRecord,
      baselineStuntTotal: currentStuntTotal,
      precisionLayout: offer.precisionLayout,
      rampCandidate: offer.rampCandidate,
      raceCourse: offer.raceCourse
    )
    instance.taxiRating.targetDuration = max(20, offer.timeLimit * 0.72)

    guard instance.state.canTransition(to: .active) else { return false }
    instance.state = .active
    if !instance.objectives.isEmpty {
      instance.objectives[0].status = .active
    }

    lastAcceptedOffer = offer
    offers.remove(at: index)
    previewedOffer = nil
    lastResult = nil
    activeMission = instance
    activeMissionVehicleID = offer.targetVehicleID

    if let course = offer.raceCourse, let variant = offer.definition.raceVariant {
      pendingRaceLaunch = RallyMissionRaceLaunchRequest(missionID: instance.id, course: course, variant: variant)
      instance.raceStarted = true
      activeMission = instance
    }
    return true
  }

  @discardableResult
  func cancelActiveMission(reason: RallyMissionFailureReason = .playerCancelled) -> Bool {
    guard var mission = activeMission,
          mission.state.canTransition(to: .cancelled) else { return false }
    mission.state = .cancelled
    mission.failureReason = reason
    if mission.objectives.indices.contains(mission.currentObjectiveIndex) {
      mission.objectives[mission.currentObjectiveIndex].status = .cancelled
    }
    let vehicleToRelease = activeMissionVehicleID
    activeMission = nil
    activeMissionVehicleID = nil
    pendingPursuitRequest = nil
    pendingRaceLaunch = nil
    pendingActionPrompt = nil
    cleanupCount += 1
    onMissionCleanup?(vehicleToRelease)
    return true
  }

  @discardableResult
  func retryLastMission(
    initialVehicleID: UUID?,
    currentJumpRecord: Double = 0,
    currentStuntTotal: Int = 0
  ) -> Bool {
    guard !hasActiveMission, let offer = lastAcceptedOffer else { return false }
    var reopened = offer
    reopened.state = .offered
    offers.insert(reopened, at: 0)
    return acceptOffer(
      id: reopened.id,
      initialVehicleID: initialVehicleID,
      currentJumpRecord: currentJumpRecord,
      currentStuntTotal: currentStuntTotal
    )
  }

  func dismissResult() {
    lastResult = nil
  }

  func consumePursuitRequest() -> RallyMissionPursuitRequest? {
    defer { pendingPursuitRequest = nil }
    return pendingPursuitRequest
  }

  func consumeRaceLaunchRequest() -> RallyMissionRaceLaunchRequest? {
    defer { pendingRaceLaunch = nil }
    return pendingRaceLaunch
  }

  // MARK: - Objective Builders (all 10 mission kinds)

  func buildObjectives(for offer: RallyMissionOffer) -> [RallyMissionObjective] {
    let def = offer.definition
    let p0 = offer.targetPoints.first ?? offer.markerPosition
    let p1 = offer.targetPoints.count > 1 ? offer.targetPoints[1] : p0

    switch def.kind {
    case .expressDelivery:
      return [
        RallyMissionObjective(
          kind: .collectItem,
          instruction: "Fahre zum Abholort und nimm das Paket auf.",
          targetPoint: p0,
          buildingIndex: offer.buildingIndex,
          requiredRadius: config.objectiveReachRadius,
          itemName: "Eilpaket"
        ),
        RallyMissionObjective(
          kind: .deliverItem,
          instruction: "Bringe das Paket rechtzeitig zum Zielgebäude.",
          targetPoint: p1,
          buildingIndex: offer.targetBuildingIndex,
          requiredRadius: config.objectiveReachRadius,
          itemName: "Eilpaket"
        ),
      ]

    case .taxiRide:
      return [
        RallyMissionObjective(
          kind: .pickUpPassenger,
          instruction: "Fahre zum Fahrgast und halte kurz an.",
          targetPoint: p0,
          requiredRadius: config.objectiveReachRadius,
          requireStop: true
        ),
        RallyMissionObjective(
          kind: .dropOffPassenger,
          instruction: "Erkunde den nächsten Raum durch eine offene Tür.",
          targetPoint: offer.targetPoints.count > 1 ? p1 : nil,
          requiredRadius: config.objectiveReachRadius,
          requireStop: true
        ),
      ]

    case .vehicleAcquisition:
      let desc = [offer.targetVehicleColor, offer.targetVehicleModel].compactMap { $0 }.joined(separator: " ")
      let label = desc.isEmpty ? "Zielfahrzeug" : desc
      var steps: [RallyMissionObjective] = [
        RallyMissionObjective(
          kind: .acquireVehicle,
          instruction: "Finde und übernimm: \(label).",
          targetPoint: p0,
          targetVehicleID: offer.targetVehicleID,
          requiredVehicleType: offer.targetVehicleModel,
          requiredVehicleColor: offer.targetVehicleColor,
          requiredRadius: config.objectiveReachRadius
        ),
      ]
      if def.wantedStars > 0 {
        steps.append(RallyMissionObjective(
          kind: .escapePolice,
          instruction: "Schüttle die Polizei ab!",
          requiredWantedStars: def.wantedStars
        ))
      }
      steps.append(RallyMissionObjective(
        kind: .deliverVehicle,
        instruction: "Liefere den Wagen bei der Zielgarage ab.",
        targetPoint: p1,
        targetVehicleID: offer.targetVehicleID,
        requiredRadius: config.objectiveReachRadius
      ))
      return steps

    case .cashTransport:
      var steps: [RallyMissionObjective] = [
        RallyMissionObjective(
          kind: .driveToLocation,
          instruction: "Fahre zum markierten Gebäude.",
          targetPoint: p0,
          buildingIndex: offer.buildingIndex,
          requiredRadius: config.objectiveReachRadius
        ),
        RallyMissionObjective(
          kind: .exitVehicle,
          instruction: "Steige aus dem Fahrzeug aus.",
          targetPoint: p0,
          buildingIndex: offer.buildingIndex
        ),
        RallyMissionObjective(
          kind: .enterBuilding,
          instruction: "Betritt das Gebäude und hol den Geldkoffer.",
          targetPoint: p0,
          buildingIndex: offer.buildingIndex,
          requiredRadius: 0.055,
          itemName: "Geldkoffer"
        ),
        RallyMissionObjective(
          kind: .enterVehicle,
          instruction: "Steige mit dem Koffer zurück ins Fahrzeug.",
          targetPoint: p0
        ),
      ]
      if def.wantedStars > 0 {
        steps.append(RallyMissionObjective(
          kind: .escapePolice,
          instruction: "Entkomme den Verfolgern!",
          requiredWantedStars: def.wantedStars
        ))
      }
      steps.append(RallyMissionObjective(
        kind: .deliverItem,
        instruction: "Bringe den Geldkoffer sicher zum Ziel.",
        targetPoint: p1,
        buildingIndex: offer.targetBuildingIndex,
        requiredRadius: config.objectiveReachRadius,
        itemName: "Geldkoffer"
      ))
      return steps

    case .getawayDriver:
      return [
        RallyMissionObjective(
          kind: .pickUpPassenger,
          instruction: "Hole die Kontaktperson vor dem Gebäude ab.",
          targetPoint: p0,
          buildingIndex: offer.buildingIndex,
          requiredRadius: config.objectiveReachRadius,
          requireStop: true
        ),
        RallyMissionObjective(
          kind: .escapePolice,
          instruction: "Entkomme der Polizei (\(def.wantedStars) Sterne)!",
          requiredWantedStars: max(2, def.wantedStars)
        ),
        RallyMissionObjective(
          kind: .dropOffPassenger,
          instruction: "Bringe deinen Fahrgast zum sicheren Treffpunkt.",
          targetPoint: p1,
          requiredRadius: config.objectiveReachRadius,
          requireStop: true
        ),
      ]

    case .raceChallenge:
      let total = max(1, offer.raceCourse?.gates.count ?? 4)
      return [
        RallyMissionObjective(
          kind: .finishRace,
          instruction: def.summary,
          targetPoint: offer.raceCourse?.gates.last ?? p0,
          targetValue: Double(total)
        ),
      ]

    case .stuntChallenge:
      return buildStuntObjectives(for: offer)

    case .treasureHunt:
      return [
        RallyMissionObjective(
          kind: .walkToLocation,
          instruction: "Suche das versteckte Signal im Suchbereich.",
          targetPoint: p0,
          requiredRadius: config.treasureCollectRadius
        ),
        RallyMissionObjective(
          kind: .collectItem,
          instruction: "Steige aus und sammle den Schatz ein.",
          targetPoint: p0,
          requiredRadius: config.treasureCollectRadius,
          itemName: def.cosmeticRewardID != nil ? "Seltene Felge" : "Goldener Werkzeugkoffer"
        ),
      ]

    case .roadsideAssistance:
      return [
        RallyMissionObjective(
          kind: .driveToLocation,
          instruction: "Fahre zum Pannenfahrzeug.",
          targetPoint: p0,
          requiredRadius: config.objectiveReachRadius
        ),
        RallyMissionObjective(
          kind: .exitVehicle,
          instruction: "Steige aus.",
          targetPoint: p0
        ),
        RallyMissionObjective(
          kind: .walkToLocation,
          instruction: "Gehe zum Fahrer und repariere das Auto.",
          targetPoint: p0,
          requiredRadius: config.repairReachRadius
        ),
      ]

    case .precisionDriving:
      let variant = def.precisionVariant ?? .forwardPark
      let instruction: String
      let reverse = variant == .reversePark
      switch variant {
      case .slalom: instruction = "Fahre sauber im Slalom bis in die Zielzone."
      case .forwardPark: instruction = "Parke vorwärts exakt in der Markierung ein."
      case .reversePark: instruction = "Parke rückwärts exakt in der Markierung ein."
      case .narrowGates: instruction = "Fahre fehlerfrei durch die engen Tore."
      case .controlledBrake: instruction = "Bremse kontrolliert in der Zielzone ab."
      }
      return [
        RallyMissionObjective(
          kind: .parkVehicle,
          instruction: instruction,
          targetPoint: offer.precisionLayout?.targetZone ?? p0,
          requiredRadius: offer.precisionLayout?.zoneRadius ?? 0.055,
          requireStop: variant == .forwardPark || variant == .reversePark || variant == .controlledBrake,
          requireReverse: reverse
        ),
      ]
    }
  }

  private func buildStuntObjectives(for offer: RallyMissionOffer) -> [RallyMissionObjective] {
    guard let variant = offer.definition.stuntVariant else { return [] }
    let target = offer.stuntTargetValue
    switch variant {
    case .jumpDistance:
      let cm = Int((target * 100).rounded())
      return [RallyMissionObjective(kind: .performJump, instruction: "Springe mindestens \(cm) cm weit.", targetPoint: offer.rampCandidate?.rampApex, targetValue: target)]
    case .airtime:
      return [RallyMissionObjective(kind: .performJump, instruction: String(format: "Erreiche %.2f s Flugzeit.", target), targetPoint: offer.rampCandidate?.rampApex, targetValue: target)]
    case .controlledDrift:
      let cm = Int((target * 100).rounded())
      return [RallyMissionObjective(kind: .performDrift, instruction: "Drifte kontrolliert über \(cm) cm.", targetValue: target)]
    case .stuntPoints:
      return [RallyMissionObjective(kind: .earnStuntPoints, instruction: "Sammle \(Int(target)) Stunt-Punkte.", targetValue: target)]
    case .comboMultiplier:
      return [RallyMissionObjective(kind: .earnStuntPoints, instruction: "Erreiche einen \(Int(target))× Combo-Multiplikator.", targetValue: target)]
    case .cleanLanding:
      return [RallyMissionObjective(kind: .performJump, instruction: "Lande nach einem Sprung sauber auf den Rädern.", targetPoint: offer.rampCandidate?.rampApex, targetValue: 1)]
    case .beatJumpRecord:
      return [RallyMissionObjective(kind: .performJump, instruction: "Überbiete deinen Sprungrekord!", targetPoint: offer.rampCandidate?.rampApex, targetValue: target)]
    }
  }

  private func buildBonuses(for offer: RallyMissionOffer) -> [RallyMissionBonusObjective] {
    let def = offer.definition
    guard def.bonusReward > 0 else { return [] }
    switch def.kind {
    case .expressDelivery:
      return [RallyMissionBonusObjective(kind: .withinTimeLimit(offer.timeLimit * 0.65), reward: def.bonusReward)]
    case .cashTransport:
      return [RallyMissionBonusObjective(kind: .noVehicleDamage, reward: def.bonusReward)]
    case .precisionDriving:
      return [RallyMissionBonusObjective(kind: .flawlessPrecision, reward: def.bonusReward)]
    case .taxiRide:
      return [RallyMissionBonusObjective(kind: .smoothTaxiRide, reward: def.bonusReward)]
    default:
      return [RallyMissionBonusObjective(kind: .noVehicleSwitch, reward: def.bonusReward)]
    }
  }

  // MARK: - Main Event-Driven Update (called at existing 15 Hz decision cadence)

  func tick(_ telemetry: RallyMissionTelemetry) {
    if lastResult != nil && telemetry.playTime >= resultExpiresAt {
      lastResult = nil
    }
    updateOfferPrompt(telemetry)

    guard var mission = activeMission else { return }

    // Technical pauses freeze the monotonic countdown cleanly.
    if !telemetry.trackingNormal {
      pause(reason: .trackingLoss)
      return
    } else if mission.pauseReasons.contains(.trackingLoss) {
      resume(reason: .trackingLoss)
      guard let refreshed = activeMission else { return }
      mission = refreshed
    }

    guard mission.state == .active else { return }

    // Anti-cheat motion plausibility check (rejects teleportation / reset spikes).
    if let lastPos = mission.lastSamplePosition, let lastClock = mission.lastSampleClock {
      let dt = max(0, telemetry.playTime - lastClock)
      let displacement = simd_distance(lastPos, telemetry.position)
      let maxSpeed = telemetry.isOnFoot ? config.maxPlausibleFootSpeed : config.maxPlausibleVehicleSpeed
      if !rrMissionStepPlausible(displacement, dt, maxSpeed) {
        mission.cheatFlagged = true
        mission.lastSamplePosition = telemetry.position
        mission.lastSampleClock = telemetry.playTime
        activeMission = mission
        return
      }
    }
    mission.lastSamplePosition = telemetry.position
    mission.lastSampleClock = telemetry.playTime
    mission.cheatFlagged = false

    // Advance monotonic active clock.
    let stepDT = max(0, min(0.25, telemetry.dt))
    if !(mission.definition.kind == .taxiRide && mission.passengerBoarded && mission.currentObjective?.targetPoint == nil) {
      mission.elapsedActiveTime += stepDT
    }

    // Track vehicle switch accurately by real UUID.
    if let vid = telemetry.vehicleID {
      if let initial = mission.initialVehicleID, initial != vid {
        mission.switchedVehicle = true
        for i in mission.bonuses.indices where mission.bonuses[i].kind == .noVehicleSwitch {
          mission.bonuses[i].status = .failed
        }
      }
    }

    // Track damage, collisions, rollovers and cones.
    if telemetry.vehicleDamagePercent > mission.damageTaken {
      let delta = telemetry.vehicleDamagePercent - mission.damageTaken
      mission.damageTaken = telemetry.vehicleDamagePercent
      mission.taxiRating.damageTaken += delta
      for i in mission.bonuses.indices where mission.bonuses[i].kind == .noVehicleDamage {
        mission.bonuses[i].status = .failed
      }
    }
    if telemetry.hardImpactThisTick { mission.taxiRating.hardCollisions += 1 }
    if telemetry.rolloverThisTick { mission.taxiRating.rollovers += 1 }
    if telemetry.coneHitThisTick {
      mission.coneHits += 1
      for i in mission.bonuses.indices where mission.bonuses[i].kind == .flawlessPrecision {
        mission.bonuses[i].status = .failed
      }
    }
    if telemetry.stuntJumpDistance > 0.05 || telemetry.stuntAirtime > 0.2 {
      mission.jumpsPerformed += 1
    }
    if mission.passengerBoarded {
      mission.taxiRating.actualDuration += stepDT
    }

    // Failure checks.
    if telemetry.vehicleDamagePercent >= 100 && !telemetry.isOnFoot {
      activeMission = mission
      failActiveMission(reason: .vehicleDestroyed, playTime: telemetry.playTime)
      return
    }
    if telemetry.policeBustedThisTick {
      activeMission = mission
      failActiveMission(reason: .arrested, playTime: telemetry.playTime)
      return
    }
    if mission.elapsedActiveTime >= mission.timeLimit {
      activeMission = mission
      failActiveMission(reason: .timeExpired, playTime: telemetry.playTime)
      return
    }

    // Advance active roadside repair timer.
    if mission.repairing && !mission.repairDone {
      mission.repairElapsed += stepDT
      if mission.repairElapsed >= config.repairDuration {
        mission.repairing = false
        mission.repairDone = true
        activeMission = mission
        completeActiveMission(playTime: telemetry.playTime)
        return
      }
      activeMission = mission
      return
    }

    activeMission = mission
    evaluateCurrentObjective(telemetry)
  }

  // MARK: - Objective Evaluation

  private func evaluateCurrentObjective(_ telemetry: RallyMissionTelemetry) {
    guard var mission = activeMission,
          mission.objectives.indices.contains(mission.currentObjectiveIndex) else { return }
    var obj = mission.objectives[mission.currentObjectiveIndex]
    var advance = false
    pendingActionPrompt = nil

    switch obj.kind {
    case .driveToLocation:
      if !telemetry.isOnFoot, let target = obj.targetPoint,
         simd_distance(telemetry.position, target) <= obj.requiredRadius,
         (!obj.requireStop || telemetry.speed <= config.taxiStopSpeed) {
        advance = true
      }

    case .walkToLocation:
      if let target = obj.targetPoint {
        let dist = simd_distance(telemetry.position, target)
        if mission.definition.kind == .roadsideAssistance && telemetry.isOnFoot && dist <= config.repairReachRadius {
          pendingActionPrompt = RallyMissionActionPrompt(
            kind: .repairVehicle,
            title: "REPARIEREN",
            symbolName: "wrench.and.screwdriver.fill",
            targetID: mission.id
          )
        } else if dist <= obj.requiredRadius {
          advance = true
        }
      }

    case .exitVehicle:
      if telemetry.isOnFoot { advance = true }

    case .enterVehicle:
      if !telemetry.isOnFoot {
        if mission.definition.kind == .cashTransport && mission.definition.wantedStars > 0 && !mission.pursuitTriggered {
          mission.pursuitTriggered = true
          pendingPursuitRequest = RallyMissionPursuitRequest(stars: mission.definition.wantedStars, origin: telemetry.position)
        }
        advance = true
      }

    case .enterBuilding:
      if telemetry.isOnFoot, let target = obj.targetPoint,
         simd_distance(telemetry.position, target) <= 0.08,
         !telemetry.isVisitingBuilding {
        pendingActionPrompt = RallyMissionActionPrompt(
          kind: .enterMissionBuilding,
          title: "KOFFER HOLEN",
          symbolName: "briefcase.fill",
          targetID: mission.id
        )
      }
      if let visited = telemetry.visitedBuildingIndex,
         obj.buildingIndex == nil || obj.buildingIndex == visited {
        mission.carryingItemName = obj.itemName
        advance = true
      }

    case .collectItem:
      if let target = obj.targetPoint, simd_distance(telemetry.position, target) <= obj.requiredRadius {
        if mission.definition.kind == .expressDelivery {
          pendingActionPrompt = RallyMissionActionPrompt(
            kind: .pickUpPackage,
            title: "PAKET ABHOLEN",
            symbolName: "shippingbox.fill",
            targetID: mission.id
          )
        } else if mission.definition.kind == .treasureHunt && telemetry.isOnFoot {
          pendingActionPrompt = RallyMissionActionPrompt(
            kind: .collectTreasure,
            title: "EINSAMMELN",
            symbolName: "sparkles",
            targetID: mission.id
          )
        }
      }

    case .deliverItem:
      if let target = obj.targetPoint, simd_distance(telemetry.position, target) <= obj.requiredRadius {
        if mission.definition.kind == .expressDelivery && telemetry.speed <= config.pickupStopSpeed {
          mission.carryingItemName = nil
          advance = true
        } else if mission.definition.kind == .cashTransport && telemetry.wantedStars == 0 {
          mission.carryingItemName = nil
          advance = true
        }
      }

    case .pickUpPassenger:
      if let target = obj.targetPoint,
         Self.taxiStopped(distance:simd_distance(telemetry.position,target),speed:telemetry.speed,
           driving:!telemetry.isOnFoot,eligible:true,radius:obj.requiredRadius,config:config) {
        pendingActionPrompt = RallyMissionActionPrompt(
          kind: .pickUpPassenger,
          title: "FAHRGAST AUFNEHMEN",
          symbolName: "person.fill.badge.plus",
          targetID: mission.id
        )
      }

    case .dropOffPassenger:
      if let target = obj.targetPoint,
         Self.taxiStopped(distance:simd_distance(telemetry.position,target),speed:telemetry.speed,
           driving:!telemetry.isOnFoot,eligible:mission.passengerBoarded,radius:obj.requiredRadius,config:config) {
        mission.passengerBoarded = false
        advance = true
      }

    case .acquireVehicle:
      if !telemetry.isOnFoot, let targetID = obj.targetVehicleID, telemetry.vehicleID == targetID {
        if mission.definition.wantedStars > 0 && !mission.pursuitTriggered {
          mission.pursuitTriggered = true
          pendingPursuitRequest = RallyMissionPursuitRequest(stars: mission.definition.wantedStars, origin: telemetry.position)
        }
        advance = true
      }

    case .deliverVehicle:
      if !telemetry.isOnFoot, let targetID = obj.targetVehicleID, telemetry.vehicleID == targetID,
         let target = obj.targetPoint, simd_distance(telemetry.position, target) <= obj.requiredRadius {
        advance = true
      }

    case .escapePolice:
      if telemetry.policeEscapedThisTick || (mission.pursuitTriggered && telemetry.wantedStars == 0) {
        advance = true
      }

    case .performJump:
      guard let variant = mission.definition.stuntVariant else { break }
      if telemetry.stuntCrashThisTick {
        activeMission = mission
        failActiveMission(reason: .stuntCrashed, playTime: telemetry.playTime)
        return
      }
      switch variant {
      case .jumpDistance:
        obj.progress = max(obj.progress, Double(telemetry.stuntJumpDistance))
        if obj.progress >= obj.targetValue { advance = true }
      case .airtime:
        obj.progress = max(obj.progress, Double(telemetry.stuntAirtime))
        if obj.progress >= obj.targetValue { advance = true }
      case .cleanLanding:
        if telemetry.stuntCleanLanding && (telemetry.stuntJumpDistance > 0.05 || telemetry.stuntAirtime > 0.15) {
          obj.progress = 1
          advance = true
        }
      case .beatJumpRecord:
        if telemetry.currentJumpRecord > mission.baselineJumpRecord + 0.01 && telemetry.stuntJumpDistance > 0.05 {
          obj.progress = telemetry.currentJumpRecord
          advance = true
        }
      default: break
      }

    case .performDrift:
      obj.progress = max(obj.progress, Double(telemetry.stuntDriftDistance))
      if obj.progress >= obj.targetValue { advance = true }

    case .earnStuntPoints:
      if mission.definition.stuntVariant == .comboMultiplier {
        obj.progress = max(obj.progress, Double(telemetry.stuntComboMultiplier))
        if obj.progress >= obj.targetValue { advance = true }
      } else {
        obj.progress = Double(max(0, telemetry.stuntPointsEarned - mission.baselineStuntTotal))
        if obj.progress >= obj.targetValue { advance = true }
      }

    case .reachSpeed:
      obj.progress = max(obj.progress, Double(telemetry.speed))
      if obj.progress >= obj.targetValue { advance = true }

    case .passCheckpoint:
      obj.progress = Double(telemetry.raceCheckpointsPassed)
      if obj.progress >= obj.targetValue { advance = true }

    case .finishRace:
      obj.progress = Double(telemetry.raceCheckpointsPassed)
      if telemetry.raceFinished {
        if mission.definition.raceVariant == .npcRace, let rank = telemetry.raceRank, rank > 1 {
          activeMission = mission
          failActiveMission(reason: .raceLost, playTime: telemetry.playTime)
          return
        }
        advance = true
      }

    case .avoidDamage:
      if telemetry.vehicleDamagePercent == 0 {
        obj.progress = 1
        advance = true
      }

    case .parkVehicle:
      if !telemetry.isOnFoot, let target = obj.targetPoint,
         simd_distance(telemetry.position, target) <= obj.requiredRadius {
        let stopped = !obj.requireStop || telemetry.speed <= config.parkingStopSpeed
        let headingOK: Bool
        if let layout = mission.precisionLayout, obj.requireReverse {
          let diff = abs(atan2(sin(telemetry.headingYaw - layout.targetHeading),
                               cos(telemetry.headingYaw - layout.targetHeading)))
          headingOK = diff <= 1.22 // ~70° tolerance for reversed parking alignment
        } else {
          headingOK = true
        }
        if stopped && headingOK { advance = true }
      }

    case .surviveDuration:
      obj.progress = mission.elapsedActiveTime
      if obj.progress >= obj.targetValue { advance = true }
    }

    mission.objectives[mission.currentObjectiveIndex] = obj
    activeMission = mission

    if advance {
      advanceObjective(playTime: telemetry.playTime)
    }
  }

  /// Explicit player interaction button action (pickup, passenger boarding, treasure, repair).
  @discardableResult
  func performAction(_ kind: RallyMissionActionKind, at position: SIMD3<Float>, playTime: TimeInterval) -> Bool {
    guard var mission = activeMission, mission.state == .active, !mission.cheatFlagged else { return false }
    switch kind {
    case .pickUpPackage:
      guard mission.currentObjective?.kind == .collectItem,
            mission.definition.kind == .expressDelivery else { return false }
      mission.carryingItemName = mission.currentObjective?.itemName ?? "Eilpaket"
      activeMission = mission
      advanceObjective(playTime: playTime)
      return true

    case .pickUpPassenger:
      guard mission.currentObjective?.kind == .pickUpPassenger else { return false }
      mission.passengerBoarded = true
      if mission.definition.kind == .getawayDriver && !mission.pursuitTriggered {
        mission.pursuitTriggered = true
        pendingPursuitRequest = RallyMissionPursuitRequest(stars: max(2, mission.definition.wantedStars), origin: position)
      }
      activeMission = mission
      advanceObjective(playTime: playTime)
      return true

    case .collectTreasure:
      guard mission.currentObjective?.kind == .collectItem,
            mission.definition.kind == .treasureHunt else { return false }
      mission.carryingItemName = mission.currentObjective?.itemName
      activeMission = mission
      advanceObjective(playTime: playTime)
      return true

    case .repairVehicle:
      guard mission.definition.kind == .roadsideAssistance, !mission.repairing else { return false }
      mission.repairing = true
      mission.repairElapsed = 0
      activeMission = mission
      pendingActionPrompt = nil
      return true

    default:
      return false
    }
  }

  func notifyBuildingVisited(index: Int, playTime: TimeInterval) {
    guard var mission = activeMission, mission.state == .active,
          let obj = mission.currentObjective, obj.kind == .enterBuilding else { return }
    if obj.buildingIndex == nil || obj.buildingIndex == index {
      mission.carryingItemName = obj.itemName ?? "Geldkoffer"
      activeMission = mission
      advanceObjective(playTime: playTime)
    }
  }

  // MARK: - Lifecycle Transitions

  private func advanceObjective(playTime: TimeInterval) {
    guard var mission = activeMission else { return }
    mission.objectives[mission.currentObjectiveIndex].status = .completed
    mission.objectives[mission.currentObjectiveIndex].progress = mission.objectives[mission.currentObjectiveIndex].targetValue
    mission.currentObjectiveIndex += 1
    pendingActionPrompt = nil
    if mission.currentObjectiveIndex >= mission.objectives.count {
      activeMission = mission
      completeActiveMission(playTime: playTime)
    } else {
      mission.objectives[mission.currentObjectiveIndex].status = .active
      activeMission = mission
    }
  }

  func completeActiveMission(playTime: TimeInterval) {
    guard var mission = activeMission, !mission.cheatFlagged,
          mission.state.canTransition(to: .completed) else { return }
    mission.state = .completed

    let def = mission.definition
    var base = def.baseReward
    var bonus = 0
    var bonusLabel: String?
    var penalty = 0

    // Vehicle acquisition damage penalty
    if def.kind == .vehicleAcquisition && mission.damageTaken > 0 {
      penalty = Int(Double(base) * min(0.65, Double(mission.damageTaken) * 0.008))
      base = max(250, base - penalty)
    }

    // Taxi ride quality tip (up to 300 $)
    if def.kind == .taxiRide {
      bonus = mission.taxiRating.tip(maxTip: config.taxiMaxTip)
      if bonus > 0 { bonusLabel = "Trinkgeld" }
    } else {
      for b in mission.bonuses where b.status == .active {
        switch b.kind {
        case .withinTimeLimit(let limit):
          if mission.elapsedActiveTime <= limit {
            bonus += b.reward
            bonusLabel = "Zeitbonus"
          }
        case .noVehicleDamage:
          if mission.damageTaken == 0 {
            bonus += b.reward
            bonusLabel = "Schadensfrei"
          }
        case .noVehicleSwitch:
          if !mission.switchedVehicle {
            bonus += b.reward
            bonusLabel = "Treuebonus"
          }
        case .atLeastOneJump:
          if mission.jumpsPerformed >= 1 {
            bonus += b.reward
            bonusLabel = "Sprungbonus"
          }
        case .flawlessPrecision:
          if mission.coneHits == 0 {
            bonus += b.reward
            bonusLabel = "Fehlerfrei"
          }
        case .smoothTaxiRide:
          break
        }
      }
    }

    let total = max(0, base + bonus)
    let giver = RallyMissionGiver.giver(for: def.giverID)
    resultSeed &+= 1
    let result = RallyMissionResult(
      missionID: mission.id,
      definition: def,
      giver: giver,
      succeeded: true,
      message: giver.successLine(seed: resultSeed),
      failureReason: nil,
      baseReward: base,
      bonusReward: bonus,
      bonusLabel: bonusLabel,
      penaltyAmount: penalty,
      totalReward: total,
      cosmeticUnlockedID: def.cosmeticRewardID,
      canRetry: false,
      isWorldEvent: false
    )

    let vehicleToRelease = activeMissionVehicleID
    activeMission = nil
    activeMissionVehicleID = nil
    pendingPursuitRequest = nil
    pendingRaceLaunch = nil
    pendingActionPrompt = nil
    lastResult = result
    resultExpiresAt = playTime + config.maxResultDisplayDuration
    cleanupCount += 1
    progress.recordCompletion(definition: def, cosmeticID: def.cosmeticRewardID)
    onMissionCleanup?(vehicleToRelease)
    onMissionCompleted?(result, mission.rewardID)
  }

  func failActiveMission(reason: RallyMissionFailureReason, playTime: TimeInterval) {
    guard var mission = activeMission,
          mission.state.canTransition(to: .failed) else { return }
    mission.state = .failed
    mission.failureReason = reason
    if mission.objectives.indices.contains(mission.currentObjectiveIndex) {
      mission.objectives[mission.currentObjectiveIndex].status = .failed
      mission.objectives[mission.currentObjectiveIndex].failureReason = reason
    }
    let giver = RallyMissionGiver.giver(for: mission.definition.giverID)
    resultSeed &+= 1
    let result = RallyMissionResult(
      missionID: mission.id,
      definition: mission.definition,
      giver: giver,
      succeeded: false,
      message: giver.failureLine(seed: resultSeed),
      failureReason: reason,
      baseReward: 0,
      bonusReward: 0,
      bonusLabel: nil,
      penaltyAmount: 0,
      totalReward: 0,
      cosmeticUnlockedID: nil,
      canRetry: true,
      isWorldEvent: false
    )
    let vehicleToRelease = activeMissionVehicleID
    activeMission = nil
    activeMissionVehicleID = nil
    pendingPursuitRequest = nil
    pendingRaceLaunch = nil
    pendingActionPrompt = nil
    lastResult = result
    resultExpiresAt = playTime + config.maxResultDisplayDuration * 2
    cleanupCount += 1
    onMissionCleanup?(vehicleToRelease)
    onMissionFailed?(result)
  }

  // MARK: - Pause / Resume / AR Robustness

  func pause(reason: RallyMissionPauseReason) {
    guard var mission = activeMission else { return }
    mission.pauseReasons.insert(reason)
    if mission.state == .active && mission.state.canTransition(to: .paused) {
      mission.state = .paused
    }
    mission.lastSampleClock = nil
    activeMission = mission
  }

  func resume(reason: RallyMissionPauseReason) {
    guard var mission = activeMission else { return }
    mission.pauseReasons.remove(reason)
    if mission.pauseReasons.isEmpty && mission.state == .paused && mission.state.canTransition(to: .active) {
      mission.state = .active
    }
    mission.lastSampleClock = nil
    activeMission = mission
  }

  var exploringTaxi:Bool { activeMission?.definition.kind == .taxiRide && activeMission?.passengerBoarded == true }

  func routeTaxi(to target:SIMD3<Float>?) {
    guard exploringTaxi, var m=activeMission, m.currentObjective?.kind == .dropOffPassenger else { return }
    let i=m.currentObjectiveIndex
    guard m.objectives[i].targetPoint != target else { return }
    m.objectives[i].targetPoint=target
    m.objectives[i].instruction = target == nil ? "Erkunde den nächsten Raum durch eine offene Tür." : "Folge dem Pfeil und halte am Ziel."
    activeMission=m
  }

  func handleTrackingInterrupted() { pause(reason: .trackingLoss) }
  func handleTrackingResumed() { resume(reason: .trackingLoss) }
  func handleARSessionInterrupted() { pause(reason: .arSessionInterrupted) }
  func handleARSessionResumed() { resume(reason: .arSessionInterrupted) }
  func handleAppBackgrounded() { pause(reason: .appBackground) }
  func handleAppForegrounded() { resume(reason: .appBackground) }

  /// Validates that subsystems required by the active mission (e.g. police) remain available.
  func verifyRequiredSystems(_ available: RallyMissionRequiredSystem) -> Bool {
    guard let mission = activeMission, hasActiveMission else { return true }
    if mission.definition.requiredSystems.contains(.police) && !available.contains(.police) {
      _ = cancelActiveMission(reason: .invalidEnvironment)
      return false
    }
    return true
  }

  /// Called when a real-world ramp/slope is newly scanned during an active session.
  /// Clears stale ramp tips so jump challenges can immediately be offered.
  func notifyNewRampDetected(_ ramp: RallyRampCandidate) {
    lastOfferGenerationTime = -.infinity
    for i in offers.indices where offers[i].definition.kind == .stuntChallenge {
      offers[i].rampCandidate = ramp
      offers[i].rampHint = nil
    }
  }

  /// Called on vehicle reset or recovery: clears motion sample so resets never grant completion or reward.
  func notifyVehicleReset() {
    guard var mission = activeMission else { return }
    mission.lastSamplePosition = nil
    mission.lastSampleClock = nil
    mission.cheatFlagged = true
    activeMission = mission
  }

  /// Re-validate active objective reachability after AR anchor removal or map changes.
  /// Relocates if possible, otherwise cancels fairly without penalizing the player.
  @discardableResult
  func handleEnvironmentChange(
    playerPosition: SIMD3<Float>,
    map: RallyFloorMap,
    obstacles: [RallyObstacleBox],
    buildings: [RallyReachableBuilding]
  ) -> Bool {
    // Also prune offers whose marker became invalid.
    offers.removeAll { offer in
      obstacles.contains { offer.overlaps($0) }
    }

    guard var mission = activeMission,
          mission.objectives.indices.contains(mission.currentObjectiveIndex),
          let target = mission.objectives[mission.currentObjectiveIndex].targetPoint else { return true }

    if exploringTaxi { return true }
    if RallyMissionPlacement.isClear(target,obstacles:obstacles,margin:0.04),
       RallyMissionPlacement.isReachable(from: playerPosition, to: target, map: map, obstacles: obstacles, radius: 0.025) {
      return true
    }

    guard mission.relocationCount < config.maxRelocationsPerObjective,
          let relocated = RallyMissionPlacement.relocateObjective(
            from: target,
            playerPosition: playerPosition,
            map: map,
            obstacles: obstacles,
            buildings: buildings,
            config: config
          ) else {
      activeMission = mission
      _ = cancelActiveMission(reason: .objectiveUnreachable)
      return false
    }

    mission.relocationCount += 1
    mission.objectives[mission.currentObjectiveIndex].targetPoint = relocated
    activeMission = mission
    return true
  }

  private func updateOfferPrompt(_ telemetry: RallyMissionTelemetry) {
    guard !hasActiveMission else { return }
    let nearest = offers.min {
      simd_distance($0.markerPosition, telemetry.position) < simd_distance($1.markerPosition, telemetry.position)
    }
    if let nearest, simd_distance(nearest.markerPosition, telemetry.position) <= config.offerApproachRadius {
      pendingActionPrompt = RallyMissionActionPrompt(
        kind: .viewOffer,
        title: "AUFTRAG ANSEHEN",
        symbolName: "doc.text.magnifyingglass",
        targetID: nearest.id
      )
    } else if pendingActionPrompt?.kind == .viewOffer {
      pendingActionPrompt = nil
    }
  }

  func hudSnapshot(playerPosition: SIMD3<Float>) -> RallyMissionHUDSnapshot? {
    guard let m = activeMission, hasActiveMission, let obj = m.currentObjective else { return nil }
    let giver = RallyMissionGiver.giver(for: m.definition.giverID)
    let distance = obj.targetPoint.map { simd_distance(playerPosition, $0) }
    let activeBonus = m.bonuses.first(where: { $0.status == .active })?.kind.title
    return RallyMissionHUDSnapshot(
      title: m.definition.title,
      instruction: m.repairing ? "Reparatur läuft …" : obj.instruction,
      giverName: giver.name,
      giverColorHex: giver.colorHex,
      remainingSeconds: m.remainingTime,
      distanceMetres: distance,
      stepText: m.stepCounterText,
      progressFraction: obj.normalizedProgress,
      isPaused: m.state == .paused,
      bonusSummary: activeBonus
    )
  }

  func reset() {
    let vehicle = activeMissionVehicleID
    offers.removeAll()
    previewedOffer = nil
    activeMission = nil
    activeMissionVehicleID = nil
    lastResult = nil
    pendingActionPrompt = nil
    pendingPursuitRequest = nil
    pendingRaceLaunch = nil
    lastAcceptedOffer = nil
    lastOfferGenerationTime = -.infinity
    onMissionCleanup?(vehicle)
  }
}

extension RallyMissionDirector {
  static func taxiStopped(distance:Float, speed:Float, driving:Bool, eligible:Bool,
                          radius:Float? = nil, config:RallyMissionConfiguration = .default) -> Bool {
    rrTaxiStop(driving,eligible,distance,radius ?? config.objectiveReachRadius,speed,config.taxiStopSpeed)
  }
}
