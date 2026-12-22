import UIKit
import AVFoundation
import simd

@MainActor final class RallyWantedHUD: UIView {
  private let stars=(0..<5).map { _ in UIImageView(image:UIImage(systemName:"star.fill")) }
  private let caption=UILabel(),progress=UIView()
  private let gold=UIColor(red:1,green:0.78,blue:0.22,alpha:1)
  private var lastLevel=0
  private var pulse=false
  private var announced = -1.0
  private var note=""
  private var activeUntil=0.0
  private let shade=UIView()
  let audio=PoliceAudio()

  init(root:UIView,speed:UIView) {
    super.init(frame:.zero)
    shade.frame=root.bounds
    shade.autoresizingMask=[.flexibleWidth,.flexibleHeight]
    shade.backgroundColor = .black
    shade.isUserInteractionEnabled=false
    shade.alpha=0
    root.addSubview(shade)
    root.addSubview(self)
    isUserInteractionEnabled=false
    translatesAutoresizingMaskIntoConstraints=false
    NSLayoutConstraint.activate([
      trailingAnchor.constraint(equalTo:speed.trailingAnchor),
      topAnchor.constraint(equalTo:speed.bottomAnchor,constant:4),
      widthAnchor.constraint(equalToConstant:138),heightAnchor.constraint(equalToConstant:46)
    ])
    backgroundColor=UIColor(white:0.024,alpha:0.78)
    layer.cornerRadius=10;layer.shadowOpacity=0.35;layer.shadowRadius=5
    for (i,star) in stars.enumerated() {
      star.frame=CGRect(x:CGFloat(9+i*25),y:3,width:21,height:20)
      star.contentMode = .scaleAspectFit
      addSubview(star)
    }
    caption.frame=CGRect(x:4,y:23,width:130,height:17)
    caption.textAlignment = .center
    caption.font = .systemFont(ofSize:12,weight:.heavy)
    caption.textColor = .white
    caption.adjustsFontSizeToFitWidth=true
    caption.minimumScaleFactor=0.65
    addSubview(caption);addSubview(progress)
    isHidden=true
  }
  required init?(coder:NSCoder) { return nil }

  func reset() {
    isHidden=true;lastLevel=0;announced = -1;activeUntil=0
    audio.silence()
  }
  func update(_ director:RallyPoliceDirector,listener:PolicePoint,right:PolicePoint,
              now:Double,playing:Bool,bonus:(String,Int)?) {
    let w=director.wanted,level=director.stars
    guard playing && !w.paused else { isHidden=true;audio.silence();return }
    let caught=w.phase==Int32(RRBusted),escaped=w.phase==Int32(RREscaped)
    let search=w.phase==Int32(RRSearch) || w.phase==Int32(RRInvestigate) && w.witnessed
    if let bonus { note=bonus.0+" +"+String(bonus.1);activeUntil=now+1.6 }
    if level>lastLevel {
      audio.cue(lastLevel==0 ? "radio" : "chain")
      if !UIAccessibility.isReduceMotionEnabled {
        transform=CGAffineTransform(scaleX:1.16,y:1.16)
        UIView.animate(withDuration:0.2) { self.transform = .identity }
      }
    }
    if (caught || escaped) && announced != w.until {
      announced=w.until
      audio.cue(caught ? "crunch" : "best")
      if caught {
        shade.alpha=0.58
        UIView.animate(withDuration:0.78) { self.shade.alpha=0 }
      }
    }
    lastLevel=level
    isHidden=level==0 && !caught && !escaped && now>=activeUntil
    let blink=search && !UIAccessibility.isReduceMotionEnabled
    for (i,s) in stars.enumerated() {
      s.tintColor=i<level ? gold : UIColor(white:1,alpha:0.25)
      s.isHidden=level==0
      if blink != pulse {
        if blink {
          UIView.animate(withDuration:0.52,delay:0,options:[.repeat,.autoreverse,.allowUserInteraction]) { s.alpha=0.45 }
        } else { s.layer.removeAllAnimations();s.alpha=1 }
      }
    }
    pulse=blink
    caption.frame.origin.y=level==0 ? 14 : 23
    if caught { caption.text="GESTELLT!" }
    else if escaped && note=="KNAPP ENTKOMMEN +150" && now<activeUntil { caption.text=note }
    else if escaped { caption.text=w.reward>0 ? "ENTKOMMEN! +"+String(w.reward) : "ENTKOMMEN!" }
    else if w.stop>0 { caption.text="ANHALTUNG" }
    else if now<activeUntil { caption.text=note }
    else if search { caption.text=w.phase==Int32(RRSearch) ? "POLIZEI SUCHT" : "SICHTKONTAKT VERLOREN" }
    else { caption.text=w.witnessed ? "VERFOLGUNG" : "FAHNDUNG" }
    let fraction=w.stop>0 ? w.stop/3 : search ? rrSearchProgress(w) : 0
    progress.backgroundColor=w.stop>0 ? .systemPink : .systemTeal
    progress.frame=CGRect(x:8,y:41,width:122*CGFloat(min(1,fraction)),height:2)
    if level>0 { audio.update(director,listener,right,search) }
    else { audio.silence() }
  }
}

