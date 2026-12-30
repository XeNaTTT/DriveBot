import ARKit
import RealityKit
import UIKit

struct RallyScanCoverage {
  private var previous: SIMD3<Float>?
  private(set) var stableSamples = 0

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

/// Display the actual extent of each detected surface, clipped to its boundary.
/// Only projected strokes survive this frame. No camera images or mesh buffers are held.
@preconcurrency @MainActor
final class RallyScanGuide: UIView {
  private var coverage = RallyScanCoverage()
  private let net = CAShapeLayer()
  private let crosshair = UIImageView(image:UIImage(systemName:"scope"))
  private let bar = UIProgressView(progressViewStyle:.bar)
  private(set) var hint = "Boden scannen"

  init() {
    super.init(frame:.zero)
    translatesAutoresizingMaskIntoConstraints = false
    isUserInteractionEnabled = false
    clipsToBounds = true
    net.strokeColor = ComicControls.mint.withAlphaComponent(0.73).cgColor
    net.fillColor = nil
    net.lineWidth = 1.3
    layer.addSublayer(net)
    addSubview(crosshair)
    bar.trackTintColor = ComicControls.ink
    bar.progressTintColor = ComicControls.mint
    bar.accessibilityLabel = "Fläche zum Platzieren"
    bar.layer.cornerRadius = 1
    bar.clipsToBounds = true
    addSubview(bar)
    reset()
  }
  required init?(coder: NSCoder) { fatalError() }

  override func layoutSubviews() {
    super.layoutSubviews()
    net.frame = bounds
    crosshair.frame = CGRect(x:bounds.midX-15,y:bounds.midY-15,width:30,height:30)
    bar.bounds = CGRect(x:0,y:0,width:250,height:2)
    bar.center = CGPoint(x:bounds.midX,y:bounds.midY+76)
    // UIProgressView uses its intrinsic height.
    bar.transform = CGAffineTransform(scaleX:1,y:4)
  }

  func reset() { resetPlacement() }
  func resetPlacement() {
    isHidden = true
    net.path = nil
    coverage = RallyScanCoverage()
    bar.progress = 0
    hint = "Boden scannen"
  }

  private func grid(_ frame: ARFrame, _ view: ARView) {
    let path = CGMutablePath()
    let camera = frame.camera.transform.columns.3
    let back = frame.camera.transform.columns.2
    var segments = 0
    for case let plane as ARPlaneAnchor in frame.anchors {
      let transform = plane.transform
      let center = transform * SIMD4<Float>(plane.center,1)
      guard simd_distance(center,camera)<6, segments<420 else { continue }
      let boundary = plane.geometry.boundaryVertices
      guard boundary.count>=3, boundary.count<=256 else { continue }
      for axis in 0...1 {
        let u = axis*2, v = 2-u
        let first = plane.center[u] - plane.extent[u]*0.5
        let step = max(0.12,plane.extent[u]/36)
        for t in stride(from:first,through:first+plane.extent[u],by:step) {
          if segments>=420 { break }
          var cuts = [Float]()
          var a = boundary[boundary.count-1]
          for b in boundary {
            if (a[u] <= t) != (b[u] <= t) {
              cuts.append(a[v]+(b[v]-a[v])*(t-a[u])/(b[u]-a[u]))
            }
            a = b
          }
          cuts.sort()
          func world(_ k:Float) -> SIMD4<Float> {
            var local = SIMD4<Float>(0,0,0,1)
            local[u] = t
            local[v] = k
            return transform * local
          }
          for i in stride(from:1,to:cuts.count,by:2) {
            if segments >= 420 { break }
            // A floor can extend behind the camera. Clip before projecting.
            var p = world(cuts[i-1]), q = world(cuts[i])
            let d = simd_dot(camera-p,back), e = simd_dot(camera-q,back)
            let near: Float = 0.05
            guard max(d,e) > near else { continue }
            if d < near { p += (q-p)*((near-d)/(e-d)) }
            if e < near { q += (p-q)*((near-e)/(d-e)) }
            guard let start = view.project([p.x,p.y,p.z]),
                  let end = view.project([q.x,q.y,q.z]) else { continue }
            path.move(to:start)
            path.addLine(to:end)
            segments += 1
          }
        }
      }
    }
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    net.path = path
    CATransaction.commit()
  }

  func sample(_ view:ARView, free:(SIMD3<Float>)->Bool) -> (SIMD3<Float>,ARPlaneAnchor)? {
    isHidden = false
    crosshair.tintColor = ComicControls.lemon
    guard let frame = view.session.currentFrame, case .normal = frame.camera.trackingState else {
      resetPlacement()
      return nil
    }
    grid(frame,view)
    func hit(_ point:CGPoint) -> (SIMD3<Float>,ARPlaneAnchor)? {
      guard let result = view.raycast(from:point,allowing:.existingPlaneGeometry,alignment:.horizontal).first,
            let plane = result.anchor as? ARPlaneAnchor, plane.classification.isRallyFloor() else { return nil }
      let p = result.worldTransform.columns.3
      guard p.x.isFinite,p.y.isFinite,p.z.isFinite else { return nil }
      return ([p.x,p.y,p.z],plane)
    }
    let middle = CGPoint(x:view.bounds.midX,y:view.bounds.midY)
    guard let (p,plane) = hit(middle) else {
      coverage = RallyScanCoverage()
      bar.progress = 0
      hint = "Boden scannen"
      return nil
    }
    var mask:UInt8 = 0
    for i in 0..<8 {
      let angle = CGFloat(i) * .pi / 4
      let edge = CGPoint(x:middle.x+cos(angle)*66,y:middle.y+sin(angle)*66)
      if let (q,surface) = hit(edge), surface.identifier == plane.identifier,
         abs(p.y-q.y)<0.025 { mask |= 1 << i }
    }
    let span = min(plane.extent.x,plane.extent.z)
    let clear = free(p)
    let ready = coverage.sample(center:span>0.3 && clear ? p : nil,mask:mask)
    bar.setProgress(coverage.progress(span:span,mask:mask),animated:true)
    crosshair.tintColor = ready ? ComicControls.mint : ComicControls.lemon
    hint = ready ? "Bereit · Zum Platzieren tippen" : clear ? "Boden scannen" : "Freie Fläche wählen"
    return ready ? (p,plane) : nil
  }
}

extension RallyScanCoverage {
  func progress(span:Float,mask:UInt8) -> Float {
    let size = min(1,max(0,span/0.30))
    let covered = min(1,Float(mask.nonzeroBitCount)/6)
    return 0.35*size + 0.35*covered + 0.10*Float(stableSamples)
  }
}
