import UIKit
import RealityKit
import simd

struct RallyStoryProgress: Codable, Equatable {
  static let titles = ["GHOST SIGNAL","THE PASSENGER","BREAK THROUGH"]
  static let rewards = [2000,3000,5000]
  var version = 1
  private(set) var started = false
  private(set) var signals = 0
  private(set) var boarded = false
  private(set) var key = false
  private(set) var gates = 0
  private(set) var paid = 0
  private(set) var arrived = false
  var open: Bool { gates == 5 }
  var mission: Int { arrived ? 3 : key ? 2 : signals == 3 ? 1 : 0 }
  func mayPlaceLocal(after seconds: Double) -> Bool {
    mission != 1 || !boarded || seconds >= 24
  }
  // Session coordinates belong to the current atlas only.
  static func destination(_ points: [SIMD3<Float>], from car: SIMD3<Float>,
                          excluding visited: [SIMD3<Float>],
                          valid: (SIMD3<Float>) -> Bool) -> SIMD3<Float>? {
    func squared(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Float {
      let d = a-b
      return d.x*d.x+d.z*d.z
    }
    return points.sorted { squared($0,car)>squared($1,car) }.first { q in
      squared(q,car)>0.04 && !visited.contains { squared($0,q)<0.0196 } && valid(q)
    }
  }
  enum Step { case start, signal, pickup, delivery, gate, arrival }
  mutating func apply(_ step: Step, tracking: Bool = true) -> Int {
    guard tracking, !arrived, started || step == .start else { return 0 }
    switch (mission,step) {
    case (_, .start): started = true
    case (0,.signal): signals += 1
    case (1,.pickup) where !boarded: boarded = true
    case (1,.delivery) where boarded: key = true
    case (2,.gate) where !open: gates += 1
    case (2,.arrival) where open: arrived = true
    default: return 0
    }
    guard paid < (open ? 3 : mission) else { return 0 }
    defer { paid += 1 }
    return Self.rewards[paid]
  }
}

// Scoped to one web view. Closing or failing invalidates its pending acknowledgement.
struct RallyStoryCrossing {
  var arrival: (() -> Void)?
  mutating func close() { arrival = nil }
  mutating func ready() {
    let action = arrival
    close()
    action?()
  }
}

@MainActor enum RallyStoryChapter {
  static let art: UIImage? = {
    guard let url = Bundle.main.url(forResource:"Story",withExtension:"png",subdirectory:"RallyAssets") else { return nil }
    return UIImage(contentsOfFile:url.path)
  }()
  static func picture(_ index:Int) -> UIImageView {
    let v = UIImageView(image:art)
    v.layer.contentsRect = CGRect(x:CGFloat(index%2)*0.5+0.005,y:CGFloat(index/2)*0.5+0.005,width:0.49,height:0.49)
    v.contentMode = .scaleToFill
    v.clipsToBounds = true
    v.layer.cornerRadius = 12
    return v
  }
  static func label(_ text:String,_ size:CGFloat,_ color:UIColor = .white) -> UILabel {
    let v = UILabel()
    v.text=text; v.textColor=color; v.textAlignment = .center
    let base = UIFont.systemFont(ofSize:size,weight:.black)
    v.font = UIFont(descriptor:base.fontDescriptor.withSymbolicTraits(.traitItalic) ?? base.fontDescriptor,size:size)
    v.adjustsFontSizeToFitWidth=true; v.minimumScaleFactor=0.58
    return v
  }
  static func show(in window:UIView, completion:@escaping (Bool)->Void) {
    let p=RallyRecords.shared.chapter
    let panel=UIView(frame:window.bounds)
    panel.autoresizingMask=[.flexibleWidth,.flexibleHeight]
    panel.backgroundColor=UIColor(red:0.057,green:0.03,blue:0.14,alpha:0.99)
    let stack=UIStackView()
    stack.axis = .vertical; stack.spacing=6
    stack.translatesAutoresizingMaskIntoConstraints=false
    panel.addSubview(stack)
    let safe=panel.safeAreaLayoutGuide
    NSLayoutConstraint.activate([stack.leadingAnchor.constraint(equalTo:safe.leadingAnchor,constant:12),
      stack.trailingAnchor.constraint(equalTo:safe.trailingAnchor,constant:-12),
      stack.topAnchor.constraint(equalTo:safe.topAnchor,constant:5),
      stack.bottomAnchor.constraint(equalTo:safe.bottomAnchor,constant:-5)])
    let head=UIStackView()
    head.addArrangedSubview(label("THE OTHER SIDE",25,.systemPink))
    head.addArrangedSubview(label("Kapitel 1 – Das unbekannte Signal",16))
    let close=UIButton(type:.system)
    close.setTitle("  Freies Spiel  ×  ",for:.normal); close.tintColor = .systemMint
    close.addAction(UIAction { [weak panel] _ in panel?.removeFromSuperview(); completion(false) },for:.touchUpInside)
    head.addArrangedSubview(close)
    head.heightAnchor.constraint(equalToConstant:39).isActive=true
    stack.addArrangedSubview(head)
    let row=UIStackView()
    row.distribution = .fillEqually; row.spacing=10
    stack.addArrangedSubview(row)
    for i in 0..<3 {
      let card=UIStackView()
      card.axis = .vertical; card.spacing=3
      card.isLayoutMarginsRelativeArrangement=true
      card.layoutMargins=UIEdgeInsets(top:7,left:8,bottom:7,right:8)
      card.layer.cornerRadius=16
      card.backgroundColor=UIColor(red:0.16,green:0.105,blue:0.26,alpha:1)
      let color:[UIColor] = [.systemMint,.systemYellow,.systemPink]
      let active=i==p.mission
      card.layer.borderColor=color[i].cgColor; card.layer.borderWidth=active ? 2 : 0
      row.addArrangedSubview(card)
      let image=picture(i)
      image.setContentCompressionResistancePriority(.defaultLow,for:.vertical)
      image.setContentCompressionResistancePriority(.defaultLow,for:.horizontal)
      let frame=UIView()
      frame.clipsToBounds=true
      image.translatesAutoresizingMaskIntoConstraints=false
      frame.addSubview(image)
      NSLayoutConstraint.activate([image.widthAnchor.constraint(equalTo:frame.widthAnchor),
        image.heightAnchor.constraint(equalTo:image.widthAnchor),image.centerXAnchor.constraint(equalTo:frame.centerXAnchor),
        image.centerYAnchor.constraint(equalTo:frame.centerYAnchor)])
      frame.layer.cornerRadius=10
      card.addArrangedSubview(frame)
      let texts=["Spüre drei Signalquellen auf.","Bring den Fahrgast ans Ziel.","Lade fünf Tore und durchquere das Portal."]
      let counts=[p.signals,p.key ? 2 : p.boarded ? 1 : 0,p.gates+(p.arrived ? 1 : 0)]
      let limits=[3,2,6]
      let state=i<p.mission ? "Abgeschlossen" : active ? (p.started ? "Aktiv" : "Verfügbar") : "Gesperrt"
      card.addArrangedSubview(label(RallyStoryProgress.titles[i],19,color[i]))
      card.addArrangedSubview(label(texts[i],13))
      card.addArrangedSubview(label("★ +\(RallyStoryProgress.rewards[i])   ·   \(counts[i])/\(limits[i])",14,.systemYellow))
      let bar=UIProgressView(progressViewStyle:.bar)
      bar.progress=Float(counts[i])/Float(limits[i]); bar.progressTintColor=color[i]
      card.addArrangedSubview(bar)
      card.addArrangedSubview(label(state,12))
      let play=UIButton(type:.system)
      play.isEnabled=active; play.layer.cornerRadius=10
      play.backgroundColor=active ? color[i] : .darkGray
      play.setTitleColor(.black,for:.normal)
      play.setTitle(active && p.started ? "FORTSETZEN" : "STARTEN",for:.normal)
      play.titleLabel?.font = .boldSystemFont(ofSize:16)
      play.heightAnchor.constraint(equalToConstant:40).isActive=true
      play.addAction(UIAction { [weak panel] _ in
        panel?.removeFromSuperview(); completion(true)
      },for:.touchUpInside)
      card.addArrangedSubview(play)
    }
    window.addSubview(panel)
  }
}

@MainActor final class RallyStoryHUD {
  private let mission=RallyStoryChapter.label("",14)
  private let score=RallyStoryChapter.label("",14,.systemYellow)
  private let radio=UIView()
  private let voice=RallyStoryChapter.label("",14)
  private let face=RallyStoryChapter.picture(3)
  private var lines:[(String,Int,Double)]=[]
  private var left=0.0

