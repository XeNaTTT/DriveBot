import UIKit

private func rallyMissionFormatDollars(_ amount: Int) -> String {
  let formatter = NumberFormatter()
  formatter.locale = Locale(identifier: "de_DE")
  formatter.numberStyle = .decimal
  let formatted = formatter.string(from: NSNumber(value: amount)) ?? "\(amount)"
  return "\(formatted) $"
}

private func rallyMissionFormatTime(_ seconds: TimeInterval) -> String {
  let clamped = max(0, Int(seconds.rounded(.down)))
  return String(format: "%02d:%02d", clamped / 60, clamped % 60)
}

private func rallyMissionColor(hex: UInt32) -> UIColor {
  UIColor(
    red: CGFloat((hex >> 16) & 0xFF) / 255,
    green: CGFloat((hex >> 8) & 0xFF) / 255,
    blue: CGFloat(hex & 0xFF) / 255,
    alpha: 1
  )
}

/// Compact active mission HUD positioned top-left inside Safe Area (below Flutter close button).
@MainActor
final class RallyMissionHUD: UIView {
  private let accentBar = UIView()
  private let titleLabel = UILabel()
  private let instructionLabel = UILabel()
  private let metaLabel = UILabel()
  private let bonusLabel = UILabel()
  private let progressTrack = UIView()
  private let progressFill = UIView()
  private var lastFraction: Double = -1

  override init(frame: CGRect) {
    super.init(frame: frame)
    isUserInteractionEnabled = false
    isHidden = true
    backgroundColor = ComicControls.ink.withAlphaComponent(0.95)
    layer.cornerRadius = 12
    layer.cornerCurve = .continuous
    layer.borderWidth = 1
    layer.borderColor = UIColor.white.cgColor
    clipsToBounds = true
    translatesAutoresizingMaskIntoConstraints = false

    accentBar.translatesAutoresizingMaskIntoConstraints = false
    addSubview(accentBar)

    titleLabel.font = ComicControls.lettering(13)
    titleLabel.textColor = .white
    titleLabel.adjustsFontSizeToFitWidth = true
    titleLabel.minimumScaleFactor = 0.72

    instructionLabel.font = .systemFont(ofSize: 12, weight: .semibold)
    instructionLabel.textColor = UIColor.white.withAlphaComponent(0.92)
    instructionLabel.numberOfLines = 2
    instructionLabel.adjustsFontSizeToFitWidth = true
    instructionLabel.minimumScaleFactor = 0.75

    metaLabel.font = .monospacedDigitSystemFont(ofSize: 12, weight: .bold)
    metaLabel.textColor = .white
    metaLabel.adjustsFontSizeToFitWidth = true
    metaLabel.minimumScaleFactor = 0.72

    bonusLabel.font = .systemFont(ofSize: 10, weight: .bold)
    bonusLabel.textColor = UIColor(white: 0.85, alpha: 1)
    bonusLabel.adjustsFontSizeToFitWidth = true
    bonusLabel.minimumScaleFactor = 0.75

    let stack = UIStackView(arrangedSubviews: [titleLabel, instructionLabel, metaLabel, bonusLabel])
    stack.axis = .vertical
    stack.spacing = 2
    stack.translatesAutoresizingMaskIntoConstraints = false
    addSubview(stack)

    progressTrack.backgroundColor = UIColor.white.withAlphaComponent(0.16)
    progressTrack.translatesAutoresizingMaskIntoConstraints = false
    addSubview(progressTrack)

    progressFill.translatesAutoresizingMaskIntoConstraints = false
    progressTrack.addSubview(progressFill)

    NSLayoutConstraint.activate([
      accentBar.leadingAnchor.constraint(equalTo: leadingAnchor),
      accentBar.topAnchor.constraint(equalTo: topAnchor),
      accentBar.bottomAnchor.constraint(equalTo: bottomAnchor),
      accentBar.widthAnchor.constraint(equalToConstant: 4),

      stack.leadingAnchor.constraint(equalTo: accentBar.trailingAnchor, constant: 9),
      stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
      stack.topAnchor.constraint(equalTo: topAnchor, constant: 7),
      stack.bottomAnchor.constraint(equalTo: progressTrack.topAnchor, constant: -6),

      progressTrack.leadingAnchor.constraint(equalTo: accentBar.trailingAnchor),
      progressTrack.trailingAnchor.constraint(equalTo: trailingAnchor),
      progressTrack.bottomAnchor.constraint(equalTo: bottomAnchor),
      progressTrack.heightAnchor.constraint(equalToConstant: 3),
    ])
  }

