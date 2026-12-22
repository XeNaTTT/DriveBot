import UIKit

/// Passive overlay. Layout follows the game's HUD cadence, numbers use its display link.
@MainActor final class RallyStuntHUD: UIView {
  private let heading = UILabel(), points = UILabel(), multiplier = UILabel(), detail = UILabel()
  private let bar = UIView()
  private let mint = UIColor(red:0.19,green:1,blue:0.86,alpha:1)
  private let pink = UIColor(red:1,green:0.26,blue:0.62,alpha:1)
  private let gold = UIColor(red:1,green:0.82,blue:0.31,alpha:1)
  private var lastDetail = 0.0
  private var last = "", preview = "", bonus = "", notice = ""
  private var expires = 0.0, recordUntil = 0.0, started = 0.0
  private var prior = 0, target = 0, shown = -1
  private var remaining: CGFloat = 0
  private var compact = false
  var presenting: Bool { visible }
  private var visible = false
  private var cueAfter = 0.0
  private let haptic = UIImpactFeedbackGenerator(style:.light)

  init() {
    super.init(frame:.zero)
    isUserInteractionEnabled = false
    isHidden = true
    layer.cornerRadius = 13
    backgroundColor = UIColor(red:0.045,green:0.038,blue:0.095,alpha:0.83)
    layer.shadowOpacity = 0.4
    layer.shadowRadius = 5
    layer.shadowOffset = CGSize(width:0,height:2)
    for label in [heading,points,multiplier,detail] {
      label.textColor = .white
      label.textAlignment = .center
      label.adjustsFontSizeToFitWidth = true
      label.minimumScaleFactor = 0.56
      addSubview(label)
    }
    detail.font = .systemFont(ofSize:13,weight:.bold)
    points.font = .monospacedDigitSystemFont(ofSize:17,weight:.heavy)
    multiplier.font = .systemFont(ofSize:20,weight:.black)
    multiplier.textColor = mint
    bar.backgroundColor = pink
    bar.layer.cornerRadius = 1.5
    addSubview(bar)
  }
  required init?(coder:NSCoder) { return nil }

  func clear() {
    visible = false
    isHidden = true
    expires = 0
    recordUntil = 0
    last = ""; preview = ""; bonus = ""; notice = ""
    target = 0; shown = -1
    layer.removeAllAnimations()
  }

  func accept(_ f: RallyStuntFrame, notice record: RallyRecordNotice?, time: Double,
              play: (String) -> Void) {
    guard !f.events.isEmpty || f.active != nil || f.chain > 0 || record != nil else { return }
    let event = f.events.max { $0.points < $1.points }
    let crash = f.events.contains { $0.kind=="crash" }
    let bank = f.events.first { $0.kind=="bank" }
    if crash {
      last = "CRASH!"; bonus = "COMBO VERLOREN"; recordUntil = 0
    } else if let bank {
      last = "COMBO GESICHERT"; bonus = "\(Int(bank.value)) STUNTS"
    } else if let event {
      last = RallyTrick.title(event.kind,event.value)
      let metric = ["long","high","two","drift","air","big","mega","fast"].contains(event.kind)
      bonus = (metric ? RallyTrick.format(event.kind,Double(event.value))+"   " : "") + "+\(event.points)"
      if f.events.count > 1 { bonus += "   ·   +\(f.events.count-1) TRICKS" }
    }
    if let record {
      notice = "NEUER REKORD  ·  "+RallyTrick.title(record.key)+"  "+RallyTrick.format(record.key,record.value)
      if let old = record.previous { notice += "   +"+RallyTrick.format(record.key,record.value-old) }
      if record.count > 1 { notice += "   +\(record.count-1) PB" }
      recordUntil = time+2
    }
    if f.active == nil { preview = "" }
    else if time >= lastDetail, let key = f.active {
      lastDetail = time + 0.09
      preview = RallyTrick.title(key)+"  "+RallyTrick.format(key,Double(f.progress))
    }
    remaining = CGFloat(f.remaining)
    let next = bank?.points ?? f.total
    if next != target {
      prior = target > next ? 0 : max(shown,0)
      target = next; started = time
    }
    if event != nil {
      let factor = bank == nil ? f.factor : f.bankedFactor
      multiplier.text = crash ? "" : RallyTrick.format("factor",Double(factor))
    }
    expires = max(recordUntil,time+(crash || bank != nil ? 1.45 : 0.35))
    if !visible {
      layer.removeAllAnimations()
      alpha = 1
      visible = true
    }
    guard event != nil || record != nil else { return }
    layer.removeAllAnimations()
    alpha = 1
    if !UIAccessibility.isReduceMotionEnabled {
      heading.transform = CGAffineTransform(scaleX:1.09,y:1.09)
      multiplier.transform = CGAffineTransform(scaleX:1.22,y:1.22)
      UIView.animate(withDuration:0.19,delay:0,options:[.beginFromCurrentState,.allowUserInteraction]) {
        self.heading.transform = .identity
        self.multiplier.transform = .identity
      }
    }
    if record != nil {
      layer.shadowColor = gold.cgColor
      let shine = CABasicAnimation(keyPath:"shadowOpacity")
      shine.fromValue = 1; shine.toValue = 0.4; shine.duration = 0.48
      layer.add(shine,forKey:"record")
    } else { layer.shadowColor = UIColor.black.cgColor }
    guard !crash, time >= cueAfter else { return }
    cueAfter = time+0.22
    play(record != nil ? "best" : bank != nil ? "bank" : f.chain>1 ? "chain" : "trick")
    haptic.impactOccurred(intensity:record != nil ? 0.85 : bank != nil ? 0.65 : f.chain>1 ? 0.48 : 0.28)
  }

