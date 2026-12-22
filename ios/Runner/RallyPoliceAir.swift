import RealityKit
import ARKit
import UIKit

@MainActor final class RallyPoliceAir {
  let body=Entity(),rotor=Entity(),tail=Entity(),lamp=Entity(),beam=Entity(),spot=Entity()
  private let clearance=ShapeResource.generateSphere(radius:0.065)
  private var velocity=PolicePoint.zero
  private var heading:Float=0
  private var sense=false
  private var orbit:Float=1
  private var aim=PolicePoint.zero
  var active:Bool { body.parent != nil }
  var position:PolicePoint { body.position(relativeTo:nil) }

  init() {
    let blue=UIColor(red:0.024,green:0.08,blue:0.19,alpha:1)
    func piece(_ root:Entity,_ size:PolicePoint,_ p:PolicePoint,_ color:UIColor,_ radius:Float=0.0007) {
      let m=ModelEntity(mesh:.generateBox(size:size,cornerRadius:radius),
          materials:[SimpleMaterial(color:color,roughness:0.28,isMetallic:true)])
      m.position=p;root.addChild(m)
    }
    body.name="diag.bay.air"
    piece(body,[0.029,0.024,0.049],[0,0,0],blue,0.011)
    piece(body,[0.0295,0.015,0.027],[0,0.003,0.016],UIColor.cyan.withAlphaComponent(0.65),0.007)
    piece(body,[0.031,0.003,0.043],[0,-0.004,0],.white)
    piece(body,[0.006,0.007,0.047],[0,0.004,-0.038],blue)
    piece(body,[0.003,0.017,0.01],[0,0.01,-0.06],.white)
    piece(body,[0.004,0.009,0.004],[0,0.014,0],.gray)
    for sign:Float in [-1,1] {
      piece(body,[0.002,0.002,0.04],[sign*0.011,-0.018,0],.darkGray)
      piece(body,[0.002,0.009,0.002],[sign*0.011,-0.014,0.007],.gray)
      piece(body,[0.002,0.009,0.002],[sign*0.011,-0.014,-0.009],.gray)
      piece(body,[0.003,0.002,0.003],[sign*0.015,0,-0.007],sign<0 ? .red : .green)
    }
    let text=ModelEntity(mesh:.generateText("BAY PD",extrusionDepth:0.0002,font:.boldSystemFont(ofSize:0.004)),
                         materials:[UnlitMaterial(color:.white)])
    text.position=[-0.007,0.0122,-0.01];text.orientation=simd_quatf(angle:-.pi/2,axis:[1,0,0])
    body.addChild(text)
    rotor.position=[0,0.02,0];body.addChild(rotor)
    tail.position=[0.004,0.01,-0.06];body.addChild(tail)
    piece(rotor,[0.108,0.001,0.003],.zero,.darkGray,0.0003)
    piece(rotor,[0.003,0.001,0.108],.zero,.darkGray,0.0003)
    piece(tail,[0.001,0.002,0.021],.zero,.black,0.0003)
    lamp.position=[0,-0.01,0.014];body.addChild(lamp)
    piece(lamp,[0.006,0.005,0.006],.zero,.white)
    var d=MeshDescriptor(name:"Searchlight")
    var points:[PolicePoint]=[.zero],indices:[UInt32]=[]
    for i in 0..<18 {
      let a=Float(i)*2*Float.pi/18
      points.append([cos(a)*0.093,sin(a)*0.093,1])
      let x=UInt32(i+1),y=UInt32((i+1)%18+1)
      indices += [0,x,y,0,y,x]
    }
    d.positions=MeshBuffers.Positions(points);d.primitives = .triangles(indices)
    if let mesh=try? MeshResource.generate(from:[d]) {
      beam.addChild(ModelEntity(mesh:mesh,materials:[UnlitMaterial(color:UIColor.yellow.withAlphaComponent(0.075))]))
    }
    for i in 1...4 {
      let glow=ModelEntity(mesh:.generateSphere(radius:Float(i)*0.023),
                           materials:[UnlitMaterial(color:UIColor.yellow.withAlphaComponent(0.13))])
      glow.scale.y=0.018;spot.addChild(glow)
    }
  }

  func stop() {
    for e in [body,beam,spot] where e.parent != nil { e.removeFromParent() }
    velocity = .zero;sense=false
  }
  func spin(_ time:Double) {
    guard active else { return }
    rotor.orientation=simd_quatf(angle:Float(time.truncatingRemainder(dividingBy:2))*10 * .pi,axis:[0,1,0])
    tail.orientation=simd_quatf(angle:Float(time.truncatingRemainder(dividingBy:2))*15 * .pi,axis:[1,0,0])
  }

