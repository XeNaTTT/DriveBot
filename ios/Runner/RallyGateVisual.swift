import RealityKit
import UIKit

/// One gate root per race view. Its two appearances share a local floor origin.
@preconcurrency @MainActor
final class RallyGateVisual {
  typealias Point = SIMD3<Float>
  private let root = Entity()
  private let opening = RallyCourse.gateHalfWidth
  private let height = RallyCourse.gateHeight
  private var checkpoint: ModelEntity?
  private var finish: Entity?
  private var active: Entity?
  private var pulseMaterials: [PhysicallyBasedMaterial] = []
  private var lastPulse = -1
  private var sparks: [ModelEntity] = []
  private var finishTime: Double?

  func releaseUnusedResources() {
    if active !== finish { finish = nil }
    if active !== checkpoint {
      checkpoint = nil
      pulseMaterials.removeAll()
    }
    if finishTime != nil { detach() }
    for spark in sparks { spark.removeFromParent() }
    sparks.removeAll()
  }

  func detach() {
    root.removeFromParent()
    active?.removeFromParent()
    active = nil
    finishTime = nil
    for spark in sparks { spark.isEnabled = false }
  }

  func place(in anchor: AnchorEntity, at point: Point, normal: Point, halfWidth: Float, final: Bool) {
    guard simd_length(point).isFinite, simd_length(normal).isFinite,
          simd_length(normal) > 0.001, halfWidth.isFinite, halfWidth > 0, halfWidth < 2 else { return }
    if root.parent !== anchor { detach(); anchor.addChild(root) }
    active?.removeFromParent()
    if final {
      if finish == nil { finish = buildFinish() }
      active = finish
    } else {
      if checkpoint == nil { checkpoint = buildArch() }
      active = checkpoint
    }
    if let active { root.addChild(active) }
    root.position = point
    root.orientation = simd_quatf(angle:atan2(normal.x,normal.z),axis:[0,1,0])
    root.scale = [halfWidth/opening,1,1]
    lastPulse = -1
  }

  func celebrate(at time: Double) {
    guard active != nil else { return }
    active?.removeFromParent()
    active = nil
    finishTime = time
    if sparks.isEmpty {
      let mesh = MeshResource.generateBox(size:[0.002,0.003,0.001])
      for i in 0..<10 {
        let e = ModelEntity(mesh:mesh,materials:[UnlitMaterial(color:i.isMultiple(of:2) ? .white : ComicControls.mint)])
        root.addChild(e)
        sparks.append(e)
      }
    }
    for spark in sparks { spark.isEnabled = true }
  }

  func update(time: Double) {
    if let start = finishTime {
      let t = Float(time-start)
      if t >= 0.55 { detach(); return }
      for (i,spark) in sparks.enumerated() {
        let x = Float(i)/9 - 0.5
        spark.position = [x*(0.10+t*0.12),height*0.65 + t*(0.10+0.015*Float(i%3))-0.24*t*t,0.02*t]
        spark.orientation = simd_quatf(angle:Float(i)+t*4,axis:[0,0,1])
      }
    } else if let checkpoint, active === checkpoint {
      let phase = Int(time*10)%pulseMaterials.count
      if phase != lastPulse {
        lastPulse = phase
        checkpoint.model?.materials = [pulseMaterials[phase]]
      }
    }
  }

  private func emissive(_ color: UIColor, intensity: Float) -> PhysicallyBasedMaterial {
    var material = PhysicallyBasedMaterial()
    material.baseColor = .init(tint:color)
    material.emissiveColor = .init(color:color)
    material.emissiveIntensity = intensity
    return material
  }

  private func buildArch() -> ModelEntity {
    let amber = UIColor(red:0.94,green:0.61,blue:0.21,alpha:1)
    pulseMaterials = (0..<16).map { i in
      emissive(amber,intensity:0.32+0.09*sin(Float(i) * .pi / 8))
    }
    let path = (0...40).map { i -> Point in
      let a = Float(i) * .pi / 40
      return [-opening*cos(a),height*sin(a),0]
    }
    let arch = ModelEntity()
    if let mesh = tube(path,radius:0.003) { arch.model = ModelComponent(mesh:mesh,materials:[pulseMaterials[0]]) }
    for sign: Float in [-1,1] {
      let foot = ModelEntity(mesh:.generateBox(size:[0.011,0.003,0.009]),materials:[pulseMaterials[0]])
      foot.position = [sign*opening,0.0015,0]
      arch.addChild(foot)
    }
    return arch
  }

