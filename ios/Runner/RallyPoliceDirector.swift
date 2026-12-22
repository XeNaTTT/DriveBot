import ARKit
import RealityKit
import UIKit

typealias PolicePoint = SIMD3<Float>
extension RRLocation {
  init(_ p:PolicePoint) { self.init(x:p.x,y:p.y,z:p.z) }
  var point:PolicePoint { [x,y,z] }
}
enum PoliceRole { case patrol, pursuer, interceptor, flank, blocker, search }

@MainActor final class PoliceUnit {
  let car:StreetCar
  let model:PoliceModel
  var role=PoliceRole.pursuer
  var route:[PolicePoint]=[]
  var stuck=RRStuck()
  var avoid:RallyCell?
  var nextPlan=0.0
  var seesUntil = -1.0
  var retiredAt:Double?
  var barrier=false
  var post:PolicePoint?
  var leavePost=0.0
  var crossFrom:PolicePoint?
  var destroyed=false
  let red,blue:Entity?
  init(_ car:StreetCar,_ model:PoliceModel) {
    self.car=car; self.model=model
    red=car.pose.findEntity(named:"red")
    blue=car.pose.findEntity(named:"blue")
  }
}

@MainActor final class RallyPoliceDirector {
  let models=RallyPoliceModels()
  var aircraft:RallyPoliceAir?
  var wanted=RRWanted()
  var units:[PoliceUnit]=[]
  var clock:Double { wanted.time }
  var stars:Int { Int(wanted.level) }
  var cursor=0
  var planningIndex=0
  var planAfter=0.0
  var spawnAfter=0.0
  var reduced=false
  var patrolAfter=12.0
  var patrolUntil=0.0
  var eventID:UInt64=0
  var lastImpact = -10.0
  var faultCount=0
  func isolate(_ id:UUID) -> Bool {
    guard let unit=units.first(where:{$0.car.id==id}) else { return false }
    unit.car.pose.removeFromParent()
    units.removeAll { $0 === unit }
    faultCount+=1
    spawnAfter=clock+(faultCount>=3 ? 60 : 4)
    return true
  }
  var nextBlock=0.0
  var arrestPending=false
  var previous:PolicePoint?
  var rememberedID:UUID?
  var modelSerial:UInt64=0
  var bonuses:[(String,Int)]=[]
  var claimed=Set<String>()
  var nearestStop=0.0
  var bonusAfter=0.0
  var observedLevel=0
  func bonus(_ key:String,_ points:Int) {
    guard bonuses.count<5, claimed.insert(key).inserted else { return }
    bonuses.append((key,points))
    RallyRecords.shared.awardPursuit(points)
  }
  let small=ShapeResource.generateBox(size:[0.019,0.018,0.039])
  let tall=ShapeResource.generateBox(size:[0.025,0.025,0.046])
  var commands:[RallyTrafficInput] {
    units.map { u in
      let c=u.car
      return RallyTrafficInput(id:c.id,profile:c.profile,position:c.position,velocity:c.motion,
        spin:c.spin,input:c.input,rotation:c.pose.orientation(relativeTo:nil).vector)
    }
  }

  func apply(_ poses:[String:RallyPose]) {
    for u in units {
      let car=u.car
      guard car.pose.parent != nil, let state=poses[car.id.uuidString],let matrix=state.matrix else { continue }
      car.pose.setTransformMatrix(matrix,relativeTo:nil)
      car.motion=state.velocity; car.spin=state.spin; car.speed=state.speed
      car.absorb(state)
      if state.contactSpeed>0,let shell=car.pose.findEntity(named:"police.shell") {
        shell.scale.z=1-Float(car.damage.percent)*0.002
      }
    }
  }

