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

/// One screen-space ring. Only the current AR surface is sampled, with no frame retention.
@preconcurrency @MainActor
final class RallyScanGuide: UIView {
  private let symbol = UIImageView()
  private var coverage = RallyScanCoverage()
  private var segments: [CAShapeLayer] = []
  private var lastArrow = -1
  private(set) var hint = "Kamera langsam auf den Boden richten"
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
      arc.lineWidth = 6
      arc.lineCap = .round
      arc.shadowOpacity = 0.48
      arc.shadowOffset = .zero
      arc.shadowRadius = 2
      layer.addSublayer(arc)
      segments.append(arc)
    }
    symbol.frame = CGRect(x:51,y:51,width:48,height:48)
    symbol.contentMode = .center
    symbol.backgroundColor = UIColor.black.withAlphaComponent(0.68)
    symbol.tintColor = .white
    symbol.layer.cornerRadius = 24
    addSubview(symbol)
  }
  required init?(coder: NSCoder) { fatalError() }

  func reset() {
    isHidden = true
    coverage = RallyScanCoverage()
    lastArrow = -1
    symbol.layer.removeAllAnimations()
    hint = "Kamera langsam auf den Boden richten"
  }

  private func show(mask: UInt8, arrow: Int, ready: Bool) {
    isHidden = false
    CATransaction.begin()
    CATransaction.setAnimationDuration(UIAccessibility.isReduceMotionEnabled ? 0 : 0.18)
    for (i,arc) in segments.enumerated() {
      let found = ready || (mask & (1 << i) != 0 && i != arrow)
      arc.strokeColor = (found ? UIColor.systemMint : i == arrow ? .systemYellow : UIColor.white.withAlphaComponent(0.48)).cgColor
    }
    CATransaction.commit()
    guard lastArrow != arrow else { return }
    lastArrow = arrow
    symbol.layer.removeAllAnimations()
    let icons = ["arrow.right","arrow.down.right","arrow.down","arrow.down.left",
                 "arrow.left","arrow.up.left","arrow.up","arrow.up.right","scope","checkmark"]
    symbol.image = UIImage(systemName:icons[arrow],withConfiguration:UIImage.SymbolConfiguration(pointSize:22,weight:.bold))
    symbol.tintColor = ready ? .systemMint : .white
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

  func sample(_ view: ARView, free: (SIMD3<Float>)->Bool) -> (SIMD3<Float>,ARPlaneAnchor)? {
    func hit(_ point: CGPoint) -> (SIMD3<Float>,ARPlaneAnchor)? {
      guard let result = view.raycast(from:point,allowing:.existingPlaneGeometry,alignment:.horizontal).first,
            let plane = result.anchor as? ARPlaneAnchor,
            plane.classification != .ceiling, plane.classification != .seat else { return nil }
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
      hint = "iPhone langsam bewegen"
      show(mask:0,arrow:8,ready:false)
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
