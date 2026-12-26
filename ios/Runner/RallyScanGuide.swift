import ARKit
import RealityKit
import UIKit

struct RallyScanCoverage {
  private var previous: SIMD3<Float>?
  private var stableSamples = 0

  mutating func sample(center: SIMD3<Float>?, mask: UInt8) -> Bool {
    guard let center, mask.nonzeroBitCount >= 6 else {
      previous = nil
      stableSamples = 0
      return false
    }
    if let previous, simd_distance(previous,center) < 0.045 {
      stableSamples = min(3,stableSamples+1)
    } else { stableSamples = 1 }
    previous = center
    return stableSamples >= 3
  }
}

/// A slow sweep from 35 degrees left to 35 degrees right. Only monotonic,
/// normally tracked samples at the current target contribute to its dwell.
struct RallyRoomSweep {
  enum Cue: Equatable {
    case raise, lower, left, right, steady, slower, mapping, floor

    var hint: String {
      switch self {
      case .raise: return "Kamera etwas anheben"
      case .lower: return "Kamera waagerecht halten"
      case .left: return "Langsam nach links schwenken"
      case .right: return "Langsam nach rechts schwenken"
      case .steady: return "Kurz ruhig halten"
      case .slower: return "Etwas langsamer schwenken"
      case .mapping: return "Raum erfassen · leicht bewegen"
      case .floor: return "Jetzt den Boden anvisieren"
      }
    }

    var symbol: Int {
      switch self {
      case .raise: return 6
      case .left: return 4
      case .right: return 0
      case .floor: return 2
      default: return 8
      }
    }
  }

  private var reference: Float?
  private var last: (yaw:Float,time:Double)?
  private var dwell = 0.0
  private(set) var sectors = 0
  var complete: Bool { sectors == 8 }
  var mask: UInt8 { UInt8((UInt16(1) << sectors) - 1) }

  mutating func pause() {
    last = nil
    dwell = 0
  }

  mutating func sample(time:Double, forward:SIMD3<Float>, mapped:Bool) -> Cue {
    guard !complete else { return .floor }
    guard time.isFinite, abs(simd_length(forward)-1) < 0.01 else { pause(); return .steady }
    if forward.y < -0.55 { pause(); return .raise }
    if forward.y > 0.45 { pause(); return .lower }
    let yaw = atan2(forward.x,-forward.z)
    if reference == nil { reference = yaw }
    let target = (reference ?? yaw) + Float(sectors*10-35) * .pi / 180
    let error = atan2(sin(target-yaw),cos(target-yaw))
    let previous = last
    last = (yaw,time)
    let dt = time - (previous?.time ?? time)
    guard dt > 0 && dt < 0.45 else {
      dwell = 0
      return abs(error) < 0.12 ? .steady : (error < 0 ? .left : .right)
    }
    let change = yaw - (previous?.yaw ?? yaw)
    if abs(atan2(sin(change),cos(change))) > Float(dt)*0.55 {
      dwell = 0
      return .slower
    }
    if abs(error) > 0.12 {
      dwell = 0
      return error < 0 ? .left : .right
    }
    guard mapped else { dwell = 0; return .mapping }
    dwell += min(dt,0.16)
    if dwell >= 0.60 {
      sectors += 1
      dwell = 0
      return complete ? .floor : .right
    }
    // Hold at the turnaround, then keep a continuous rightward cue.
    return sectors > 0 && error > -0.06 ? .right : .steady
  }
}

/// One screen-space ring. Only the current AR surface is sampled, with no frame retention.
@preconcurrency @MainActor
final class RallyScanGuide: UIView {
  private let symbol = UIImageView()
  private var coverage = RallyScanCoverage()
  private var sweep = RallyRoomSweep()
  var usesReconstruction = false
  private var segments: [CAShapeLayer] = []
  private var lastArrow = -1
  private(set) var hint = "Langsam durch den Raum schwenken"
  private let radius: CGFloat = 66

