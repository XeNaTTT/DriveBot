import Foundation
import Darwin

/// Comparable native telemetry sampler mirroring Classic's RallyLog / RallyDiagnostics schema.
final class GodotDiagnosticsSampler {
  struct Snapshot: Codable {
    let engine: String
    let timestampEpoch: TimeInterval
    let physFootprintMiB: UInt64
    let peakFootprintMiB: UInt64
    let thermalState: Int
    let processCPUSeconds: Double
    let initDurationMs: Double
    let trackingInterruptions: UInt32
  }

  private(set) var peakFootprintMiB: UInt64 = 0
  private var bootStart = CFAbsoluteTimeGetCurrent()
  private(set) var initDurationMs: Double = 0

  func markBootStart() {
    bootStart = CFAbsoluteTimeGetCurrent()
  }

  func markBootComplete() {
    initDurationMs = max(0, (CFAbsoluteTimeGetCurrent() - bootStart) * 1000.0)
  }

  func sample(trackingInterruptions: UInt32) -> Snapshot {
    let footprint = currentFootprintMiB()
    peakFootprintMiB = max(peakFootprintMiB, footprint)
    let cpu = clock()
    let cpuSec = cpu == clock_t(-1) ? -1 : Double(cpu) / Double(CLOCKS_PER_SEC)
    return Snapshot(
      engine: "godot-arkit-exp",
      timestampEpoch: Date().timeIntervalSince1970,
      physFootprintMiB: footprint,
      peakFootprintMiB: peakFootprintMiB,
      thermalState: ProcessInfo.processInfo.thermalState.rawValue,
      processCPUSeconds: cpuSec,
      initDurationMs: initDurationMs,
      trackingInterruptions: trackingInterruptions
    )
  }

  private func currentFootprintMiB() -> UInt64 {
    var info = task_vm_info_data_t()
    var size = mach_msg_type_number_t(MemoryLayout.size(ofValue: info) / MemoryLayout<integer_t>.size)
    let status = withUnsafeMutablePointer(to: &info) { pointer in
      pointer.withMemoryRebound(to: integer_t.self, capacity: Int(size)) {
        task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &size)
      }
    }
    return status == KERN_SUCCESS ? UInt64(info.phys_footprint) / 1_048_576 : 0
  }
}
