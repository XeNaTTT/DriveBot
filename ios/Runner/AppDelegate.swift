import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  #if ENABLE_GODOT
  private let worlds = GameEngineCoordinator()
  #endif
  private var lifecycleObservers: [NSObjectProtocol] = []
  deinit { for observer in lifecycleObservers { NotificationCenter.default.removeObserver(observer) } }

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    RallyDiagnostics.shared.launch()
    let center = NotificationCenter.default
    for (name,state) in [(UIApplication.didBecomeActiveNotification,"active"),
                         (UIApplication.willResignActiveNotification,"inactive"),
                         (UIApplication.didEnterBackgroundNotification,"background"),
                         (UIApplication.willTerminateNotification,"terminating")] {
      lifecycleObservers.append(center.addObserver(forName:name,object:nil,queue:.main) { _ in
        MainActor.assumeIsolated {
          RallyDiagnostics.shared.lifecycle(state)
          if state == "active" { RallyDiagnosticUI.showPending() }
        }
      })
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    registerArKitFoundation(with: engineBridge.pluginRegistry)
    registerFloatingNavigationBar(with: engineBridge.pluginRegistry)
  }

  private func registerFloatingNavigationBar(with registry: FlutterPluginRegistry) {
    guard let registrar = registry.registrar(forPlugin: "DriveBotFloatingNavigationBar") else {
      return
    }
    registrar.register(
      FloatingNavigationBarViewFactory(messenger: registrar.messenger()),
      withId: "drivebot/floating_navigation_bar"
    )
  }

  private func registerArKitFoundation(with registry: FlutterPluginRegistry) {
    guard let registrar = registry.registrar(forPlugin: "DriveBotArKitView") else {
      return
    }
    #if ENABLE_GODOT
    worlds.connect(registrar.messenger())
    #endif
    RallyDiagnostics.shared.connect(registrar.messenger())
    registrar.register(
      ArKitViewFactory(messenger: registrar.messenger()),
      withId: "drivebot/arkit_view"
    )
    registrar.register(
      ArRacingViewFactory(messenger: registrar.messenger()),
      withId: "drivebot/ar_racing_view"
    )
    registrar.register(RallyShowroomFactory(), withId: "drivebot/rally_showroom")
    ArKitRuntimeController.shared.register(messenger: registrar.messenger())
  }
}