  init() {
    super.init(frame:CGRect(x:0,y:0,width:150,height:150))
    isUserInteractionEnabled = false
    isHidden = true
    translatesAutoresizingMaskIntoConstraints = false
    for i in 0..<8 {
      let angle = CGFloat(i) * .pi / 4
      let arc = CAShapeLayer()
      arc.path = UIBezierPath(arcCenter:CGPoint(x:75,y:75),radius:radius,
        startAngle:angle-0.34,endAngle:angle+0.34,clockwise:true).cgPath
      arc.fillColor = nil
      arc.strokeColor = UIColor.white.withAlphaComponent(0.55).cgColor
      let outline = CAShapeLayer()
      outline.path = arc.path
      outline.fillColor = nil
      outline.strokeColor = ComicControls.ink.cgColor
      outline.lineWidth = 13
      outline.lineCap = .round
      layer.addSublayer(outline)
      arc.lineWidth = 8
      arc.lineCap = .round
      arc.shadowOpacity = 0
      arc.shadowOffset = .zero
      arc.shadowRadius = 2
      layer.addSublayer(arc)
      segments.append(arc)
    }
    symbol.frame = CGRect(x:51,y:51,width:48,height:48)
    symbol.contentMode = .center
    symbol.backgroundColor = ComicControls.ink
    symbol.tintColor = .white
    ComicControls.outline(symbol,radius:24,edge:ComicControls.lemon)
    addSubview(symbol)
  }
  required init?(coder: NSCoder) { fatalError() }

  func reset() {
    sweep = RallyRoomSweep()
    resetPlacement()
  }

  func resetPlacement() {
    sweep.pause()
    isHidden = true
    coverage = RallyScanCoverage()
    lastArrow = -1
    symbol.layer.removeAllAnimations()
    hint = sweep.complete ? "Jetzt den Boden anvisieren" : "Langsam durch den Raum schwenken"
  }

  private func show(mask: UInt8, arrow: Int, ready: Bool, sector: Int? = nil) {
    isHidden = false
    CATransaction.begin()
    CATransaction.setAnimationDuration(UIAccessibility.isReduceMotionEnabled ? 0 : 0.18)
    for (i,arc) in segments.enumerated() {
      let highlight = sector ?? arrow
      let found = ready || (mask & (1 << i) != 0 && i != highlight)
      arc.strokeColor = (found ? ComicControls.mint : i == highlight ? ComicControls.lemon : UIColor.white.withAlphaComponent(0.55)).cgColor
    }
    CATransaction.commit()
    guard lastArrow != arrow else { return }
    lastArrow = arrow
    symbol.layer.removeAllAnimations()
    let icons = ["arrow.right","arrow.down.right","arrow.down","arrow.down.left",
                 "arrow.left","arrow.up.left","arrow.up","arrow.up.right","scope","checkmark"]
    symbol.image = UIImage(systemName:icons[arrow],withConfiguration:UIImage.SymbolConfiguration(pointSize:23,weight:.black))
    symbol.layer.borderColor = (ready ? ComicControls.mint : ComicControls.lemon).cgColor
    symbol.tintColor = ready ? ComicControls.mint : ComicControls.lemon
    if arrow < 8 && !UIAccessibility.isReduceMotionEnabled {
      let pulse = CABasicAnimation(keyPath:"transform.scale")
      pulse.fromValue = 0.93
      pulse.toValue = 1.12
      pulse.duration = 0.48
      pulse.autoreverses = true
      pulse.repeatCount = .infinity
      symbol.layer.add(pulse,forKey:"guide")
    }
  }