  func open(_ p:PolicePoint,_ radius:Float,_ district:RallyDistrict) -> Bool {
    !district.buildings.contains { b in
      p.y < b.max.y && p.y+0.035 > b.min.y &&
      abs(p.x-b.center.x)<b.extents.x/2+radius && abs(p.z-b.center.z)<b.extents.z/2+radius
    }
  }
  func canDrive(_ view:ARView,_ from:PolicePoint,_ to:PolicePoint,_ model:PoliceModel) -> Bool {
    let move=to-from
    let yaw=atan2(move.x,move.z)
    let q=simd_quatf(angle:yaw,axis:[0,1,0])
    let offset=PolicePoint(0,model == .utility ? 0.019 : 0.013,0)
    return view.scene.convexCast(convexShape:model == .utility ? tall : small,
      fromPosition:from+offset,fromOrientation:q,toPosition:to+offset,toOrientation:q,
      query:.any,mask:.sceneUnderstanding,relativeTo:nil).isEmpty
  }

  // Local search on the shared floor grid. A few mesh samples can bridge
  // slopes or low clearances rejected by the larger city placement hull.
  func path(_ u:PoliceUnit,_ goal:PolicePoint,_ district:RallyDistrict,_ view:ARView) -> [PolicePoint] {
    let first=RallyCell(u.car.position), end=RallyCell(goal)
    var queue=[first], parent=[first:first],head=0,best=first
    var y=[first:district.map.floor(first) ?? (u.car.position.y-0.009)]
    var probes=reduced ? 1 : 4
    var ceilings=reduced ? 1 : 4
    func cost(_ cell:RallyCell)->Int { abs(cell.x-end.x)+abs(cell.z-end.z) }
    while head<queue.count && head<96 && best != end {
      let a=queue[head]; head+=1
      guard let floor=y[a] else { continue }
      let next=[a.offset(1,0),a.offset(-1,0),a.offset(0,1),a.offset(0,-1)].sorted { cost($0)<cost($1) }
      for b in next where parent[b]==nil && b != u.avoid {
        var height=district.map.floor(b)
        if height==nil && probes>0 && head<=3 {
          probes-=1
          let p=b.point(floor)
          if let hit=view.scene.raycast(origin:p+[0,0.024,0],direction:[0,-1,0],length:0.048,
              query:.nearest,mask:.sceneUnderstanding,relativeTo:nil).first, hit.normal.y>0.85,
             canDrive(view,a.point(floor),b.point(hit.position.y),u.model) {
            height=hit.position.y
          }
        }
        guard let h=height else { continue }
        var space:Float = .infinity
        if ceilings>0 && head<3 {
          ceilings-=1
          let origin=b.point(h)+[0,0.003,0]
          if let roof=view.scene.raycast(origin:origin,direction:[0,1,0],length:0.06,
              query:.nearest,mask:.sceneUnderstanding,relativeTo:nil).first {
            space=roof.distance+0.003
          }
        }
        guard rrPathFits(h-floor,space,u.model.height,u.model.length*0.5,RallyCell.width),
          open(b.point(h),u.model.length*0.35,district) else { continue }
        parent[b]=a; y[b]=h; queue.append(b)
        if cost(b)<cost(best) { best=b }
      }
    }
    var points:[PolicePoint]=[]
    if best==end,open(goal,u.model.length*0.3,district) { points.append(goal) }
    while best != first,let prior=parent[best],let h=y[best] {
      points.append(best.point(h));best=prior
    }
    return points.reversed()
  }

