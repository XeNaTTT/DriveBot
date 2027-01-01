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

/// ARKit owns reconstruction. The overlay contains only placement feedback.
@preconcurrency @MainActor
final class RallyScanGuide: UIView {
  private var coverage = RallyScanCoverage()
  private let crosshair = UIImageView(image:UIImage(systemName:"scope"))
  private let bar = UIProgressView(progressViewStyle:.bar)
  private(set) var hint = "Boden scannen"

  init() {
    super.init(frame:.zero)
    translatesAutoresizingMaskIntoConstraints = false
    isUserInteractionEnabled = false
    clipsToBounds = true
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
    crosshair.frame = CGRect(x:bounds.midX-15,y:bounds.midY-15,width:30,height:30)
    bar.bounds = CGRect(x:0,y:0,width:250,height:2)
    bar.center = CGPoint(x:bounds.midX,y:bounds.midY+76)
    // UIProgressView uses its intrinsic height.
    bar.transform = CGAffineTransform(scaleX:1,y:4)
  }

  func reset() { resetPlacement() }
  func resetPlacement() {
    if let view = meshView { showMesh(in:view,enabled:false) }
    isHidden = true
    coverage = RallyScanCoverage()
    bar.progress = 0
    hint = "Boden scannen"
  }

  private weak var meshView: ARView?
  func showMesh(in view: ARView, enabled: Bool) {
    guard #available(iOS 13.4, *) else { return }
    if enabled {
      if meshView !== view {
        meshView = view
        view.debugOptions.insert(.showSceneUnderstanding)
      }
    } else {
      meshView?.debugOptions.remove(.showSceneUnderstanding)
      meshView = nil
    }
  }

  func sample(_ view:ARView, free:(SIMD3<Float>)->Bool) -> (SIMD3<Float>,ARPlaneAnchor)? {
    isHidden = false
    crosshair.tintColor = ComicControls.lemon
    guard let frame = view.session.currentFrame, case .normal = frame.camera.trackingState else {
      resetPlacement()
      return nil
    }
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