  func say(_ text:String,_ portrait:Int=3,_ duration:Double=4) {
    lines.append((text,portrait,duration))
  }
  func hide() { for v in [mission,score,radio] { v.isHidden=true } }
  func update(_ root:UIView,_ dt:Double,_ text:String) {
    if mission.superview==nil {
      for v in [mission,score,radio] {
        v.backgroundColor=UIColor(red:0.06,green:0.025,blue:0.15,alpha:0.89)
        v.layer.cornerRadius=10; v.clipsToBounds=true; v.isUserInteractionEnabled=false
        root.addSubview(v)
      }
      mission.numberOfLines=2
      voice.numberOfLines=3
      radio.addSubview(face); radio.addSubview(voice)
    }
    let r=root.safeAreaLayoutGuide.layoutFrame
    let w=min(200,r.width*0.29)
    mission.frame=CGRect(x:r.minX+60,y:r.minY+5,width:w,height:43)
    score.frame=CGRect(x:r.maxX-215,y:r.minY+60,width:153,height:32)
    mission.isHidden=false; score.isHidden=false
    mission.text=text
    let total=RallyWorldPortal.score
    RallyWorldPortal.formatScore(score,value:total,open:RallyWorldPortal.unlocked,star:true)
    left-=dt
    if left<=0 && !lines.isEmpty {
      let (line,index,duration)=lines.removeFirst()
      left=duration
      face.layer.contentsRect.origin=CGPoint(x:CGFloat(index%2)*0.5+0.005,y:CGFloat(index/2)*0.5+0.005)
      voice.text=(index==3 ? "NOVA   " : index==1 ? "PASSAGIER   " : "")+line
      voice.textColor=index==3 ? .systemMint : .systemYellow
      radio.transform=CGAffineTransform(scaleX:0.88,y:0.88)
      UIView.animate(withDuration:0.25) { self.radio.transform = .identity }
    }
    radio.isHidden=left<=0
    let width=min(370,r.width*0.54)
    radio.bounds=CGRect(x:0,y:0,width:width,height:60)
    radio.center=CGPoint(x:r.midX,y:r.maxY-37)
    face.frame=CGRect(x:4,y:4,width:52,height:52)
    voice.frame=CGRect(x:62,y:1,width:width-68,height:58)
  }
}

@MainActor enum RallyStoryArt {
  @discardableResult static func piece(_ parent:Entity,_ size:SIMD3<Float>,_ p:SIMD3<Float>,_ color:UIColor) -> ModelEntity {
    let v=ModelEntity(mesh:.generateBox(size:size,cornerRadius:min(size.x,size.y,size.z)*0.18),
                      materials:[UnlitMaterial(color:color)])
    v.position=p; parent.addChild(v); return v
  }
  static func skyline() -> Entity {
    let city=Entity()
    piece(city,[0.113,0.053,0.002],[0,0.028,0],.systemIndigo)
    let sun=ModelEntity(mesh:.generateSphere(radius:0.017),materials:[UnlitMaterial(color:.systemOrange)])
    sun.position=[0.018,0.037,0]; sun.scale.z=0.1; city.addChild(sun)
    for side:Float in [-1,1] {
      for i in -4...4 {
        let h:Float=0.012+Float((i*i+3)%7)*0.004
        let x=Float(i)*0.011
        piece(city,[0.010,h,0.002],[x,h/2,side*0.003],.black)
        piece(city,[0.009,0.002,0.002],[x,h,side*0.005],.systemPink)
      }
      piece(city,[0.002,0.035,0.002],[-0.037,0.018,side*0.007],.black)
      for i in -2...2 {
        let leaf=piece(city,[0.023,0.003,0.002],[-0.037,0.036,side*0.007],.systemMint)
        leaf.orientation=simd_quatf(angle:Float(i)*0.54,axis:[0,0,1])
      }
    }
    return city
  }
}

@MainActor final class RallyStoryDirector {
  typealias Point=SIMD3<Float>
  private let hud=RallyStoryHUD()
  private let gate=RallyGateVisual()
  private var anchor:AnchorEntity?
  private var focus=Entity(), actor=Entity(), bag=Entity()
  private var invalidSamples = 0
  private var target:Point?
  private var visited:[Point]=[]
  private var course:RallyCourse?
  private var previous:Point?
  private var lastTime:Double?
  private var clock=0.0, next=0.0, hold=0.0, explore=0.0, animation=0.0
  private var introduced = -1
  private var near=false, reduced=false

