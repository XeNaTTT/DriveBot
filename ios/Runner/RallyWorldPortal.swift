import RealityKit
import UIKit

@MainActor final class RallyWorldPortal {
  let digital=RallyDigitalView()
  lazy var atlas=RallyRoomAtlas()
  static var score:Int { Int(RallyRecords.shared.best["total"]?.value ?? 0) }
  static var unlocked:Bool {
    RallyRecords.shared.chapter.open || UserDefaults.standard.bool(forKey:RRSlots.key("rally.portal"))
  }

  // Match the twin energy arcs and floor light of the world-space portal.
  private static func badge(open:Bool) -> UIImage {
    UIGraphicsImageRenderer(size:CGSize(width:23,height:20)).image { _ in
      for layer in 0...1 {
        let arc = UIBezierPath(arcCenter:CGPoint(x:11.5,y:17),radius:layer==0 ? 9 : 6,
          startAngle:.pi,endAngle:2 * .pi,clockwise:true)
        arc.lineWidth=2
        arc.lineCapStyle = .round
        (layer==0 ? ComicControls.lemon : ComicControls.mint).setStroke()
        arc.stroke()
      }
      (open ? ComicControls.lemon : ComicControls.mint).setFill()
      UIBezierPath(ovalIn:CGRect(x:2,y:17,width:19,height:2)).fill()
      if open { UIBezierPath(ovalIn:CGRect(x:8,y:12,width:7,height:5)).fill() }
    }
  }
  private static let badges = [badge(open:false),badge(open:true)]
  static func formatScore(_ label:UILabel,value:Int,open:Bool,star:Bool=false) {
    let count=value.formatted(.number.locale(Locale(identifier:"de_DE")))
    let caption=(star ? "★ " : "")+count+(open ? " PTS  " : " / 10.000  ")
    guard label.accessibilityValue != caption else { return }
    label.accessibilityValue=caption
    label.accessibilityLabel=open ? "Portal geöffnet" : "Portal ab 10.000 Punkten"
    label.adjustsFontSizeToFitWidth=true
    label.minimumScaleFactor=0.65
    let icon=NSTextAttachment()
    icon.image=badges[open ? 1 : 0]
    icon.bounds=CGRect(x:0,y:-4,width:23,height:20)
    let text=NSMutableAttributedString(string:caption)
    text.append(NSAttributedString(attachment:icon))
    label.attributedText=text
  }
  private let label=UILabel(), note=UILabel(), progress=UIProgressView(progressViewStyle:.bar)
  private var displayed=RallyWorldPortal.score, previous=RallyWorldPortal.score
  private var permanent=false
  private var anchor:AnchorEntity?
  private var validation = RallyLandmarkCheck()
  private var city:Entity?
  private var ring=Entity()
  private var sparks=[Entity]()
  private var last:(SIMD3<Float>,Double,UInt)?
  private var check=0.0, opened=0.0
  private(set) var position:SIMD3<Float>?
  private var armed=false
  func exitYaw(_ yaw:Float) -> Float {
    guard let anchor, yaw.isFinite else { return 0 }
    let v=anchor.orientation.inverse.act(SIMD3<Float>(sin(yaw),0,cos(yaw)))
    // Both portal faces lead onto the same outbound boulevard.
    return max(-0.25,min(0.25,atan2(v.x,abs(v.z))))
  }
  func message(_ text:String) {
    note.text=text
    note.layer.removeAllAnimations()
    note.alpha=1
    UIView.animate(withDuration:0.45,delay:2,options:.beginFromCurrentState) { self.note.alpha=0 }
  }
  func hud(_ root:UIView, visible:Bool) {
    if label.superview==nil {
      for v in [label,note] {
        v.translatesAutoresizingMaskIntoConstraints=false
        v.font=UIFont.systemFont(ofSize:v === label ? 17 : 13,weight:.black)
        v.textAlignment = .center
        v.backgroundColor=UIColor(red:0.08,green:0.16,blue:0.19,alpha:0.86)
        v.textColor = v === label ? .white : .systemYellow
        v.layer.cornerRadius=10; v.clipsToBounds=true
        root.addSubview(v)
      }
      progress.progressTintColor = .systemMint
      progress.trackTintColor = .darkGray
      progress.frame=CGRect(x:9,y:30,width:130,height:4)
      label.addSubview(progress)
      NSLayoutConstraint.activate([label.leadingAnchor.constraint(equalTo:root.safeAreaLayoutGuide.leadingAnchor,constant:65),
        label.topAnchor.constraint(equalTo:root.safeAreaLayoutGuide.topAnchor,constant:6),
        label.widthAnchor.constraint(equalToConstant:148),label.heightAnchor.constraint(equalToConstant:38),
        note.leadingAnchor.constraint(equalTo:label.leadingAnchor),note.topAnchor.constraint(equalTo:label.bottomAnchor,constant:3),
        note.heightAnchor.constraint(equalToConstant:24),note.widthAnchor.constraint(greaterThanOrEqualToConstant:148)])
    }
    label.isHidden = !visible; note.isHidden = !visible
    let value=Self.score
    if value>previous { message("+ "+String(value-previous)+" PTS") }
    previous=value
    displayed=min(value,displayed+max(1,(value-displayed)/3))
    if !permanent && Self.unlocked {
      permanent=true
      UserDefaults.standard.set(true,forKey:RRSlots.key("rally.portal"))
    }
    Self.formatScore(label,value:displayed,open:permanent)
    progress.setProgress(permanent ? 1 : min(1,Float(value)/10000),animated:true)
  }
  func clear(_ coordinator:RallySceneCoordinator) {
    coordinator.remove(anchor)
    validation = RallyLandmarkCheck()
    anchor=nil; city=nil; position=nil; sparks.removeAll(); ring=Entity(); interrupt()
  }
  func interrupt() { last=nil; armed=false }
  func tick(_ view:ARView, district:RallyDistrict, coordinator:RallySceneCoordinator, car:SIMD3<Float>,
            now:Double, epoch:UInt, driving:Bool, story:Bool=false, notify:()->Void) -> Bool {
    guard permanent || (story && GrandPrixFeature.enabled) else { return false }
    if now>=check {
      check=now+1
      var replace = position == nil
      if let p=position {
        let valid = district.map.covers(p,radius:0.06) && district.permits(p) && atlas.connected(p)
        replace = validation.shouldReplace(valid:valid)
        if replace && district.wallCell(RallyCell(p)) { clear(coordinator) }
      }
      if replace, let p=atlas.gate(district,near:car,story:story), p != position {
        clear(coordinator)
        let a=AnchorEntity(world:p)
        a.orientation=simd_quatf(angle:atan2(p.x-car.x,p.z-car.z),axis:[0,1,0])
        a.addChild(ring)
        if !RallyProp.mount("Portal", on:ring, width:0.196) {
          for i in 0..<24 {
            let t = Float.pi * (Float(i)+0.5)/24
            let part = ModelEntity(mesh:.generateBox(size:[0.012,0.006,0.006]),
              materials:[UnlitMaterial(color:ComicControls.mint)])
            part.position = [cos(t)*0.084,sin(t)*0.084,0]
            part.orientation = simd_quatf(angle:t + .pi/2,axis:[0,0,1])
            ring.addChild(part)
          }
        }
        let spark=ModelEntity(mesh:.generateSphere(radius:0.0016),materials:[UnlitMaterial(color:.white)])
        for _ in 0..<12 {
          let s=spark.clone(recursive:false)
          if story { a.addChild(s) } else { ring.addChild(s) }
          sparks.append(s)
        }
        if story {
          let skyline=RallyStoryArt.skyline()
          skyline.position.z=0.012
          skyline.isEnabled=false; city=skyline; ring.addChild(skyline)
          for i in 0..<7 {
            let shine=RallyStoryArt.piece(ring,[0.145-Float(i)*0.014,0.001,0.004],[0,0.001,-Float(i)*0.007],i%2==0 ? RallyStoryArt.enamel : RallyStoryArt.cream)
            shine.name="reflection"
          }
          UIImpactFeedbackGenerator(style:.medium).impactOccurred()
        }
        coordinator.mount(a,in:view)
        anchor=a; position=p; opened=now
        message("  ◆ PORTAL OFFEN  "); notify()
      }
    }
    guard let a=anchor else { return false }
    let t=Float(now-opened)
    ring.scale=SIMD3(repeating:min(1,0.01+t*2)*(1+0.035*sin(t*4)))
    if story {
      city?.isEnabled=t>=3
      ring.scale.y=min(1,max(0.001,t-1))
      ring.scale.x=0.025+0.975*min(1,max(0,t-2))
    }
    for (i,s) in sparks.enumerated() {
      let u=Float(i)*2.4+t
      if story {
        s.scale=[1,1+6*abs(sin(t*11+Float(i))),1]
        s.orientation=simd_quatf(angle:u*2,axis:[0,0,1])
      }
      s.position=[cos(u)*0.076,abs(sin(u))*0.076,0.022*sin(u*3)]
    }
    guard driving,t>(story ? 4 : 0.6) else { interrupt(); return false }
    let p=a.convert(position:car,from:nil)
    if abs(p.z)>0.08 { armed=true }
    defer { last=(p,now,epoch) }
    guard armed,let (old,time,id)=last,id==epoch else { return false }
    return rrPass(old.x,old.z,p.x,p.z,p.y,now-time)
  }
}


@MainActor enum RallyProp {
  // Share RealityKit mesh resources between visits. Each instance owns its pose.
  private static var templates = [String:Entity]()
  static func mount(_ name:String, on parent:Entity, width:Float) -> Bool {
    if templates[name] == nil,
       let url = Bundle.main.url(forResource:name,withExtension:"usdz",subdirectory:"RallyAssets"),
       let loaded = try? Entity.load(contentsOf:url) {
      templates[name] = loaded
    }
    guard let source = templates[name] else { return false }
    let instance = source.clone(recursive:true)
    let container = Entity()
    container.addChild(instance)
    let box = instance.visualBounds(relativeTo:container)
    guard box.extents.x > 0.0001, box.extents.x.isFinite else { return false }
    instance.position -= [box.center.x,box.min.y,box.center.z]
    container.scale = SIMD3(repeating:width/box.extents.x)
    parent.addChild(container)
    return true
  }
}
