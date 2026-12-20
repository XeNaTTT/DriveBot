import UIKit

/// One noninteractive HUD element. Redraw only when a displayed value changes.
@MainActor
final class RallySpeedometer: UIView {
  private struct Reading: Equatable {
    let text: String
    let tenths: Int
    let damage: Int
    let wings: Bool
  }

  private let inventory = UILabel()
  private var reading: Reading?
  private let mint = UIColor(red:0.20, green:0.96, blue:0.82, alpha:1)
  private let coral = UIColor(red:1, green:0.32, blue:0.40, alpha:1)

  override var intrinsicContentSize: CGSize {
    CGSize(width:112, height:reading == nil ? 46 : 112)
  }

  override init(frame: CGRect) {
    super.init(frame:frame)
    isOpaque = false
    isUserInteractionEnabled = false
    isAccessibilityElement = true
    accessibilityTraits = .updatesFrequently
    contentMode = .redraw
    inventory.font = .monospacedDigitSystemFont(ofSize:18, weight:.bold)
    inventory.textColor = .white
    inventory.backgroundColor = UIColor.black.withAlphaComponent(0.65)
    inventory.numberOfLines = 2
    inventory.textAlignment = .center
    inventory.adjustsFontSizeToFitWidth = true
    inventory.minimumScaleFactor = 0.7
    inventory.layer.cornerRadius = 14
    inventory.clipsToBounds = true
    inventory.isAccessibilityElement = false
    addSubview(inventory)
  }

  required init?(coder: NSCoder) { nil }

  override func layoutSubviews() {
    super.layoutSubviews()
    inventory.frame = bounds
  }

  func showInventory(cash: Int, item: String) {
    if reading != nil {
      reading = nil
      inventory.isHidden = false
      invalidateIntrinsicContentSize()
      setNeedsDisplay()
    }
    inventory.text = "$\(cash)\n\(item)"
    accessibilityLabel = "Inventar"
    accessibilityValue = "\(cash) Dollar, \(item)"
  }

  func showSpeed(_ metresPerSecond: Float, text: String, damage: Int, wings: Bool) {
    guard metresPerSecond.isFinite, metresPerSecond >= 0 else { return }
    // The fastest street car reaches 1.18 m/s × 1.5 with NOS. Only the arc saturates.
    let next = Reading(text:text, tenths:Int(min(70,metresPerSecond*36).rounded()),
                       damage:max(0,min(100,damage)), wings:wings)
    guard reading != next else { return }
    let entering = reading == nil
    reading = next
    inventory.isHidden = true
    if entering { invalidateIntrinsicContentSize() }
    accessibilityLabel = "Tacho"
    accessibilityValue = "\(text), Schaden \(next.damage) %" + (wings ? ", Glider Wings installiert" : "")
    setNeedsDisplay()
  }

  override func draw(_ rect: CGRect) {
    guard let reading, let context = UIGraphicsGetCurrentContext() else { return }
    context.scaleBy(x:bounds.width/112, y:bounds.height/112)
    let face = UIBezierPath(ovalIn:CGRect(x:1,y:1,width:110,height:110))
    UIColor(red:0.025,green:0.055,blue:0.09,alpha:0.90).setFill()
    face.fill()
    (reading.wings ? mint : UIColor.white.withAlphaComponent(0.28)).setStroke()
    face.lineWidth = reading.wings ? 2 : 1
    face.stroke()

    let center = CGPoint(x:56,y:56)
    func angle(_ fraction: CGFloat) -> CGFloat { (.pi/180) * (150 + fraction*240) }
    func point(_ radius: CGFloat, _ fraction: CGFloat) -> CGPoint {
      CGPoint(x:center.x+radius*cos(angle(fraction)),y:center.y+radius*sin(angle(fraction)))
    }
    func arc(_ fraction: CGFloat, _ color: UIColor) {
      let path = UIBezierPath(arcCenter:center,radius:47,startAngle:angle(0),
                              endAngle:angle(fraction),clockwise:true)
      path.lineWidth = 5
      path.lineCapStyle = .round
      color.setStroke()
      path.stroke()
    }
    let progress = CGFloat(reading.tenths)/70
    arc(1,UIColor.white.withAlphaComponent(0.19))
    if progress > 0 { arc(progress,mint) }
    context.setLineCap(.round)
    for i in 0...28 {
      let fraction = CGFloat(i)/28
      let major = i.isMultiple(of:4)
      context.setLineWidth(major ? 1.7 : 1)
      context.setStrokeColor((major ? UIColor.white : UIColor.white.withAlphaComponent(0.48)).cgColor)
      context.move(to:point(42,fraction))
      context.addLine(to:point(major ? 37 : 40,fraction))
      context.strokePath()
    }
    context.setStrokeColor(UIColor.white.cgColor)
    context.setLineWidth(3)
    context.move(to:point(35,progress))
    context.addLine(to:point(50,progress))
    context.strokePath()

    func label(_ text: String, y: CGFloat, width: CGFloat, font: UIFont, color: UIColor) {
      let attributes: [NSAttributedString.Key:Any] = [.font:font,.foregroundColor:color]
      let size = (text as NSString).size(withAttributes:attributes)
      let scale = min(1,width/max(1,size.width))
      context.saveGState()
      context.translateBy(x:56,y:y)
      context.scaleBy(x:scale,y:scale)
      (text as NSString).draw(at:CGPoint(x:-size.width/2,y:-size.height/2),withAttributes:attributes)
      context.restoreGState()
    }
    let digits = reading.text.split(separator:" ").first.map(String.init) ?? "0"
    label(digits,y:45,width:60,font:.monospacedDigitSystemFont(ofSize:31,weight:.heavy),color:.white)
    label(reading.wings ? "◇ KM/H" : "KM/H",y:65,width:52,
          font:.systemFont(ofSize:11,weight:.bold),color:mint)

    let damage = CGFloat(reading.damage)/100
    let tint: UIColor = reading.damage > 70 ? coral : (reading.damage > 30 ? .systemOrange : .systemYellow)
    let track = CGRect(x:23,y:78,width:66,height:6)
    let bar = UIBezierPath(roundedRect:track,cornerRadius:3)
    UIColor.white.withAlphaComponent(0.23).setFill()
    bar.fill()
    context.saveGState()
    bar.addClip()
    context.setFillColor(tint.cgColor)
    context.fill(CGRect(x:track.minX,y:track.minY,width:track.width*damage,height:track.height))
    context.restoreGState()
    label("Schaden \(reading.damage)%",y:92,width:66,
          font:.monospacedDigitSystemFont(ofSize:10,weight:.bold),color:.white)
  }
}
