// Minimal feasibility probe documenting the LibGodot iOS embedding boundaries.
// Intentionally NOT part of ios/Runner.xcodeproj/project.pbxproj so Classic builds
// stay 100% free of Godot symbols, libraries and headers.
//
// Why in-process embedding into Runner.app is deferred:
// 1. No official prebuilt UIView-embeddable libgodot.xcframework exists for Godot 4.6.
// 2. Shutting down and re-creating a LibGodot instance in the same iOS process crashes
//    inside global singletons (ObjectDB, Time, RenderingServer).
// 3. DriveBotJolt statically links JoltPhysics v5.6.0 (JPH::*). Godot's Jolt module
//    ships a divergent JPH:: revision with colliding Factory/Allocator globals.
// 4. Sharing ARSession / Metal passthrough inside Flutter's Impeller UiKitView risks
//    device-loss and memory pressure alongside RealityKit.

#if ENABLE_GODOT && os(iOS)
import Foundation
import Metal
import QuartzCore
import UIKit

/// Minimal contract any future in-process LibGodot host must satisfy.
protocol GodotHostContract: AnyObject {
  /// Must be called at most ONCE per process lifetime.
  func bootOnce(packPath: String, metalLayer: CAMetalLayer) -> Bool
  /// Suspend main loop iteration when view disappears; never tear down core globals.
  func setLoopPaused(_ paused: Bool)
}

/// Host UIView exposing a CAMetalLayer backing surface required by Godot's Metal renderer.
final class LibGodotMetalProbeView: UIView {
  override class var layerClass: AnyClass { CAMetalLayer.self }

  var metalLayer: CAMetalLayer? { layer as? CAMetalLayer }

  override init(frame: CGRect) {
    super.init(frame: frame)
    isOpaque = false
    backgroundColor = .clear
    metalLayer?.isOpaque = false
    metalLayer?.pixelFormat = .bgra8Unorm
    metalLayer?.framebufferOnly = true
  }

  required init?(coder: NSCoder) { nil }
}

/// Process-lifetime guard documenting the single-init constraint.
final class LibGodotSingleInitGuard {
  static let shared = LibGodotSingleInitGuard()
  private var didBoot = false

  func canAttemptBoot() -> Bool {
    guard !didBoot else { return false }
    didBoot = true
    return true
  }
}
#endif