  private var particles=[Entity]()
  private var pulseUntil=0.0, hintAfter=0.0
  private(set) var guide:Point?
  private(set) var active=false
  func start() {
    guard !progress.arrived else { return }
    RallyRecords.shared.advanceStory(.start)
    active=true
  }
  private var progress:RallyStoryProgress { RallyRecords.shared.chapter }
  var taxi:Bool { active && progress.mission==1 && progress.boarded }
  var finale:Bool { active && progress.open }
  var reserved:Point? { target }
  func pause() { lastTime=nil; previous=nil; hold=0; guide=nil; hud.hide() }
  func trim() { reduced=true; particles.forEach{$0.removeFromParent()}; particles=[]; gate.releaseUnusedResources() }
  func reset(_ coordinator:RallySceneCoordinator) {
    pause(); clear(coordinator); visited=[]; explore=0; animation=0; pulseUntil=0; next=0; near=false
  }
  private func clear(_ coordinator:RallySceneCoordinator) {
    gate.detach(); coordinator.remove(anchor); anchor=nil; target=nil; course=nil
    guide=nil; previous=nil; particles=[]; focus=Entity(); actor=Entity(); bag=Entity()
  }
  func arrival() {
    guard finale else { return }
    RallyRecords.shared.advanceStory(.arrival)
    active=false; guide=nil; hud.hide()
  }
  func opening() {
    hud.say("Da ist es. Ich wusste, dass es existiert.",3,3)
    hud.say("Fahr durch.",3,2)
  }
  func scanHint() { hud.say("Mehr freien Boden scannen.",3,2) }
  func retry() { hud.say("Portal stabil. Versuch es noch einmal.") }
  private func intro(_ m:Int) {
    guard introduced != m else { return }
    introduced=m
    switch m {
    case 0:
      hud.say("Hey ... kannst du mich hören? Irgendetwas stimmt mit dieser Stadt nicht.")
      hud.say("Ich empfange drei Signale. Finde heraus, woher sie kommen.")
    case 1:
      if !progress.boarded { hud.say("Ich kenne jemanden, der weiß, was hier passiert. Hol ihn ab. Und stell keine Fragen.",3,6) }
      else { passengerLines() }
    default:
      if !progress.open {
        hud.say("Wir haben den Schlüssel. Jetzt brauchen wir nur noch genug Energie.")
        hud.say("Fahr durch die Energietore. Und wenn sich das Portal öffnet ... geh nicht vom Gas.",3,5)
      }
    }
  }
  private func passengerLines() {
    hud.say("Diese Welt ist nur die Oberfläche.",1)
    hud.say("Alles, was du hier entdeckst, existiert irgendwo noch einmal.",1)
  }