  required init?(coder: NSCoder) { nil }

  func update(_ snapshot: RallyMissionHUDSnapshot?) {
    guard let snapshot else {
      isHidden = true
      return
    }
    isHidden = false
    let accent = rallyMissionColor(hex: snapshot.giverColorHex)
    accentBar.backgroundColor = accent
    progressFill.backgroundColor = accent
    titleLabel.text = snapshot.isPaused ? "\(snapshot.title)  ·  PAUSE" : snapshot.title
    instructionLabel.text = snapshot.instruction

    var metaParts: [String] = []
    if let sec = snapshot.remainingSeconds {
      metaParts.append(rallyMissionFormatTime(sec))
    }
    if let dist = snapshot.distanceMetres, dist.isFinite {
      metaParts.append(String(format: "%.1f m", dist).replacingOccurrences(of: ".", with: ","))
    }
    metaParts.append(snapshot.stepText)
    metaLabel.text = metaParts.joined(separator: "   ")

    if let bonus = snapshot.bonusSummary {
      bonusLabel.isHidden = false
      bonusLabel.text = "BONUS: \(bonus)"
    } else {
      bonusLabel.isHidden = true
    }

    let fraction = max(0.02, min(1, snapshot.progressFraction))
    if abs(fraction - lastFraction) > 0.01 {
      lastFraction = fraction
      layoutIfNeeded()
      progressFill.frame = CGRect(
        x: 0,
        y: 0,
        width: progressTrack.bounds.width * CGFloat(fraction),
        height: progressTrack.bounds.height
      )
    }
  }
}

/// Modal offer card opened ONLY after deliberate player interaction.
@MainActor
final class RallyMissionOfferView: UIView {
  var onAccept: ((UUID) -> Void)?
  var onDismiss: (() -> Void)?

  private var offerID: UUID?
  private let emblem = UILabel()
  private let giverLabel = UILabel()
  private let greetingLabel = UILabel()
  private let titleLabel = UILabel()
  private let summaryLabel = UILabel()
  private let rewardLabel = UILabel()
  private let difficultyLabel = UILabel()
  private let rampHintLabel = UILabel()
  private let acceptButton = UIButton(type: .system)
  private let laterButton = UIButton(type: .system)

