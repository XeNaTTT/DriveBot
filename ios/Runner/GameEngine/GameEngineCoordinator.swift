#if ENABLE_GODOT
import Flutter
import UIKit

/// A launch is allowed only from the garage, after teardown of the last AR view.
@MainActor final class GameEngineCoordinator {
  private let defaults = UserDefaults.standard
  private let marker = "digital.pending.v1"
  private let selected = "digital.previousVehicle.v1"
  private let count = "digital.launches.v1"
  private var channel: FlutterMethodChannel?
  private var busy = false
  private var lastError = ""

  func connect(_ messenger: FlutterBinaryMessenger) {
    channel?.setMethodCallHandler(nil)
    let bridge = FlutterMethodChannel(name:"drivebot/world",binaryMessenger:messenger)
    channel = bridge
    bridge.setMethodCallHandler { [weak self] call, reply in
      Task { @MainActor in
        guard let self else { reply(false); return }
        switch call.method {
        case "launch":
          guard let id = call.arguments as? String, !id.isEmpty, id.utf8.count <= 64,
                !self.busy, UIApplication.shared.applicationState == .active,
                RallyPressureMonitor.shared.subscribers == 0,
                let url = URL(string:"roomrallye-digital-v1://drive") else {
            reply(false); return
          }
          self.busy = true
          RallyRecords.shared.flush()
          self.defaults.set(id, forKey:self.selected)
          self.defaults.set(true, forKey:self.marker)
          UIApplication.shared.open(url,options:[:]) { success in
            self.busy = false
            if success {
              self.defaults.set(self.defaults.integer(forKey:self.count)+1,forKey:self.count)
            } else {
              self.lastError = "Digital World nicht installiert"
              self.defaults.removeObject(forKey:self.marker)
            }
            reply(success)
          }
        case "restore":
          let pending = self.defaults.bool(forKey:self.marker)
          self.defaults.removeObject(forKey:self.marker)
          reply(pending ? self.defaults.string(forKey:self.selected) : nil)
        case "diagnostics":
          reply(["engine":"AR World","launches":self.defaults.integer(forKey:self.count),
            "thermal":ProcessInfo.processInfo.thermalState.rawValue,
            "footprintMiB":RallyLog.memoryMB,"error":self.lastError] as [String:Any])
        default: reply(FlutterMethodNotImplemented)
        }
      }
    }
  }
}
#endif