  func drive(_ u:PoliceUnit,index:Int,dt:Double,view:ARView,district:RallyDistrict,plan:Bool) {
    let c=u.car,p=c.position
    c.input=[0,0,0.8]
    guard c.damage.health>0 else { return }
    let known=wanted.known.point, v=wanted.velocity.point
    let moving=PolicePoint(v.x,0,v.z)
    let ahead=simd_length(moving)>0.01 ? simd_normalize(moving) : PolicePoint(0,0,1)
    let lateral=PolicePoint(ahead.z,0,-ahead.x)
    let hunting=wanted.phase==Int32(RRSearch) || u.stuck.failures>=3
    let sign:Float=index%2==0 ? 1 : -1
    let offset=Float(index)*1.57+Float(floor(clock/2.5))*1.16
    var target=known
    if stars==0 {
      u.role = .patrol
      target=p+[sin(offset)*0.26,0,cos(offset)*0.26]
    } else if hunting {
      u.role = .search
      target=known+[sin(offset)*0.18,0,cos(offset)*0.18]
    } else if u.barrier {
      u.role = .blocker
      if let approach=u.crossFrom,simd_distance(approach,p)<0.046 { u.crossFrom=nil; u.route=[] }
      target=u.crossFrom ?? u.post ?? known
    }
    else if index==0 { u.role = .pursuer }
    else if index==1 { u.role = .interceptor; target+=moving*0.47+ahead*0.06+lateral*0.039 }
    else { u.role = .flank; target+=lateral*sign*0.053+moving*0.18 }
    if plan {
      u.route=path(u,target,district,view)
      u.nextPlan=clock+(reduced ? 0.85 : 0.34)
      u.avoid=nil
    }
    while let next=u.route.first,simd_distance(next,p)<0.035 { u.route.removeFirst() }
    let goal=u.route.first ?? target
    let d=goal-p,dist=hypot(d.x,d.z)
    let yaw=c.yaw
    let error=atan2(sin(atan2(d.x,d.z)-yaw),cos(atan2(d.x,d.z)-yaw))
    let forward=PolicePoint(sin(yaw),0,cos(yaw))
    let look=p+forward*min(0.09,0.042+c.speed*0.16)
    let foot=wanted.walking && stars>0
    let finalDistance=hypot(p.x-target.x,p.z-target.z)
    let hold=foot && simd_distance(known,p)<0.085 || finalDistance<(u.barrier ? 0.024 : 0.042)
    let neighbors=district.fleet.cars.filter { $0.control != .player } + units.map { $0.car }
    let crowded=neighbors.contains { $0 !== c && simd_distance($0.position,look)<0.038 }
    let ground=p-[0,0.009,0]
    let nextGround=look-[0,0.009,0]
    let mapped=district.map.floor(RallyCell(look)).map { abs($0-ground.y)<0.025 } ?? false
    let routeSupports=u.route.first.map { simd_distance($0,nextGround)<0.08 } ?? false
    let clear=(mapped || routeSupports) && open(look,0.018,district) && canDrive(view,ground,nextGround,u.model)
    let action=rrUnstick(&u.stuck,dt,!hold && !crowded,c.speed)
    if action<=0 {
      if action==0 { u.avoid=RallyCell(look);u.nextPlan=0;u.route=[] }
      else if !hold && district.map.covers(ground-forward*0.052,radius:0.014) &&
        canDrive(view,ground,ground-forward*0.052,u.model) &&
        !neighbors.contains(where:{ $0 !== c && simd_distance($0.position,p-forward*0.05)<0.04 }) {
        c.input=[-0.24*c.damage.power,error>0 ? 0.9 : -0.9,0]
      }
      return
    }
    guard !hold,!crowded,clear,dist>0.001 else { return }
    let top:Float=stars==0 ? 0.09 : min(0.78,0.32+Float(stars)*0.085)
    let desired=rrBrakeTarget(finalDistance+(u.barrier ? 0.02 : 0),top,error,foot)
    let demand=(desired-simd_dot(c.motion,forward))*4
    c.input=[min(1,max(0,demand))*c.damage.power,max(-1,min(1,-error/0.55)),min(1,max(0,-demand))]
  }

  func offence(_ kind:Int,at point:PolicePoint) {
    eventID &+= 1
    _ = rrOffend(&wanted,Int32(kind),eventID,RRLocation(point))
  }

  var isPursuitSystemAvailable: Bool { true }
  var escapedLastPursuit: Bool { wanted.phase == Int32(RREscaped) }
  var bustedLastPursuit: Bool { wanted.phase == Int32(RRBusted) }

