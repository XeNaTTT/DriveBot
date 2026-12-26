import UIKit

final class RallySteeringPreferences {
  private let defaults: UserDefaults
  var inverted = true
  var sensitivity: Float {
    didSet { defaults.set(sensitivity, forKey: "rally.sensitivity") }
  }

  init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
    let saved = defaults.object(forKey: "rally.sensitivity") as? NSNumber
    sensitivity = max(0.5, min(2, saved?.floatValue ?? 1))
  }
}

final class RallySteeringPanel: UIStackView {
  private let controls: RallySteeringPreferences
  private let sensitivityLabel = UILabel()
  private let onClose: () -> Void

  init(controls: RallySteeringPreferences, export: @escaping (UIButton) -> Void, onClose: @escaping () -> Void) {
    self.controls = controls
    self.onClose = onClose
    super.init(frame: .zero)
    let invert = UISwitch()
    invert.isOn = controls.inverted
    invert.accessibilityLabel = "Lenkung invertieren"
    invert.addTarget(self, action: #selector(changeInversion(_:)), for: .valueChanged)
    let title = UILabel()
    title.text = "Steuerung"
    title.font = ComicControls.lettering(22)
    title.textColor = ComicControls.lemon
    invert.onTintColor = ComicControls.mint
    let inversionLabel = UILabel()
    inversionLabel.text = "Lenkung invertieren"
    let row = UIStackView(arrangedSubviews: [inversionLabel, invert])
    let slider = UISlider()
    slider.minimumTrackTintColor = ComicControls.mint
    slider.minimumValue = 0.5
    slider.maximumValue = 2
    slider.value = controls.sensitivity
    slider.accessibilityLabel = "Lenkempfindlichkeit"
    slider.addTarget(self, action: #selector(changeSensitivity(_:)), for: .valueChanged)
    sensitivityLabel.text = String(format: "Lenkempfindlichkeit %.1f", slider.value)
    let share = UIButton(type: .system)
    share.setTitle("Support", for: .normal)
    share.addAction(UIAction { [weak share] _ in if let share { export(share) } }, for: .touchUpInside)
    let records = UIButton(type:.system)
    records.setTitle("REKORDE",for:.normal)
    records.setTitleColor(.systemYellow,for:.normal)
    records.titleLabel?.font = ComicControls.lettering(15)
    records.addAction(UIAction { _ in RallyDiagnosticUI.records() },for:.touchUpInside)
    let links = UIStackView(arrangedSubviews:[records,share])
    links.distribution = .fillEqually
    let close = UIButton(type: .system)
    close.setTitle("Fertig", for: .normal)
    close.titleLabel?.font = ComicControls.lettering(16)
    close.backgroundColor = ComicControls.mint
    close.setTitleColor(ComicControls.ink,for:.normal)
    ComicControls.outline(close,radius:12,edge:.white)
    close.addTarget(self, action: #selector(closePanel), for: .touchUpInside)
    for label in [inversionLabel, sensitivityLabel] { label.textColor = .white }
    for item in [title, row, sensitivityLabel, slider, links, close] as [UIView] {
      addArrangedSubview(item)
    }
    axis = .vertical
    spacing = 10
    backgroundColor = ComicControls.ink.withAlphaComponent(0.97)
    ComicControls.outline(self,radius:18,edge:.white)
    isLayoutMarginsRelativeArrangement = true
    layoutMargins = UIEdgeInsets(top: 16, left: 18, bottom: 12, right: 18)
    translatesAutoresizingMaskIntoConstraints = false
    isHidden = true
  }

  @objc private func changeSensitivity(_ slider: UISlider) {
    controls.sensitivity = slider.value
    sensitivityLabel.text = String(format: "Lenkempfindlichkeit %.1f", slider.value)
  }
  @objc private func changeInversion(_ toggle: UISwitch) {
    controls.inverted = toggle.isOn
  }

  required init(coder: NSCoder) { fatalError("Use init(controls:onClose:)") }
  @objc private func closePanel() { onClose() }
}

// Gameplay and AR session callbacks write on the main queue. Persist only bounded event text.
enum RallyLog {
  static func record(_ message: String) {
    RallyDiagnostics.shared.event(message,critical:message.hasPrefix("Native Speicherwarnungen"))
  }
  private(set) static var peakMB: UInt64 = 0
  static var memoryMB: UInt64 {
    var info = task_vm_info_data_t()
    var size = mach_msg_type_number_t(MemoryLayout.size(ofValue:info) / MemoryLayout<integer_t>.size)
    let result = withUnsafeMutablePointer(to:&info) { pointer in
      pointer.withMemoryRebound(to:integer_t.self,capacity:Int(size)) {
        task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &size)
      }
    }
    let mb = result == KERN_SUCCESS ? UInt64(info.phys_footprint)/1048576 : 0
    peakMB = max(peakMB,mb)
    return mb
  }
}

// UIKit posts memory warnings on main. Keep one native registration per process
// and weak subscribers so a second platform view cannot multiply the event count.
final class RallyPressureMonitor {
  static let shared = RallyPressureMonitor()
  private let views = NSHashTable<ArRacingView>.weakObjects()
  private let center: NotificationCenter
  private var token: NSObjectProtocol?
  private(set) var received = 0
  private var pending = 0
  private var scheduled = false
  var observerCount: Int { token == nil ? 0 : 1 }
  var activeDisplayLinks: Int { views.allObjects.filter(\.hasActiveDisplayLink).count }
  var motionLoops: Int { views.allObjects.filter(\.hasMotionLoop).count }
  var pendingTimers: Int { views.allObjects.filter(\.hasTrackingTimer).count + (scheduled ? 1 : 0) }
  var subscribers: Int { views.allObjects.count }

  init(center: NotificationCenter = .default) { self.center = center }
  deinit { if let token { center.removeObserver(token) } }
  func register(_ view: ArRacingView? = nil) {
    if let view { views.add(view) }
    guard token == nil else { return }
    token = center.addObserver(forName:UIApplication.didReceiveMemoryWarningNotification,
                               object:nil,queue:.main) { [weak self] _ in self?.receive() }
  }
  private func receive() {
    received += 1; pending += 1
    MainActor.assumeIsolated { for view in views.allObjects { view.memoryWarning() } }
    if received == 1 { flush() }
    guard !scheduled else { return }
    scheduled = true
    DispatchQueue.main.asyncAfter(deadline:.now()+2) { [weak self] in
      self?.scheduled = false; self?.flush()
    }
  }
  func flush() {
    guard pending > 0 else { return }
    RallyLog.record("Native Speicherwarnungen +\(pending) gesamt=\(received) Observer=\(observerCount) Views=\(subscribers) footprintMiB=\(RallyLog.memoryMB)")
    pending = 0
  }
}
