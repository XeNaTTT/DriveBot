import UIKit

/// Touch regions follow the painted arcs. The centre and outside cancel.
@MainActor
final class RallyWeaponWheel: UIControl {
  private var choices: [RallyItem] = []
  private var selection: RallyItem?
  private var choose: ((RallyItem?) -> Void)?
  private var options: [UIButton] = []
  private let accent = UIColor(red:0.23,green:1,blue:0.84,alpha:1)
  private var hub: CGPoint { CGPoint(x:bounds.midX,y:bounds.midY) }
  private var radius: CGFloat { min(146,min(bounds.height,bounds.width)*0.43) }

  func present(_ bag: RallyInventory, select: @escaping (RallyItem?) -> Void) {
    autoresizingMask = [.flexibleWidth,.flexibleHeight]
    isOpaque = false
    contentMode = .redraw
    accessibilityViewIsModal = true
    backgroundColor = UIColor.black.withAlphaComponent(0.27)
    choices = bag.weapons
    selection = bag.held
    choose = select
    addTarget(self,action:#selector(tapped(_:event:)),for:.touchUpInside)
    for (i,item) in choices.enumerated() {
      let button = UIButton(type:.system)
      button.tag = i
      button.accessibilityLabel = item.title
      if item == selection { button.accessibilityTraits.insert(.selected) }
      button.setImage(Self.icon(item),for:.normal)
      button.tintColor = item == selection ? accent : .white
      button.addTarget(self,action:#selector(pick(_:)),for:.touchUpInside)
      options.append(button)
      addSubview(button)
    }
    let close = UIButton(type:.system)
    close.setImage(UIImage(systemName:"xmark"),for:.normal)
    close.tintColor = .white
    close.accessibilityLabel = "Schließen"
    close.addTarget(self,action:#selector(cancelWheel),for:.touchUpInside)
    options.append(close)
    addSubview(close)
  }

  static func icon(_ item:RallyItem) -> UIImage {
    let points:[CGPoint]
    switch item {
    case .sword:
      points = [CGPoint(x:2,y:26),CGPoint(x:13,y:15),CGPoint(x:11,y:13),CGPoint(x:14,y:10),
                CGPoint(x:16,y:12),CGPoint(x:27,y:2),CGPoint(x:36,y:0),CGPoint(x:33,y:10),
                CGPoint(x:22,y:18),CGPoint(x:24,y:20),CGPoint(x:21,y:23),CGPoint(x:19,y:21),
                CGPoint(x:8,y:32)]
    case .rocket:
      points = [CGPoint(x:3,y:18),CGPoint(x:10,y:15),CGPoint(x:24,y:3),CGPoint(x:36,y:0),
                CGPoint(x:32,y:12),CGPoint(x:20,y:23),CGPoint(x:18,y:31),CGPoint(x:13,y:26),
                CGPoint(x:4,y:31),CGPoint(x:9,y:23)]
    default:
      points = [CGPoint(x:0,y:12),CGPoint(x:7,y:12),CGPoint(x:9,y:9),CGPoint(x:16,y:9),
                CGPoint(x:16,y:6),CGPoint(x:24,y:6),CGPoint(x:24,y:9),CGPoint(x:30,y:9),
                CGPoint(x:30,y:12),CGPoint(x:40,y:12),CGPoint(x:40,y:15),CGPoint(x:24,y:15),
                CGPoint(x:27,y:23),CGPoint(x:22,y:24),CGPoint(x:19,y:16),CGPoint(x:15,y:16),
                CGPoint(x:12,y:24),CGPoint(x:7,y:24),CGPoint(x:10,y:16),CGPoint(x:0,y:20)]
    }
    return UIGraphicsImageRenderer(size:CGSize(width:40,height:32)).image { _ in
      let path = UIBezierPath()
      path.move(to:points[0])
      for point in points.dropFirst() { path.addLine(to:point) }
      path.close()
      UIColor.white.setFill()
      path.fill()
    }.withRenderingMode(.alwaysTemplate)
  }

  private var step: CGFloat { 2 * .pi / CGFloat(max(1,choices.count)) }
  override func layoutSubviews() {
    super.layoutSubviews()
    for (i,button) in options.enumerated() {
      let a = CGFloat(i)*step
      let r = i == choices.count ? 0 : radius*0.75
      button.bounds = CGRect(x:0,y:0,width:54,height:48)
      button.center = CGPoint(x:hub.x+cos(a)*r,y:hub.y+sin(a)*r)
    }
  }

  override func draw(_ rect:CGRect) {
    for (i,item) in choices.enumerated() {
      let a = CGFloat(i)*step
      let lo = a-step/2+0.016, hi = a+step/2-0.016
      let path = UIBezierPath()
      path.addArc(withCenter:hub,radius:radius,startAngle:lo,endAngle:hi,clockwise:true)
      path.addArc(withCenter:hub,radius:radius*0.49,startAngle:hi,endAngle:lo,clockwise:false)
      path.close()
      let active = item == selection
      UIColor(red:0.03,green:active ? 0.26 : 0.06,blue:active ? 0.28 : 0.11,alpha:0.88).setFill()
      (active ? accent : UIColor.white.withAlphaComponent(0.75)).setStroke()
      path.lineWidth = active ? 2.5 : 1
      path.fill()
      path.stroke()
    }
  }

  @objc private func tapped(_ sender:UIControl,event:UIEvent) {
    guard let p = event.allTouches?.first(where: { $0.view === self })?.location(in:self),
          !choices.isEmpty else { return }
    let x = p.x-hub.x, y = p.y-hub.y, r = hypot(x,y)
    guard r >= radius*0.49 && r <= radius else { cancelWheel(); return }
    let index = Int((atan2(y,x)+2 * .pi+step/2)/step) % choices.count
    choose?(choices[index])
  }
  @objc private func pick(_ button:UIButton) { choose?(choices[button.tag]) }
  @objc private func cancelWheel() { choose?(nil) }
  override func accessibilityPerformEscape() -> Bool { cancelWheel(); return true }
}