  /// Raises the existing wanted state to at least `requestedStars` (1...5) for missions.
  /// Reuses the single police director and pursuit AI without spawning a parallel system.
  func triggerMissionPursuit(stars requestedStars: Int, at point: PolicePoint) {
    let clamped = max(1, min(5, requestedStars))
    guard !wanted.paused, [point.x, point.y, point.z].allSatisfy(\.isFinite) else { return }
    var guardCount = 0
    while stars < clamped && guardCount < 16 {
      guardCount += 1
      eventID &+= 1
      _ = rrOffend(&wanted, Int32(RRPoliceHit), eventID, RRLocation(point))
    }
    wanted.witnessed = true
    wanted.lastSeen = clock
    wanted.known = RRLocation(point)
    wanted.phase = Int32(RRPursuit)
    spawnAfter = min(spawnAfter, clock + 0.1)
  }

  func sight(_ eye:PolicePoint,_ facing:PolicePoint,_ target:PolicePoint,
             view:ARView,district:RallyDistrict,observer:StreetCar?,air:Bool=false) -> Bool {
    let line=target-eye, range=simd_length(line)
    guard range.isFinite,range>0.0001,rrSight(range,simd_dot(line/range,facing),false,air) else { return false }
    let a=RRLocation(eye),b=RRLocation(target)
    if district.buildings.contains(where:{ rrBlock(a,b,RRLocation($0.min),RRLocation($0.max))<1 }) { return false }
    for car in district.fleet.cars+units.map({$0.car}) where car !== observer && (car.control != .player || rememberedID==nil) {
      let start=car.pose.convert(position:eye,from:nil),end=car.pose.convert(position:target,from:nil)
      let h=car.half+[0,0.004,0]
      if rrBlock(RRLocation(start),RRLocation(end),RRLocation(-h),RRLocation(h))<1 { return false }
    }
    guard range>0.0002 else { return false }
    if !view.scene.raycast(origin:eye,direction:line/range,length:range-0.0001,
        query:.any,mask:.sceneUnderstanding,relativeTo:nil).isEmpty { return false }
    let wall=ARRaycastQuery(origin:eye,direction:line/range,allowing:.existingPlaneGeometry,alignment:.vertical)
    if let hit=view.session.raycast(wall).first {
      let m=hit.worldTransform.columns.3
      if simd_distance(eye,[m.x,m.y,m.z])<range { return false }
    }
    return true
  }