  private func place(_ p:Point,car:Point,view:ARView,coordinator:RallySceneCoordinator) {
    invalidSamples = 0
    target=p
    let a=AnchorEntity(world:p)
    anchor=a; a.addChild(focus)
    let part=RallyStoryArt.piece
    let m=progress.mission
    if m==2 {
      let n=simd_normalize(Point(p.x-car.x,0,p.z-car.z))
      course=RallyCourse(start:car,gates:[p],normals:[n])
      gate.place(in:a,at:.zero,normal:n,halfWidth:0.092,final:false)
    } else {
      for i in 0..<20 {
        let t=Float(i)*Float.pi/10
        let block=part(focus,[0.016,0.001,0.004],[sin(t)*0.054,0.002,cos(t)*0.054],.systemMint)
        block.orientation=simd_quatf(angle:t,axis:[0,1,0])
      }
      a.addChild(actor)
      if m==0 {
        _=part(actor,[0.024,0.032,0.019],[0,0.016,0],.black)
        _=part(actor,[0.019,0.010,0.021],[0,0.021,0],.cyan)
        _=part(actor,[0.002,0.033,0.002],[0.008,0.043,0],.systemYellow)
      } else {
        _=part(actor,[0.014,0.024,0.009],[0,0.024,0],.systemIndigo)
        _=part(actor,[0.011,0.012,0.011],[0,0.042,0],.systemOrange)
        _=part(actor,[0.013,0.004,0.013],[0,0.044,0],.black)
        for side:Float in [-1,1] {
          _=part(actor,[0.005,0.016,0.006],[side*0.004,0.008,0],.black)
          _=part(actor,[0.004,0.018,0.005],[side*0.009,0.024,0],.systemPink)
        }
        actor.addChild(bag)
        _=part(bag,[0.014,0.012,0.006],[0.015,0.012,0],.systemPurple)
        _=part(bag,[0.015,0.003,0.007],[0.015,0.013,0],.white)
        actor.isEnabled = !progress.boarded
      }
    }
    if !reduced {
      for _ in 0..<9 { particles.append(part(a,[0.002,0.004,0.002],.zero,m==2 ? .systemPurple : .cyan)) }
    }
    coordinator.mount(a,in:view)
  }