  private func buildFinish() -> Entity {
    let e = Entity()
    let radius: Float = 0.018
    let enamel = emissive(ComicControls.mint,intensity:0.34)
    var path: [Point] = [[-opening,0,0]]
    for i in 0...12 {
      let angle = Float(i) * .pi / 24
      path.append([-opening+radius-radius*cos(angle),height-radius+radius*sin(angle),0])
    }
    for i in 0...12 {
      let angle = Float(i) * .pi / 24
      path.append([opening-radius+radius*sin(angle),height-radius+radius*cos(angle),0])
    }
    path.append([opening,0,0])
    if let body = tube(path,radius:0.004) {
      e.addChild(ModelEntity(mesh:body,materials:[UnlitMaterial(color:.black)]))
    }
    // A thin turquoise strip on each face keeps both uprights visible on a dark floor.
    if let stripe = tube(path,radius:0.0014) {
      for z: Float in [-0.0038,0.0038] {
        let trim = ModelEntity(mesh:stripe,materials:[enamel])
        trim.position.z = z
        e.addChild(trim)
      }
    }
    let beamWidth = 2*(opening-radius)
    let white = UnlitMaterial(color:.white), black = UnlitMaterial(color:.black)
    let beam = ModelEntity(mesh:.generateBox(size:[beamWidth,0.010,0.007]),materials:[white])
    beam.position.y = height
    e.addChild(beam)
    let columns = 20
    let cell = beamWidth/Float(columns)
    var vertices: [Point] = []
    var indices: [UInt32] = []
    for i in 0..<columns {
      let x = -beamWidth/2 + Float(i)*cell
      let y: Float = i.isMultiple(of:2) ? 0 : -0.005
      for facing: Float in [-1,1] {
        let z = facing*0.0037
        let k = UInt32(vertices.count)
        vertices += [[x,y,z],[x+cell,y,z],[x+cell,y+0.005,z],[x,y+0.005,z]]
        indices += facing > 0 ? [k,k+1,k+2,k,k+2,k+3] : [k,k+2,k+1,k,k+3,k+2]
      }
    }
    var checker = MeshDescriptor(name:"Finish flag")
    checker.positions = MeshBuffers.Positions(vertices)
    checker.primitives = .triangles(indices)
    if let mesh = try? MeshResource.generate(from:[checker]) {
      beam.addChild(ModelEntity(mesh:mesh,materials:[black]))
    }
    let sign = ModelEntity(mesh:.generateBox(size:[0.063,0.017,0.003]),materials:[UnlitMaterial(color:.darkGray)])
    sign.position.y = height-0.015
    e.addChild(sign)
    let letters = MeshResource.generateText("FINISH",extrusionDepth:0.01,font:.boldSystemFont(ofSize:1))
    for facing: Float in [-1,1] {
      let title = ModelEntity(mesh:letters,materials:[white])
      let bounds = title.visualBounds(relativeTo:title)
      let scale = 0.053/max(bounds.extents.x,0.001)
      title.scale = Point(repeating:scale)
      title.orientation = simd_quatf(angle:facing < 0 ? .pi : 0,axis:[0,1,0])
      title.position = Point(0,0,facing*0.002)-title.orientation.act(bounds.center*scale)
      sign.addChild(title)
    }
    return e
  }

  /// Parallel 8-sided tube sections follow an open path in the XY plane.
  private func tube(_ path: [Point], radius: Float) -> MeshResource? {
    var positions: [Point] = [], normals: [Point] = [], indices: [UInt32] = []
    for i in path.indices {
      let tangent = simd_normalize(path[min(i+1,path.count-1)]-path[max(0,i-1)])
      let outward = Point(-tangent.y,tangent.x,0)
      for side in 0...8 {
        let angle = Float(side) * .pi / 4
        let normal = outward*cos(angle)+Point(0,0,sin(angle))
        normals.append(normal)
        positions.append(path[i]+normal*radius)
        if i+1 < path.count && side < 8 {
          let k = UInt32(i*9+side)
          indices += [k,k+1,k+9,k+1,k+10,k+9]
        }
      }
    }
    var descriptor = MeshDescriptor(name:"Open race gate")
    descriptor.positions = MeshBuffers.Positions(positions)
    descriptor.normals = MeshBuffers.Normals(normals)
    descriptor.primitives = .triangles(indices)
    return try? MeshResource.generate(from:[descriptor])
  }
}