  override init(frame: CGRect) {
    super.init(frame: frame)
    isHidden = true
    backgroundColor = ComicControls.ink.withAlphaComponent(0.95)
    layer.cornerRadius = 18
    layer.cornerCurve = .continuous
    layer.borderWidth = 1.5
    layer.borderColor = UIColor.white.cgColor
    layer.shadowColor = UIColor.black.cgColor
    layer.shadowOpacity = 0.55
    layer.shadowRadius = 12
    translatesAutoresizingMaskIntoConstraints = false

    emblem.font = ComicControls.lettering(22)
    emblem.textColor = .black
    emblem.textAlignment = .center
    emblem.layer.cornerRadius = 20
    emblem.clipsToBounds = true
    emblem.translatesAutoresizingMaskIntoConstraints = false
    NSLayoutConstraint.activate([
      emblem.widthAnchor.constraint(equalToConstant: 40),
      emblem.heightAnchor.constraint(equalToConstant: 40),
    ])

    giverLabel.font = ComicControls.lettering(14)
    greetingLabel.font = .italicSystemFont(ofSize: 12)
    greetingLabel.textColor = UIColor.white.withAlphaComponent(0.86)
    greetingLabel.numberOfLines = 2

    let headerText = UIStackView(arrangedSubviews: [giverLabel, greetingLabel])
    headerText.axis = .vertical
    headerText.spacing = 2

    let header = UIStackView(arrangedSubviews: [emblem, headerText])
    header.axis = .horizontal
    header.alignment = .center
    header.spacing = 10

    titleLabel.font = ComicControls.lettering(19)
    titleLabel.textColor = .white
    titleLabel.adjustsFontSizeToFitWidth = true
    titleLabel.minimumScaleFactor = 0.72

    summaryLabel.font = .systemFont(ofSize: 13, weight: .medium)
    summaryLabel.textColor = UIColor.white.withAlphaComponent(0.92)
    summaryLabel.numberOfLines = 3

    rewardLabel.font = .monospacedDigitSystemFont(ofSize: 14, weight: .bold)
    rewardLabel.textColor = .white
    difficultyLabel.font = .systemFont(ofSize: 14, weight: .bold)
    difficultyLabel.textColor = UIColor(red: 1, green: 0.82, blue: 0.25, alpha: 1)

    let meta = UIStackView(arrangedSubviews: [rewardLabel, difficultyLabel])
    meta.axis = .horizontal
    meta.distribution = .equalSpacing

    rampHintLabel.font = .systemFont(ofSize: 11, weight: .semibold)
    rampHintLabel.textColor = UIColor.systemYellow
    rampHintLabel.numberOfLines = 2

    acceptButton.setTitle("ANNEHMEN", for: .normal)
    acceptButton.titleLabel?.font = ComicControls.lettering(15)
    acceptButton.setTitleColor(.black, for: .normal)
    ComicControls.outline(acceptButton,radius:12,edge:.white)
    acceptButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
    acceptButton.addTarget(self, action: #selector(handleAccept), for: .touchUpInside)

    laterButton.setTitle("SPÄTER", for: .normal)
    laterButton.titleLabel?.font = .systemFont(ofSize: 14, weight: .bold)
    laterButton.setTitleColor(.white, for: .normal)
    laterButton.backgroundColor = UIColor.white.withAlphaComponent(0.16)
    ComicControls.outline(laterButton,radius:12,edge:.white)
    laterButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
    laterButton.addTarget(self, action: #selector(handleLater), for: .touchUpInside)

    let buttons = UIStackView(arrangedSubviews: [acceptButton, laterButton])
    buttons.axis = .horizontal
    buttons.distribution = .fillEqually
    buttons.spacing = 10

    let stack = UIStackView(arrangedSubviews: [header, titleLabel, summaryLabel, meta, rampHintLabel, buttons])
    stack.axis = .vertical
    stack.spacing = 8
    stack.translatesAutoresizingMaskIntoConstraints = false
    addSubview(stack)

    NSLayoutConstraint.activate([
      stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
      stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
      stack.topAnchor.constraint(equalTo: topAnchor, constant: 14),
      stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -14),
    ])
  }

  required init?(coder: NSCoder) { nil }

  func present(_ offer: RallyMissionOffer, seed: Int = 0) {
    offerID = offer.id
    let giver = RallyMissionGiver.giver(for: offer.definition.giverID)
    emblem.text = giver.initial
    emblem.backgroundColor = giver.uiColor
    giverLabel.text = "\(giver.name) · \(giver.roleTitle)"
    giverLabel.textColor = giver.uiColor
    greetingLabel.text = "„\(giver.greeting(seed: seed))“"
    titleLabel.text = offer.definition.title
    summaryLabel.text = offer.definition.summary
    rewardLabel.text = "Belohnung: \(rallyMissionFormatDollars(offer.definition.baseReward))"
    difficultyLabel.text = "Schwierigkeit: \(offer.definition.difficulty.starsText)"
    acceptButton.backgroundColor = giver.uiColor
    layer.borderColor = giver.uiColor.withAlphaComponent(0.65).cgColor
    if let hint = offer.rampHint {
      rampHintLabel.isHidden = false
      rampHintLabel.text = hint
    } else {
      rampHintLabel.isHidden = true
    }
    isHidden = false
    if !UIAccessibility.isReduceMotionEnabled {
      alpha = 0
      transform = CGAffineTransform(scaleX: 0.94, y: 0.94)
      UIView.animate(withDuration: 0.2) {
        self.alpha = 1
        self.transform = .identity
      }
    }
  }

  func dismiss() {
    offerID = nil
    isHidden = true
  }

  @objc private func handleAccept() {
    guard let offerID else { return }
    isHidden = true
    self.offerID = nil
    onAccept?(offerID)
  }

  @objc private func handleLater() {
    isHidden = true
    offerID = nil
    onDismiss?()
  }
}

/// Completion & failure card with reward breakdown or retry / free roam buttons.
@MainActor
final class RallyMissionResultView: UIView {
  var onRetry: (() -> Void)?
  var onFreeRoam: (() -> Void)?