  func tick(_ view:ARView,root:UIView,portal:RallyWorldPortal,district:RallyDistrict,
            coordinator:RallySceneCoordinator,car:Point,speed:Float,time:Double,
            sound:(String,Float,Float)->Void) {
    guard active else { return }

    let dt=min(0.1,max(0,time-(lastTime ?? time)))
    lastTime=time; clock+=dt
    let p=progress,m=p.mission
    intro(m)
    let title=m==0 ? "SIGNALQUELLEN   \(p.signals) / 3" : m==1 ?
      (p.boarded ? (target==nil ? "Erkunde einen weiteren Raum." : "FAHRGAST ABLIEFERN") : "FAHRGAST ABHOLEN") :
      (p.open ? "FAHRE DURCH DAS PORTAL" : "PORTALENERGIE   \(p.gates*20) %")
    hud.update(root,dt,RallyStoryProgress.titles[m]+"\n"+title)
    let atlas=portal.atlas
    if pulseUntil>clock {
      gate.update(time:clock)
      let f=Float(1-(pulseUntil-clock)/0.55)
      for (i,spark) in particles.enumerated() {
        let angle=Float(i)*0.698+f*3
        let r:Float=0.021+f*Float(p.gates)*0.012
        spark.setPosition(car+Point(sin(angle)*r,0.008+f*0.04,cos(angle)*r),relativeTo:nil)
      }
      return
    }
    if pulseUntil>0 { clear(coordinator); pulseUntil=0 }
    if p.open {
      if portal.position==nil && clock>=hintAfter { scanHint(); hintAfter=clock+10 }
      guide=portal.position.map { atlas.guide(to:$0,from:car) }
      return
    }
    if animation>clock {
      let f=Float(1-(animation-clock)/1.6)
      if introduced==1 && !p.boarded { focus.scale.x=max(0.01,sin(Float.pi*f)) }
      return
    }
    if animation>0 { clear(coordinator); animation=0 }
    if taxi { explore+=dt }
    if clock>=next {
      next=clock+0.7
      if let q=target, !atlas.connected(q) || !district.map.covers(q,radius:0.045) || district.wallCell(RallyCell(q)) {
        invalidSamples += 1
        if invalidSamples < 4 { return }
        clear(coordinator)
      } else { invalidSamples = 0 }
      if target==nil {
        var q:Point?
        if taxi { q=atlas.target }
        if q==nil && p.mayPlaceLocal(after:explore) {
          q=atlas.storyPoint(district,from:car,excluding:m==1 ? [] : visited,passenger:m==1 && !p.boarded,gate:m==2,taxi:taxi)
          if q==nil && m==2 {
            q=atlas.storyPoint(district,from:car,excluding:[],passenger:false,gate:true)
          }
        }
        if let q { place(q,car:car,view:view,coordinator:coordinator) }
        else if clock>=hintAfter && p.mayPlaceLocal(after:explore) { scanHint(); hintAfter=clock+10 }
      }
      if let q=target {
        let relative=view.cameraTransform.matrix.inverse * SIMD4<Float>(q,1)
        sound(m==2 ? "chain" : "pulse",min(0.6,0.04/max(0.08,simd_distance(q,car)))+Float(p.gates)*0.05,
              max(-1,min(1,relative.x*2)))
      }
    }
    guard invalidSamples == 0 else { return }
    guard let q=target else { guide=taxi ? atlas.waypoint : nil; return }
    let distance=simd_distance(q,car)
    guide=atlas.guide(to:q,from:car)
    let t=Float(clock)
    focus.scale=Point(repeating:1+sin(t*5)*0.08)
    gate.update(time:clock)
    for (i,e) in particles.enumerated() {
      let a=t*3+Float(i)*2.4, radius:Float=m==2 ? 0.086 : 0.026
      e.position=[cos(a)*radius,abs(sin(a))*radius,0.007*sin(3*a)]
      e.scale=Point(repeating:1+Float(p.gates)*0.45)
    }
    if taxi && distance<0.24 && !near { near=true; hud.say("Der Schlüssel ist in diesem Koffer.",1,3) }
    let old=previous; previous=car

    if m==0 && distance<0.065 {
      visited.append(q); RallyRecords.shared.advanceStory(.signal)
      if p.signals==2 {
        hud.say("Das ist kein normales Signal. Da ist etwas auf der anderen Seite.")
        hud.say("MISSION COMPLETE\n+2.000 PUNKTE",0,3)
        focus.removeFromParent(); actor.removeFromParent()
        focus=RallyStoryArt.skyline(); anchor?.addChild(focus); focus.position.y=0.06
        animation=clock+1.6
      } else { clear(coordinator) }
    } else if m==1 {
      let stopped=RallyMissionDirector.taxiStopped(distance:distance,speed:speed,driving:true,eligible:!p.boarded || taxi)
      hold=stopped ? hold+dt : 0
      guard hold>=0.65 else { return }
      hold=0
      actor.isEnabled=true
      let local=car-q
      if p.boarded {
        actor.position=local
        actor.move(to:Transform(translation:[0.046,0,0]),relativeTo:anchor,duration:0.85)
        bag.setParent(anchor,preservingWorldTransform:true)
        bag.move(to:Transform(scale:Point(repeating:0.02),rotation:simd_quatf(angle:Float.pi,axis:[0,1,0]),translation:local+[0,0.06,0]),relativeTo:anchor,duration:1.55)
        RallyRecords.shared.advanceStory(.delivery)
        hud.say("PORTALSCHLÜSSEL ERHALTEN\nMISSION COMPLETE  +3.000 PUNKTE",2,4)
      } else {
        actor.move(to:Transform(scale:Point(repeating:0.04),rotation:simd_quatf(angle:0,axis:[0,1,0]),translation:local),relativeTo:anchor,duration:1)
        RallyRecords.shared.advanceStory(.pickup); passengerLines()
      }
      animation=clock+1.6
    } else if m==2,let old,simd_distance(old,car)<0.12,let course,
              course.crossed(0,from:old,to:car) || course.crossed(0,from:car,to:old) {
      visited.append(q)
      gate.celebrate(at:clock)
      RallyRecords.shared.advanceStory(.gate)
      if p.gates==4 { hintAfter=clock+4; hud.say("PORTALENERGIE 100 %\n+5.000 PUNKTE",2,2) }
      pulseUntil=clock+0.55; guide=nil
    } else { return }
    UIImpactFeedbackGenerator(style:.medium).impactOccurred(intensity:CGFloat(0.55+Double(p.gates)*0.1))
    sound("best",0.7,0)
    let flash=UIView(frame:root.bounds)
    flash.backgroundColor=m==2 ? .systemPurple : .systemMint
    flash.alpha=0.19+CGFloat(p.gates)*0.04; flash.isUserInteractionEnabled=false
    root.addSubview(flash)
    UIView.animate(withDuration:0.32,animations:{ flash.alpha=0 }) { _ in flash.removeFromSuperview() }
  }
}

/// A single landmark per free-drive session. Its anchor never survives a rescan.
@MainActor final class RallyPhoneBooth {
  private var anchor: AnchorEntity?
  private var beacon: Entity?
  private var nextCheck = 0.0
  private(set) var point: SIMD3<Float>?
  let answer = UIButton(type:.system)
  private(set) var presenting = false

