import RealityKit
import UIKit

enum PoliceModel: CaseIterable {
  case patrol, utility, interceptor
  var profile:String { self == .utility ? "offroad" : self == .patrol ? "sedan" : "convertible" }
  var length:Float { self == .utility ? 0.050 : self == .patrol ? 0.039 : 0.035 }
  var height:Float { self == .utility ? 0.032 : self == .patrol ? 0.023 : 0.020 }
}

@MainActor final class RallyPoliceModels {
  private var templates: [PoliceModel:Entity] = [:]
  private var pool: [(PoliceModel,Entity)] = []
  func trim() { pool.removeAll() }
  func recycle(_ car:StreetCar,_ model:PoliceModel) {
    car.pose.removeFromParent()
    if car.damage.percent == 0 && pool.count<4 {
      car.visual.root.removeFromParent()
      pool.append((model,car.visual.root))
    }
  }
  func make(_ model:PoliceModel, at p:SIMD3<Float>, yaw:Float, parent:Entity) -> StreetCar {
    let root:Entity
    if let i=pool.firstIndex(where:{ $0.0 == model }) { root=pool.remove(at:i).1 }
    else {
      if templates[model] == nil { templates[model]=prototype(model) }
      root=templates[model]!.clone(recursive:true)
    }
    let pose=Entity()
    pose.name="diag.police"
    parent.addChild(pose)
    pose.setPosition(p+[0,0.009,0],relativeTo:nil)
    pose.setOrientation(simd_quatf(angle:yaw,axis:[0,1,0]),relativeTo:nil)
    pose.addChild(root)
    let names=["front right","front left","rear right","rear left"]
    let visual=RallyVehicleVisual(root:root,wheels:names.compactMap { root.findEntity(named:$0) })
    let car=StreetCar(pose:pose,visual:visual,model:.sedan,profile:model.profile,floorY:p.y)
    car.control = .driving
    car.simulated=true
    return car
  }

  private func prototype(_ model:PoliceModel) -> Entity {
    let root=Entity(), body=Entity()
    body.name="police.shell"
    root.addChild(body)
    let suv=model == .utility, sport=model == .interceptor
    let navy=UIColor(red:0.035,green:0.062,blue:0.12,alpha:1)
    let glass=UIColor(red:0.09,green:0.24,blue:0.32,alpha:1)
    let top:Float=suv ? 0.356 : sport ? 0.255 : 0.315
    func part(_ name:String,_ size:SIMD3<Float>,_ at:SIMD3<Float>,_ color:UIColor,_ glow:Bool=false) {
      let mesh=MeshResource.generateBox(size:size,cornerRadius:min(0.026,min(size.x,min(size.y,size.z))*0.28))
      var paint = PhysicallyBasedMaterial()
      paint.baseColor = .init(tint: color)
      let hardware = ["push","grille","guard"].contains(name)
      paint.roughness = name == "glass" ? 0.12 : hardware ? 0.48 : 0.31
      paint.metallic = hardware ? 0.84 : 0.17
      paint.clearcoat = hardware ? 0.08 : 0.58
      paint.clearcoatRoughness = 0.19
      let block=ModelEntity(mesh:mesh,materials:[paint])
      if glow { block.model?.materials=[UnlitMaterial(color:color)] }
      block.name=name; block.position=at; body.addChild(block)
    }
    part("silhouette",[0.447,0.183,0.97],[0,0.035,0],navy)
    part("glass",[0.39,top-0.09,suv ? 0.69 : 0.54],[0,top/2+0.035,-0.064],glass)
    part("roof",[0.381,0.037,suv ? 0.64 : 0.44],[0,top,-0.076],suv ? navy : .white)
    part("guard",[0.45,suv ? 0.086 : 0.045,0.06],[0,-0.021,0.48],.darkGray)
    part("grille",[0.22,0.077,0.025],[0,0.044,0.484],.black)
    let label=MeshResource.generateText("BAY PD",extrusionDepth:0.002,font:.boldSystemFont(ofSize:0.065))
    for sign:Float in [-1,1] {
      part("door",[0.014,0.154,0.47],[sign*0.224,0.047,-0.02],suv ? .darkGray : .white)
      part("stripe",[0.018,0.019,0.43],[sign*0.224,0.003,-0.016],sport ? .systemOrange : .systemTeal)
      let letters=ModelEntity(mesh:label,materials:[UnlitMaterial(color:suv ? .white : navy)])
      letters.orientation=simd_quatf(angle:sign * .pi/2,axis:[0,1,0])
      letters.position=[sign*0.233,0.023,sign*0.108]
      body.addChild(letters)
      part("push",[0.024,0.155,0.025],[sign*0.107,0.024,0.509],.darkGray)
      part("head",[0.096,0.04,0.021],[sign*0.16,0.07,0.485],.white,true)
      part("tail",[0.118,0.035,0.027],[sign*0.153,0.054,-0.48],.systemRed,true)
      part(sign<0 ? "blue" : "red",[0.154,0.04,0.07],[sign*0.08,top+0.043,0],sign<0 ? .systemBlue : .systemRed,true)
    }
    root.scale=SIMD3(repeating:model.length)
    return RallyVehicleVisual.withWheels(root,expedition:suv).root
  }
}
