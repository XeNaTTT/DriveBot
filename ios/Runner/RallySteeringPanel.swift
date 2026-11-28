import UIKit

final class RallySteeringPreferences {
  private let defaults: UserDefaults
  var inverted: Bool {
    didSet { defaults.set(inverted, forKey: "rally.inverted") }
  }
  var sensitivity: Float {
    didSet { defaults.set(sensitivity, forKey: "rally.sensitivity") }
  }

  init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
    inverted = defaults.bool(forKey: "rally.inverted")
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
    title.font = .boldSystemFont(ofSize: 22)
    let inversionLabel = UILabel()
    inversionLabel.text = "Lenkung invertieren"
    let row = UIStackView(arrangedSubviews: [inversionLabel, invert])
    let slider = UISlider()
    slider.minimumValue = 0.5
    slider.maximumValue = 2
    slider.value = controls.sensitivity
    slider.accessibilityLabel = "Lenkempfindlichkeit"
    slider.addTarget(self, action: #selector(changeSensitivity(_:)), for: .valueChanged)
    sensitivityLabel.text = String(format: "Lenkempfindlichkeit %.1f", slider.value)
    let share = UIButton(type: .system)
    share.setTitle("Diagnosebericht exportieren", for: .normal)
    share.addAction(UIAction { [weak share] _ in if let share { export(share) } }, for: .touchUpInside)
    let close = UIButton(type: .system)
    close.setTitle("Fertig", for: .normal)
    close.addTarget(self, action: #selector(closePanel), for: .touchUpInside)
    for label in [title, inversionLabel, sensitivityLabel] { label.textColor = .white }
    for item in [title, row, sensitivityLabel, slider, share, close] as [UIView] {
      addArrangedSubview(item)
    }
    axis = .vertical
    spacing = 10
    backgroundColor = UIColor(white: 0.08, alpha: 0.97)
    layer.cornerRadius = 18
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
  private static let key = "rally.diagnostics.v1"
  static var report: String { (UserDefaults.standard.stringArray(forKey:key) ?? []).joined(separator:"\n") }
  static func record(_ message: String) {
    var events = UserDefaults.standard.stringArray(forKey:key) ?? []
    events.append("\(Int(Date().timeIntervalSince1970)) " + message.prefix(256))
    UserDefaults.standard.set(Array(events.suffix(96)), forKey:key)
  }
  static var memoryMB: UInt64 {
    var info = mach_task_basic_info()
    var size = mach_msg_type_number_t(MemoryLayout.size(ofValue:info) / MemoryLayout<integer_t>.size)
    let result = withUnsafeMutablePointer(to:&info) { pointer in
      pointer.withMemoryRebound(to:integer_t.self,capacity:Int(size)) {
        task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &size)
      }
    }
    return result == KERN_SUCCESS ? UInt64(info.resident_size)/1048576 : 0
  }
}