  func tick(_ director:RallyPoliceDirector,_ view:ARView,_ district:RallyDistrict,_ parent:Entity,
            _ dt:Float,_ target:PolicePoint,_ hidden:Bool) -> Bool {
    let known=director.wanted.known.point,time=Float(director.clock)
    let cell=RallyCell(known)
    guard let floor=district.map.floor(cell) else { stop();return false }
    let focus=cell.point(floor)
    let roof=view.scene.raycast(origin:focus+[0,0.045,0],direction:[0,1,0],length:0.45,
      query:.nearest,mask:.sceneUnderstanding,relativeTo:nil).first
    let room=roof.map { $0.position.y-floor } ?? 0.44
    let height=min(0.32,room-0.085)
    let base=focus+[0,height,0]
    func clear(_ a:PolicePoint,_ b:PolicePoint)->Bool {
      guard district.map.floor(RallyCell(b)) != nil else { return false }
      let margin=PolicePoint(repeating:0.066)
      if district.buildings.contains(where:{ rrBlock(RRLocation(a),RRLocation(b),RRLocation($0.min-margin),RRLocation($0.max+margin))<=1 }) { return false }
      let q=simd_quatf(angle:0,axis:[0,1,0])
      return view.scene.convexCast(convexShape:clearance,fromPosition:a,fromOrientation:q,
        toPosition:b,toOrientation:q,query:.any,mask:.sceneUnderstanding,relativeTo:nil).isEmpty
    }
    if !active {
      guard rrFlightRoom(room,!clear(focus+[0,0.072,0],base),true) else { return false }
      for e in [body,beam,spot] { parent.addChild(e) }
      body.setPosition(base,relativeTo:nil)
      aim=known
    }
    let p=position
    let angle=time*1.6, radius:Float=0.124*orbit
    let desired=base+PolicePoint(sin(angle)*radius,sin(time*3)*0.007,cos(angle)*radius)
    let acceleration=(desired-p)*6-velocity*4
    velocity+=acceleration*dt
    if simd_length(velocity)>0.38 { velocity=simd_normalize(velocity)*0.38 }
    let next=p+velocity*dt
    if clear(p,next) { body.setPosition(next,relativeTo:nil) }
    else { velocity = .zero;orbit *= -1 }
    let towards=known-position
    let delta=atan2(towards.x,towards.z)-heading
    heading+=atan2(sin(delta),cos(delta))*dt*4
    body.orientation=simd_quatf(angle:heading,axis:[0,1,0])*simd_quatf(angle:simd_length(velocity)*0.45,axis:[1,0,0])
    let search=director.wanted.phase != Int32(RRPursuit)
    aim += (known+(search ? PolicePoint(sin(time*2)*0.19,0,cos(time*3)*0.17) : .zero)-aim)*min(1,dt*6)
    let origin=lamp.position(relativeTo:nil)
    guard simd_length(aim-origin)>0.02 else { return false }
    let dir=simd_normalize(aim-origin)
    let q=simd_quatf(from:PolicePoint(0,0,1),to:dir)
    lamp.setOrientation(q,relativeTo:nil)
    let hit=view.scene.raycast(origin:origin,direction:dir,length:0.7,query:.nearest,mask:.sceneUnderstanding,relativeTo:nil).first
    var length:Float=0.7,normal=PolicePoint(0,1,0)
    if let hit { length=hit.distance;normal=hit.normal }
    for b in district.buildings {
      let t=rrBlock(RRLocation(origin),RRLocation(origin+dir*0.7),RRLocation(b.min),RRLocation(b.max))
      if t*0.7<length {
        length=rrBeamRange(0.7,length,t*0.7)
        let offset=(origin+dir*length-b.center)/simd_max(b.extents,PolicePoint(repeating:0.0001))
        let axis=abs(offset.x)>abs(offset.z) ? 0 : 2
        let i=abs(offset.y)>abs(offset[axis]) ? 1 : axis
        normal = .zero;normal[i]=offset[i]>0 ? 1 : -1
      }
    }
    let surfaceOK=length>0.001 && simd_length(normal)>0.9 && simd_length(normal).isFinite
    beam.isEnabled = !director.reduced && surfaceOK
    spot.isEnabled=length<0.7 && beam.isEnabled
    if beam.isEnabled {
      beam.setPosition(origin,relativeTo:nil);beam.setOrientation(q,relativeTo:nil)
      beam.scale=PolicePoint(repeating:length)
      spot.setPosition(origin+dir*length+normal*0.0008,relativeTo:nil)
      spot.setOrientation(simd_quatf(from:PolicePoint(0,1,0),to:normal),relativeTo:nil)
      spot.scale=beam.scale
    }
    sense.toggle()
    return sense && !hidden && director.sight(origin,dir,target,view:view,district:district,observer:nil,air:true)
  }
}