  func count(at time:Double) {
    guard visible else { return }
    if time >= expires {
      visible = false
      UIView.animate(withDuration:0.18,animations:{ self.alpha = 0 }) { _ in
        if !self.visible { self.clear() }
      }
      return
    }
    let value = prior + Int(Double(target-prior)*min(1,max(0,(time-started)/0.22)))
    if shown != value {
      shown = value
      points.text = target > 0 ? RallyTrick.format("single",Double(value)) : ""
    }
  }

  func place(in root:UIView, time:Double, race:Bool, avoiding:[CGRect]) {
    guard visible else { return }
    let safe = root.bounds.inset(by:root.safeAreaInsets)
    let w: CGFloat = min(race ? 244 : 292,safe.width*0.52)
    let h:CGFloat = race ? 63 : 77
    let y = safe.minY + (race ? 69 : 8)
    let candidates = [0.0,-0.23,0.23].map { dx in
      CGRect(x:safe.midX+CGFloat(dx)*safe.width-w/2,y:y,width:w,height:h)
    }
    guard let rect = candidates.first(where:{ r in
      safe.contains(r) && !avoiding.contains(where:{ r.intersects($0) })
    }) else { isHidden = true; return }
    isHidden = false
    if frame != rect || compact != race {
      frame = rect; compact = race
      let font = UIFont.systemFont(ofSize:race ? 16 : 21,weight:.black)
      heading.font = UIFont(descriptor:font.fontDescriptor.withSymbolicTraits([.traitItalic,.traitBold]) ?? font.fontDescriptor,size:font.pointSize)
      heading.frame = CGRect(x:9,y:2,width:w-18,height:race ? 19 : 27)
      detail.frame = CGRect(x:6,y:race ? 19 : 29,width:w-12,height:race ? 14 : 18)
      points.frame = CGRect(x:12,y:h-29,width:w-84,height:24)
      multiplier.frame = CGRect(x:w-74,y:h-30,width:64,height:25)
    }
    let golden = recordUntil>time
    heading.text = !preview.isEmpty ? preview : last.isEmpty ? "NEUER REKORD" : last
    detail.text = golden ? notice : bonus
    detail.textColor = golden ? gold : last=="CRASH!" ? pink : .systemOrange
    let next = CGRect(x:12,y:h-5,width:(w-24)*remaining,height:3)
    if next.width < bar.frame.width && next.width > 0 && !UIAccessibility.isReduceMotionEnabled {
      UIView.animate(withDuration:0.1,delay:0,options:[.beginFromCurrentState,.curveLinear]) {
        self.bar.frame = next
      }
    } else { bar.frame = next }
  }
}