  // Test current mesh metadata in the direction of view. Never read or keep
  // ARKit vertex buffers, camera images, anchors or frames between samples.
  private func hasRoomData(_ frame: ARFrame, forward: SIMD3<Float>) -> Bool {
    let c = frame.camera.transform.columns.3
    let camera = SIMD3<Float>(c.x,c.y,c.z)
    func visible(_ center: SIMD4<Float>) -> Bool {
      let v = SIMD3<Float>(center.x,center.y,center.z) - camera
      let length = simd_length(v)
      return length > 0.05 && length < 7 && simd_dot(v,forward) > length*0.52
    }
    if usesReconstruction {
      for case let mesh as ARMeshAnchor in frame.anchors {
        if visible(mesh.transform.columns.3), mesh.geometry.faces.count > 0 { return true }
      }
      return false
    }
    for case let plane as ARPlaneAnchor in frame.anchors {
      let center = plane.transform * SIMD4<Float>(plane.center,1)
      if visible(center) && plane.extent.x * plane.extent.z > 0.04 { return true }
    }
    return frame.worldMappingStatus == .mapped || frame.worldMappingStatus == .extending
  }

  func sample(_ view: ARView, free: (SIMD3<Float>)->Bool) -> (SIMD3<Float>,ARPlaneAnchor)? {
    func hit(_ point: CGPoint) -> (SIMD3<Float>,ARPlaneAnchor)? {
      guard let result = view.raycast(from:point,allowing:.existingPlaneGeometry,alignment:.horizontal).first,
            let plane = result.anchor as? ARPlaneAnchor,
            plane.classification.isRallyFloor() else { return nil }
      let p = result.worldTransform.columns.3
      guard p.x.isFinite,p.y.isFinite,p.z.isFinite else { return nil }
      return ([p.x,p.y,p.z],plane)
    }
    let middle = CGPoint(x:view.bounds.midX,y:view.bounds.midY)
    func edge(_ i: Int) -> (SIMD3<Float>,ARPlaneAnchor)? {
      let angle = CGFloat(i) * .pi / 4
      return hit(CGPoint(x:middle.x+cos(angle)*radius,y:middle.y+sin(angle)*radius))
    }
    guard let frame = view.session.currentFrame, case .normal = frame.camera.trackingState else {
      coverage = RallyScanCoverage()
      sweep.pause()
      hint = "iPhone langsam bewegen"
      show(mask:sweep.complete ? 0 : sweep.mask,arrow:8,ready:false)
      return nil
    }
    if !sweep.complete {
      let z = frame.camera.transform.columns.2
      let forward = SIMD3<Float>(-z.x,-z.y,-z.z)
      let mapped = hasRoomData(frame,forward:forward)
      let cue = sweep.sample(time:frame.timestamp,forward:forward,mapped:mapped)
      hint = cue.hint
      show(mask:sweep.mask,arrow:cue.symbol,ready:false,sector:sweep.sectors)
      return nil
    }
    guard let (p,plane) = hit(middle) else {
      coverage = RallyScanCoverage()
      let direction = [2,1,3,0,4,7,5,6].first { edge($0) != nil }
      hint = direction == nil ? "Kamera auf den Boden richten" : "Boden in die Mitte bringen"
      show(mask:0,arrow:direction ?? 2,ready:false)
      return nil
    }
    var mask: UInt8 = 0
    for i in 0..<8 {
      if let (q,surface) = edge(i), surface.identifier == plane.identifier,
         abs(p.y-q.y)<0.025 { mask |= 1 << i }
    }
    let large = plane.extent.x > 0.3 && plane.extent.z > 0.3
    let clear = free(p)
    let ready = coverage.sample(center:large && clear ? p : nil,mask:mask)
    let missing = (0..<8).first { mask & (1 << $0) == 0 }
    let arrow: Int
    if ready { arrow = 9 }
    else if !clear { arrow = 0 }
    else if large && mask.nonzeroBitCount >= 6 { arrow = 8 }
    else { arrow = missing ?? 0 }
    if ready { hint = "Bereit · Zum Platzieren tippen" }
    else if !clear { hint = "Freie Stelle anvisieren" }
    else if arrow == 8 { hint = "Kurz ruhig halten" }
    else { hint = "Langsam in Pfeilrichtung schwenken" }
    show(mask:mask,arrow:arrow,ready:ready)
    return ready ? (p,plane) : nil
  }
}