  init() {
    answer.isHidden = true
    answer.setTitle("  ☎  STORY  ",for:.normal)
    answer.titleLabel?.font = ComicControls.lettering(18)
    answer.backgroundColor = ComicControls.ink
    answer.tintColor = ComicControls.lemon
    ComicControls.outline(answer,radius:14,edge:ComicControls.mint)
    answer.accessibilityLabel = "Telefonzelle – Story öffnen"
  }

  func clear(_ coordinator:RallySceneCoordinator) {
    coordinator.remove(anchor)
    anchor=nil; beacon=nil; point=nil; nextCheck=0
    answer.isHidden=true
  }

  func show(in root:UIView, completion:@escaping (Bool)->Void) {
    guard !presenting, !answer.isHidden else { return }
    presenting=true
    answer.isHidden=true
    RallyStoryChapter.show(in:root) { [weak self] play in
      self?.presenting=false
      completion(play)
    }
  }

  func update(_ view:ARView, district:RallyDistrict, portal:RallyWorldPortal,
              coordinator:RallySceneCoordinator, player:SIMD3<Float>, now:Double) {
    if now>=nextCheck {
      nextCheck=now+1
      if let p=point, !portal.atlas.connected(p) || !district.map.covers(p,radius:0.04) || district.wallCell(RallyCell(p)) {
        clear(coordinator)
      }
      if point==nil, let p=portal.atlas.booth(district,from:player,portal:portal.position) {
        let a=AnchorEntity(world:p)
        a.orientation=simd_quatf(angle:atan2(player.x-p.x,player.z-p.z),axis:[0,1,0])
        let part=RallyStoryArt.piece
        let red=UIColor.systemPink
        _=part(a,[0.043,0.004,0.04],[0,0.002,0],ComicControls.ink)
        _=part(a,[0.038,0.071,0.003],[0,0.038,-0.017],.systemIndigo)
        for side:Float in [-1,1] {
          for z:Float in [-0.017,0.017] {
            _=part(a,[0.004,0.071,0.004],[side*0.018,0.038,z],red)
          }
          for y:Float in [0.016,0.034,0.052] {
            _=part(a,[0.003,0.002,0.034],[side*0.018,y,0],ComicControls.mint)
          }
        }
        _=part(a,[0.046,0.009,0.044],[0,0.076,0],red)
        _=part(a,[0.027,0.032,0.012],[0,0.04,-0.01],ComicControls.ink)
        _=part(a,[0.005,0.024,0.006],[-0.009,0.04,0],ComicControls.lemon)
        for y:Float in [0.029,0.051] {
          _=part(a,[0.009,0.006,0.008],[-0.007,y,0],ComicControls.lemon)
        }
        for i in 0..<9 {
          _=part(a,[0.002,0.002,0.002],[0.001+Float(i%3)*0.004,0.034+Float(i/3)*0.004,-0.003],.white)
        }
        let sign=Entity()
        let mesh=MeshResource.generateText("STORY",extrusionDepth:0.01,font:.systemFont(ofSize:1,weight:.black))
        let text=ModelEntity(mesh:mesh,materials:[UnlitMaterial(color:ComicControls.lemon)])
        text.position = -text.visualBounds(relativeTo:text).center
        sign.addChild(text)
        sign.scale=SIMD3(repeating:0.019)
        a.addChild(sign)
        coordinator.mount(a,in:view)
        anchor=a; point=p; beacon=sign
        portal.message("  ☎ STORY · Zur Telefonzelle  ")
      }
    }
    guard let p=point else { return }
    beacon?.position.y=0.105+0.004*sin(Float(now.truncatingRemainder(dividingBy:20))*3)
    let eye=view.cameraTransform.translation
    beacon?.setOrientation(simd_quatf(angle:atan2(eye.x-p.x,eye.z-p.z),axis:[0,1,0]),relativeTo:nil)
    answer.isHidden = simd_distance(player,p)>0.135
  }
}