  private let statusLabel = UILabel()
  private let titleLabel = UILabel()
  private let detailLabel = UILabel()
  private let totalLabel = UILabel()
  private let retryButton = UIButton(type: .system)
  private let freeRoamButton = UIButton(type: .system)
  private let buttonRow = UIStackView()
  private let haptic = UINotificationFeedbackGenerator()

  override init(frame: CGRect) {
    super.init(frame: frame)
    isHidden = true
    backgroundColor = ComicControls.ink.withAlphaComponent(0.95)
    layer.cornerRadius = 16
    layer.cornerCurve = .continuous
    layer.borderWidth = 1.5
    translatesAutoresizingMaskIntoConstraints = false

    statusLabel.font = ComicControls.lettering(13)
    statusLabel.textAlignment = .center

    titleLabel.font = ComicControls.lettering(19)
    titleLabel.textColor = .white
    titleLabel.textAlignment = .center

    detailLabel.font = .monospacedDigitSystemFont(ofSize: 13, weight: .semibold)
    detailLabel.textColor = UIColor.white.withAlphaComponent(0.92)
    detailLabel.numberOfLines = 4
    detailLabel.textAlignment = .center

    totalLabel.font = .monospacedDigitSystemFont(ofSize: 17, weight: .black)
    totalLabel.textColor = UIColor(red: 1, green: 0.85, blue: 0.25, alpha: 1)
    totalLabel.textAlignment = .center

    retryButton.setTitle("ERNEUT VERSUCHEN", for: .normal)
    retryButton.titleLabel?.font = ComicControls.lettering(13)
    retryButton.setTitleColor(.black, for: .normal)
    retryButton.backgroundColor = .systemTeal
    ComicControls.outline(retryButton,radius:10,edge:.white)
    retryButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
    retryButton.addTarget(self, action: #selector(handleRetry), for: .touchUpInside)

    freeRoamButton.setTitle("FREIES SPIEL", for: .normal)
    freeRoamButton.titleLabel?.font = .systemFont(ofSize: 13, weight: .bold)
    freeRoamButton.setTitleColor(.white, for: .normal)
    freeRoamButton.backgroundColor = UIColor.white.withAlphaComponent(0.18)
    ComicControls.outline(freeRoamButton,radius:10,edge:.white)
    freeRoamButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
    freeRoamButton.addTarget(self, action: #selector(handleFreeRoam), for: .touchUpInside)

    buttonRow.addArrangedSubview(retryButton)
    buttonRow.addArrangedSubview(freeRoamButton)
    buttonRow.axis = .horizontal
    buttonRow.distribution = .fillEqually
    buttonRow.spacing = 8

    let stack = UIStackView(arrangedSubviews: [statusLabel, titleLabel, detailLabel, totalLabel, buttonRow])
    stack.axis = .vertical
    stack.spacing = 6
    stack.translatesAutoresizingMaskIntoConstraints = false
    addSubview(stack)

    NSLayoutConstraint.activate([
      stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
      stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
      stack.topAnchor.constraint(equalTo: topAnchor, constant: 12),
      stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -12),
    ])
  }

  required init?(coder: NSCoder) { nil }

  func show(_ result: RallyMissionResult) {
    superview?.bringSubviewToFront(self)
    freeRoamButton.setTitle(result.succeeded ? "WEITER  ›" : "FREIES SPIEL",for:.normal)
    let accent = result.succeeded ? result.giver.uiColor : .systemPink
    layer.borderColor = accent.cgColor
    statusLabel.textColor = accent
    statusLabel.text = result.succeeded ? "AUFTRAG ERLEDIGT" : "AUFTRAG GESCHEITERT"
    titleLabel.text = result.definition.title

    if result.succeeded {
      var lines = ["Belohnung          \(rallyMissionFormatDollars(result.baseReward))"]
      if result.bonusReward > 0 {
        let label = result.bonusLabel ?? "Bonus"
        lines.append("\(label)          \(rallyMissionFormatDollars(result.bonusReward))")
      }
      if result.penaltyAmount > 0 {
        lines.append("Schadensabzug     -\(rallyMissionFormatDollars(result.penaltyAmount))")
      }
      lines.append(result.message)
      detailLabel.text = lines.joined(separator: "\n")
      totalLabel.isHidden = false
      totalLabel.text = "GESAMT           \(rallyMissionFormatDollars(result.totalReward))"
      buttonRow.isHidden = false
      retryButton.isHidden = true
      haptic.notificationOccurred(.success)
    } else {
      detailLabel.text = "\(result.failureReason?.message ?? "Fehlgeschlagen")\n\(result.message)"
      totalLabel.isHidden = true
      buttonRow.isHidden = false
      retryButton.isHidden = !result.canRetry
      haptic.notificationOccurred(.error)
    }

    isHidden = false
    if !UIAccessibility.isReduceMotionEnabled {
      alpha = 0
      transform = CGAffineTransform(scaleX: 0.92, y: 0.92)
      UIView.animate(withDuration: 0.24) {
        self.alpha = 1
        self.transform = .identity
      }
    }
  }

  func hide() { isHidden = true }

  @objc private func handleRetry() {
    isHidden = true
    onRetry?()
  }

  @objc private func handleFreeRoam() {
    isHidden = true
    onFreeRoam?()
  }
}

/// Non-blocking banner for spontaneous open-world events.
@MainActor
final class RallyWorldEventToast: UIView {
  private let heading = UILabel()
  private let detail = UILabel()