@MainActor final class PoliceAudio {
  private var players=[String:AVAudioPlayer]()
  private var looping=Set<String>()
  private var stopping=[String:Double]()
  private func sound(_ key:String)->AVAudioPlayer? {
    if let p=players[key] { return p }
    let p:AVAudioPlayer?
    if key=="rotor" || key=="radio" {
      p=try? AVAudioPlayer(data:Self.signal(key=="rotor"))
    } else {
      let file=key.hasPrefix("car") ? "siren" : key
      guard let url=Bundle.main.url(forResource:file,withExtension:"wav",subdirectory:"RallyAssets") else { return nil }
      p=try? AVAudioPlayer(contentsOf:url)
    }
    p?.enableRate=true
    players[key]=p
    return p
  }
  private static func signal(_ rotor:Bool)->Data {
    let n=rotor ? 11025 : 4300
    var d=Data()
    func word(_ x:Int,_ size:Int) {
      for i in 0..<size { d.append(UInt8(truncatingIfNeeded:x >> (i*8))) }
    }
    d.append(contentsOf:"RIFF".utf8);word(36+n*2,4)
    d.append(contentsOf:"WAVEfmt ".utf8);word(16,4);word(1,2);word(1,2)
    word(11025,4);word(22050,4);word(2,2);word(16,2)
    d.append(contentsOf:"data".utf8);word(n*2,4)
    var seed:UInt32=41
    for i in 0..<n {
      seed=1664525 &* seed &+ 1013904223
      let noise=Double(seed)/Double(UInt32.max)-0.5
      let a=Double(i)*2*Double.pi/11025
      let blade=(sin(a*89)+0.4*sin(a*173)+noise*0.35)*(0.55+0.45*sin(a*19))
      let radio=(noise+sin(a*(i<2100 ? 970 : 1380))*0.55)*sin(Double(i)*Double.pi/Double(n))
      word(Int(11500*(rotor ? blade : radio)),2)
    }
    return d
  }
  func cue(_ name:String) {
    guard let p=sound(name) else { return }
    p.currentTime=0;p.volume=0.34;p.play()
  }
  func silence() {
    for name in looping { fade(name) }
    looping.removeAll()
    finishFades()
  }
  private func fade(_ name:String) {
    players[name]?.setVolume(0,fadeDuration:0.3)
    players[name]?.numberOfLoops=0
    stopping[name]=CACurrentMediaTime()+0.32
  }
  private func finishFades() {
    guard !stopping.isEmpty else { return }
    for (name,end) in stopping where CACurrentMediaTime()>=end {
      players[name]?.stop()
      stopping[name]=nil
    }
  }
  func update(_ d:RallyPoliceDirector,_ listener:PolicePoint,_ right:PolicePoint,_ search:Bool) {
    finishFades()
    var used=Set<String>()
    func spatial(_ name:String,_ source:PolicePoint,_ rate:Float) {
      let v=source-listener,r=simd_length(v)
      guard r.isFinite,r<1.6,let p=sound(name) else { return }
      used.insert(name)
      stopping[name]=nil
      p.numberOfLoops = -1
      p.pan=min(1,max(-1,simd_dot(v,right)/max(0.01,r)))
      if !p.isPlaying { p.numberOfLoops = -1;p.rate=rate;p.volume=0;p.play() }
      p.setVolume((search ? 0.13 : 0.3)/(1+5*r*r),fadeDuration:0.12)
    }
    let active=d.units.filter { $0.car.damage.health>0 }.sorted {
      simd_distance($0.car.position,listener)<simd_distance($1.car.position,listener)
    }
    for (index,u) in active.prefix(d.reduced ? 1 : 2).enumerated() {
      spatial("car"+String(index),u.car.position,index==0 ? 0.92 : 1.16)
    }
    if let air=d.aircraft,air.active { spatial("rotor",air.position,1) }
    for name in looping.subtracting(used) { fade(name) }
    looping=used
  }
}