  func decide(dt:Double,player:PolicePoint,vehicle:UUID?,inside:Bool,canStop:Bool,view:ARView,
              district:RallyDistrict,parent:Entity,physics:SerializedJoltWorld) {
    guard !wanted.paused,dt>0,simd_length(player).isFinite else { return }
    let walking=vehicle==nil
    if rememberedID != vehicle {
      rememberedID=vehicle;modelSerial &+= 1;previous=nil
      for u in units { u.seesUntil = -1 }
    }
    var v=(player-(previous ?? player))/Float(dt)
    previous=player
    if !simd_length(v).isFinite || simd_length(v)>2.5 { v = .zero }
    deploy(player,parent:parent,view:view,district:district,physics:physics)
    cursor=(cursor+1)%120
    let index=cursor%max(1,units.count)
    let target=player+[0,walking ? 0.014 : 0.004,0]
    var visible=false,close=false
    if inside { for u in units { u.seesUntil = -1 } }
    if stars>0 && !units.isEmpty && !inside {
      let u=units[index], c=u.car
      let eye=c.position+[0,0.008,0]
      let dir=c.pose.orientation(relativeTo:nil).act([0,0,1])
      if c.damage.health>0 && sight(eye,dir,target,view:view,district:district,observer:c) {
        u.seesUntil=clock+0.29
        visible=true
      } else { u.seesUntil = -1 }
      close=canStop && units.contains { $0.seesUntil>=clock && $0.car.damage.health>0 && simd_distance($0.car.position,player)<0.101 }
    }
    if stars==5, ARWorldTrackingConfiguration.supportsSceneReconstruction(.meshWithClassification) {
      if aircraft==nil && !reduced { aircraft=RallyPoliceAir() }
      if aircraft?.tick(self,view,district,parent,Float(dt),target,inside)==true { visible=true }
    } else { aircraft?.stop() }
    let old=wanted.phase
    if stars>0 && observedLevel==0 {
      if clock>=bonusAfter { claimed.removeAll();bonusAfter=clock+45 }
      nearestStop=0
    }
    observedLevel=stars
    nearestStop=max(nearestStop,wanted.stop)
    // Cached sightings may bridge sampling gaps, but must never copy a hidden pose.
    let cached=units.contains { $0.seesUntil>=clock && $0.car.damage.health>0 } && !inside
    rrPursue(&wanted,dt,visible || cached,close,
      visible ? RRLocation(player) : wanted.known,visible ? RRLocation(v) : wanted.velocity,
      visible ? modelSerial : wanted.vehicle,visible ? walking : wanted.walking,simd_length(v))
    if wanted.phase==Int32(RREscaped) && old != wanted.phase {
      aircraft?.stop()
      if wanted.reward>0 { bonus("POLIZEI ABGEHÄNGT",Int(wanted.reward)) }
      if wanted.reward>0 && nearestStop>1.5 { bonus("KNAPP ENTKOMMEN",150) }
      patrolUntil=clock+3
      for u in units { u.route=[];u.nextPlan=0 }
    }
    if wanted.phase==Int32(RRBusted) && old != wanted.phase {
      aircraft?.stop()
      arrestPending=true
    }
    roadblock(view,district)
    let planning=clock>=planAfter
    let scheduled=planningIndex%max(1,units.count)
    if planning { planningIndex=(planningIndex+1)%120 }
    for (i,u) in units.enumerated() {
      let flash=stars>0 && u.car.damage.health>0
      u.red?.isEnabled=flash && (reduced || cursor%4<2)
      u.blue?.isEnabled=flash && (reduced || cursor%4>=2)
      let plan=planning && i==scheduled && clock>=u.nextPlan
      if plan { planAfter=clock+(reduced ? 0.28 : 0.12) }
      drive(u,index:i,dt:dt,view:view,district:district,plan:plan)
    }
  }
  func roadblock(_ view:ARView,_ district:RallyDistrict) {
    for u in units where u.barrier && (clock>=u.leavePost || stars<3 || wanted.phase != Int32(RRPursuit)) {
      u.barrier=false;u.route=[];u.nextPlan=0
    }
    guard stars>=3, !reduced, !wanted.walking,wanted.phase==Int32(RRPursuit),clock>=nextBlock,
          !units.contains(where:{$0.barrier}),let u=units.last,units.count>=2 else { return }
    nextBlock=clock+1.2
    var v=wanted.velocity.point;v.y=0
    guard simd_length(v)>0.08 else { return }
    let dir=simd_normalize(v),side=PolicePoint(dir.z,0,-dir.x)
    for distance:Float in [0.64,0.46,0.37] {
      var p=wanted.known.point+dir*distance
      guard let h=district.map.floor(RallyCell(p)) else { continue }
      p.y=h
      let bypass=p+side*0.096, start=p-side*0.068
      guard rrRoadblock(wanted.level,distance,district.map.covers(p,radius:0.065),
        district.map.covers(bypass,radius:0.05),district.entry(at:p) != nil),
        open(p,0.085,district),open(bypass,0.055,district),
        canDrive(view,start,p,u.model),canDrive(view,bypass-dir*0.07,bypass+dir*0.07,.utility),
        !district.fleet.cars.contains(where:{simd_distance($0.position,bypass)<0.06}) else { continue }
      u.post=p;u.crossFrom=start;u.leavePost=clock+7;u.barrier=true;u.route=[];u.nextPlan=0
      nextBlock=clock+12
      break
    }
  }