  override init(frame: CGRect) {
    super.init(frame: frame)
    isUserInteractionEnabled = false
    isHidden = true
    backgroundColor = UIColor(red: 0.04, green: 0.06, blue: 0.11, alpha: 0.88)
    ComicControls.outline(self,radius:12,edge:.white)
    layer.borderColor = UIColor.systemTeal.cgColor
    translatesAutoresizingMaskIntoConstraints = false

    heading.font = ComicControls.lettering(10)
    heading.textColor = .systemTeal
    heading.text = "SPONTANES EREIGNIS"

    detail.font = .systemFont(ofSize: 13, weight: .bold)
    detail.textColor = .white

    let stack = UIStackView(arrangedSubviews: [heading, detail])
    stack.axis = .vertical
    stack.spacing = 1
    stack.translatesAutoresizingMaskIntoConstraints = false
    addSubview(stack)

    NSLayoutConstraint.activate([
      stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
      stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
      stack.topAnchor.constraint(equalTo: topAnchor, constant: 7),
      stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -7),
    ])
  }

  required init?(coder: NSCoder) { nil }

  func show(_ event: RallyWorldEvent?) {
    guard let event else {
      isHidden = true
      return
    }
    heading.text = event.bannerTitle
    detail.text = event.bannerDetail
    isHidden = false
  }
}