  func collision(_ state:RallyPhysicsFrame,car:StreetCar,traffic:RallyTraffic) {
    guard !wanted.paused,clock-lastImpact>0.85,let raw=state.impactCollider,
          let id=UUID(uuidString:raw) else { return }
    let unit=units.first { $0.car.id==id }
    guard unit != nil || traffic.cars.contains(where:{$0.id==id && $0.model != nil}) else { return }
    let barrier=unit?.barrier==true && unit?.crossFrom==nil &&
      simd_distance(unit?.post ?? car.position,car.position)<0.08
    eventID &+= 1
    if rrTrafficImpact(&wanted,eventID,RRLocation(car.position),state.impactSpeed,state.playerInitiated,unit != nil,barrier) {
      lastImpact=clock
      if barrier {
        unit?.barrier=false
        bonus("SPERRE DURCHBROCHEN",250)
      }
      if let u=unit,u.car.damage.health==0 && !u.destroyed {
        u.destroyed=true
        offence(Int(RRDestroyed),at:car.position)
      }
    }
  }
  func retire(_ u:PoliceUnit,_ physics:SerializedJoltWorld) {
    physics.removeStaticMesh(u.car.id)
    models.recycle(u.car,u.model)
    units.removeAll { $0 === u }
  }
  func deploy(_ player:PolicePoint, parent:Entity, view:ARView,district:RallyDistrict,physics:SerializedJoltWorld) {
    guard clock>=spawnAfter else { return }
    spawnAfter=clock+0.55
    if stars==0 && clock>patrolAfter && !reduced {
      patrolUntil=clock+15;patrolAfter=clock+55
    }
    let level=stars>0 ? stars : clock<patrolUntil && !reduced ? 1 : 0
    guard level>0 || !units.isEmpty else { return }
    let center=stars==0 ? player : wanted.known.point
    let local=RallyCell(center)
    var area=0
    for z in -6...6 {
      for x in -6...6 where district.map.floor(local.offset(x,z)) != nil { area+=1 }
    }
    let capacity=Int(rrPoliceBudget(Int32(level),Int32(area),reduced))
    func visible(_ p:PolicePoint)->Bool {
      guard let screen=view.project(p) else { return false }
      return view.bounds.insetBy(dx:-18,dy:-18).contains(screen)
    }
    // Keep nearby units in the scene when the thermal budget shrinks.
    let candidates=units.sorted { simd_distance($0.car.position,center)>simd_distance($1.car.position,center) }
    for u in candidates {
      if u.car.damage.health==0 && u.retiredAt==nil { u.retiredAt=clock+4 }
      if (units.count>capacity || (u.retiredAt ?? .infinity)<clock) &&
        (!visible(u.car.position) || reduced || u.retiredAt != nil) {
        retire(u,physics)
      }
    }
    guard units.count<capacity else { return }
    let model:PoliceModel = units.isEmpty ? .patrol : stars>=4 && units.count>=2 ? .utility : .interceptor
    let traffic=district.fleet.cars
    let occupied=(traffic+units.map { $0.car }).map { $0.position }
    var site:PolicePoint?
    let seed=Float(clock*1.78)
    for i in 0..<32 {
      let a=seed+Float(i)*2.399
      let r:Float=0.25+Float(i%5)*0.064
      let cell=RallyCell(center+[sin(a)*r,0,cos(a)*r])
      guard let y=district.map.floor(cell),abs(center.y-y)<0.06 else { continue }
      let p=cell.point(y)
      guard rrSafeSpawn(simd_distance(p,player),occupied.map({simd_distance($0,p)}).min() ?? 10,
        district.map.covers(p,radius:0.03),Int32(stars)),open(p,0.038,district),
        canDrive(view,p,p+[0,0,0.002],model) else { continue }
      site=p
      if !visible(p) { break }
    }
    guard let p=site else { return }
    if traffic.filter({$0.model != nil}).count+units.count>=RallyTraffic.carLimit {
      let eligible=traffic.filter { $0.model != nil && $0.control != .player && $0.control != .reserved &&
        $0.control != .vacant && $0.departed == nil && simd_distance($0.position,player)>0.16 }
      guard let spare=eligible.max(by:{simd_distance($0.position,player)<simd_distance($1.position,player)}) else { return }
      physics.removeStaticMesh(spare.id)
      district.fleet.destroy(spare)
    }
    let car=models.make(model,at:p,yaw:atan2(center.x-p.x,center.z-p.z),parent:parent)
    units.append(PoliceUnit(car,model))
  }
}
