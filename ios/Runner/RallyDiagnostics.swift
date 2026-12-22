import Flutter
import MetricKit
import UIKit
import CryptoKit
import os

enum RallyPerformance {
  static let log = OSLog(subsystem:"de.drivebot",category:.pointsOfInterest)

  static func measure<T>(_ name: StaticString, _ work: () -> T) -> T {
    guard log.signpostsEnabled else { return work() }
    let id = OSSignpostID(log:log)
    os_signpost(.begin,log:log,name:name,signpostID:id)
    defer { os_signpost(.end,log:log,name:name,signpostID:id) }
    return work()
  }
}

final class RallyDiagnostics: NSObject, MXMetricManagerSubscriber {
  static let shared = RallyDiagnostics()
  private let queue = DispatchQueue(label:"de.drivebot.rally.diagnostics",qos:.utility)
  let journal = RallySessionJournal(directory:FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent("RallyDiagnostics",isDirectory:true))
  private var timer: DispatchSourceTimer?
  private var channel: FlutterMethodChannel?
  private var active = false
  private let processID = UUID()
  private var dartProbe: UUID?
  private let phaseLock = NSLock()
  private var mainOperation: String?
  func markMainOperation(_ name: String?) {
    phaseLock.lock()
    mainOperation = name
    phaseLock.unlock()
  }
  private var mainLocation: String {
    phaseLock.lock()
    defer { phaseLock.unlock() }
    return mainOperation ?? "Main RunLoop"
  }
  private var watch: [String:Double] = [:]
  private var reported = Set<String>()
  private var probe: UUID?
  private var dartReady = false
  private var sentWatch: Bool?
  private var nextBridgeProbe = 0.0
  private var incomingPulses = 0, outgoingProbes = 0
  private var lastRoundTrip: Double?

  private var errorWindow = 0.0, errorsInWindow = 0, omittedErrors = 0
  private func recordDart(_ text: String) {
    // The channel handler runs on main. Bound work before it enters the disk queue.
    if uptime-errorWindow >= 2 {
      if omittedErrors > 0 { event("Weitere Dart-Fehler: \(omittedErrors)") }
      errorWindow = uptime; errorsInWindow = 0; omittedErrors = 0
    }
    guard errorsInWindow < 3 else { omittedErrors += 1; return }
    errorsInWindow += 1
    event("Dart "+String(text.prefix(3500)),critical:true)
  }
  private func updateFlutterWatch() {
    let enabled = active && dartReady && journal.live != nil
    if enabled { watch["Flutter UI heartbeat"] = uptime }
    else { watch.removeValue(forKey:"Flutter UI heartbeat") }
    guard dartReady, enabled != sentWatch else { return }
    sentWatch = enabled
    DispatchQueue.main.async { self.channel?.invokeMethod("watch",arguments:enabled) }
  }
  private var lastSample = 0.0
  private var lastWrite = 0.0
  private var now: Double { Date().timeIntervalSince1970 }
  private var uptime: Double { ProcessInfo.processInfo.systemUptime }
  private var metadata: [String:String] {
    let bundle = Bundle.main
    var sys = utsname()
    uname(&sys)
    let hardware = withUnsafeBytes(of:&sys.machine) { String(decoding:$0.prefix(while:{ $0 != 0 }),as:UTF8.self) }
    return ["version":bundle.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "?",
            "build":bundle.object(forInfoDictionaryKey:"CFBundleVersion") as? String ?? "?",
            "commit":bundle.object(forInfoDictionaryKey:"DriveBotCommit") as? String ?? "?",
            "iOS":ProcessInfo.processInfo.operatingSystemVersionString,"hardware":hardware]
  }

  func launch() {
    // The previous report remains pending until successfully imported.
    let enabled = RREnableCapture()
    let build = metadata
    RRSetSession(processID.uuidString)
    queue.async {
      do {
        try self.journal.prepare()
        try? FileManager.default.removeItem(at:RallySessionJournal.exportURL)
        if let pending = RRPendingCrash() {
          let crash = RRDecodeCrash(pending)
          let id = UUID(uuidString:crash["session"] ?? "")
          var record = id.flatMap(self.journal.read) ?? RallySessionRecord(id:id ?? UUID(),
            metadata:["source":"PLCrashReporter – Versionsdaten siehe nativer Bericht"],started:self.now,heartbeat:self.now,status:"unknown")
          record.crash = crash
          record.outcome = crash["decoded"] == "yes" ? "confirmed" : "suspected"
          record.needsNotice = true
          try self.journal.save(record)
          RRAcknowledgeCrash()
        }
        try self.journal.finishInterruptedSessions()
        try self.journal.countIncidents()
        self.journal.prune()
      } catch { NSLog("Room Rallye diagnostic import: %@",error.localizedDescription) }
      if !enabled { NSLog("Room Rallye native crash capture unavailable for %@",build["build"] ?? "?") }
    }
    MXMetricManager.shared.add(self)
  }

  func connect(_ messenger: FlutterBinaryMessenger) {
    let bridge = FlutterMethodChannel(name:"drivebot/rally_diagnostics",binaryMessenger:messenger)
    channel?.setMethodCallHandler(nil)
    channel = bridge
    queue.async { self.dartReady = false; self.sentWatch = nil; self.dartProbe = nil }
    bridge.setMethodCallHandler { [weak self] call, reply in
      guard let self else { reply(nil); return }
      switch call.method {
      case "records": RallyDiagnosticUI.records()
      case "ready":
        self.queue.async { self.dartReady = true; self.updateFlutterWatch() }
        RallyDiagnosticUI.showPending()
      case "pulse":
        self.queue.async {
          guard self.watch["Flutter UI heartbeat"] != nil else { return }
          self.incomingPulses += 1
          self.watch["Flutter UI heartbeat"] = self.uptime
          self.reported.remove("Flutter UI heartbeat")
        }
      case "error":
        if let text = call.arguments as? String { self.recordDart(text) }
      default: reply(FlutterMethodNotImplemented); return
      }
      reply(nil)
    }
  }
  func begin(_ id: UUID, vehicle: String) {
    let build = metadata
    RRSetSession(id.uuidString)
    let foreground = UIApplication.shared.applicationState == .active
    queue.async {
      self.resetWatch()
      self.active = foreground
      do {
        try self.journal.begin(id:id,metadata:build.merging(["vehicle":vehicle]) { _,v in v },active:foreground,now:self.now)
        RRSetSession(id.uuidString)
      } catch { NSLog("Room Rallye session: %@",error.localizedDescription) }
      self.timer?.cancel()
      let timer = DispatchSource.makeTimerSource(queue:self.queue)
      timer.schedule(deadline:.now()+2,repeating:2,leeway:.milliseconds(250))
      timer.setEventHandler { [weak self] in self?.tick() }
      self.updateFlutterWatch()
      self.timer = timer
      timer.resume()
    }
  }
  func end(_ id: UUID) {
    queue.async {
      guard self.journal.live?.id == id else { return }
      self.timer?.cancel(); self.timer = nil
      try? self.journal.close(at:self.now)
      self.updateFlutterWatch()
      RRSetSession(self.processID.uuidString)
      self.resetWatch()
    }
  }
  @MainActor func lifecycle(_ state: String) {
    var task = UIBackgroundTaskIdentifier.invalid
    let finish: () -> Void = {
      guard task != .invalid else { return }
      UIApplication.shared.endBackgroundTask(task)
      task = .invalid
    }
    if state == "background" {
      task = UIApplication.shared.beginBackgroundTask(withName:"Room Rallye Sessionstatus",expirationHandler:finish)
    }
    queue.async {
      self.active = state == "active"
      self.resetWatch()
      self.updateFlutterWatch()
      self.journal.live?.status = state
      self.append("Lifecycle "+state,critical:true)
      if state == "background" { DispatchQueue.main.async(execute:finish) }
    }
  }
  // Backpressure: a slow filesystem can never queue successive scene dumps.
  private let sceneSlot = DispatchSemaphore(value:1)
  func sceneSample(_ text:String, session:UUID) {
    guard sceneSlot.wait(timeout:.now()) == .success else { return }
    queue.async {
      defer { self.sceneSlot.signal() }
      guard self.journal.live?.id == session else { return }
      self.append(text,critical:true)
    }
  }

  func event(_ text: String, critical: Bool = false) { queue.async { self.append(text,critical:critical) } }
  private func append(_ text: String, critical: Bool) {
    guard journal.live != nil else {
      if text.hasPrefix("Dart ") {
        var r = journal.read(processID) ?? RallySessionRecord(id:processID,metadata:metadata,
          started:now,heartbeat:now,status:"outside-game",outcome:"Dart diagnostic")
        r.append(text,at:now)
        try? journal.save(r)
        journal.prune()
      }
      return
    }
    journal.live?.append(text,at:now)
    if critical { persist() }
  }
  private func persist() {
    do { try journal.flush(); lastWrite = uptime }
    catch { NSLog("Room Rallye diagnostic write: %@",error.localizedDescription) }
  }
  func sample(_ text: String, session: UUID, playing: Bool, jobs: Set<String>) {
    queue.async {
      guard self.journal.live?.id == session else { return }
      if self.uptime-self.lastSample >= 3 {
        let rtt = self.lastRoundTrip.map { String(format:"%.1f",$0*1000) } ?? "?"
        self.append(text+" bridgePulse=\(self.incomingPulses) bridgeProbe=\(self.outgoingProbes) rttMs=\(rtt)",critical:false)
        self.incomingPulses = 0; self.outgoingProbes = 0
        self.lastSample = self.uptime
      }
      let operations = playing ? jobs : []
      for key in Array(self.watch.keys) where key.hasPrefix("job/") && !operations.contains(String(key.dropFirst(4))) {
        self.watch.removeValue(forKey:key); self.reported.remove(key)
      }
      for job in operations { let key = "job/"+job; if self.watch[key] == nil { self.watch[key] = self.uptime } }
    }
  }
  private func resetWatch() { lastSample = 0; nextBridgeProbe = 0; lastRoundTrip = nil; watch.removeAll(); reported.removeAll(); probe = nil; dartProbe = nil }
  private func tick() {
    guard active, journal.live != nil else { return }
    if uptime-lastWrite >= 4 { append("Heartbeat",critical:true) }
    if probe == nil {
      let token = UUID()
      probe = token
      watch["Main Thread"] = uptime
      DispatchQueue.main.async {
        self.queue.async {
          guard self.probe == token else { return }
          self.watch.removeValue(forKey:"Main Thread"); self.reported.remove("Main Thread")
          self.probe = nil
        }
      }
    }
    let latePulse = uptime - (watch["Flutter UI heartbeat"] ?? uptime) >= 4
    if dartReady && dartProbe == nil && (latePulse || uptime >= nextBridgeProbe) {
      outgoingProbes += 1
      let started = uptime
      nextBridgeProbe = started + 30
      let token = UUID()
      dartProbe = token
      watch["Flutter MethodChannel round trip"] = uptime
      DispatchQueue.main.async {
        self.channel?.invokeMethod("ping",arguments:nil) { result in
          let acknowledged = (result as? Bool) == true
          self.queue.async {
            guard self.dartProbe == token else { return }
            guard acknowledged else {
              if self.reported.insert("Flutter MethodChannel round trip").inserted {
                self.append("Flutter MethodChannel probe failed",critical:true)
              }
              self.dartProbe = nil
              return
            }
            self.lastRoundTrip = self.uptime-started
            self.watch.removeValue(forKey:"Flutter MethodChannel round trip")
            self.reported.remove("Flutter MethodChannel round trip"); self.dartProbe = nil
          }
        }
      }
    }
    for (name,start) in watch where uptime-start >= 6 && !reported.contains(name) {
      reported.insert(name)
      let location = name == "Main Thread" ? name+" / "+mainLocation : name
      append("Watchdog: "+location+" wartet seit \(Int(uptime-start)) s",critical:true)
    }
  }

  func didReceive(_ payloads: [MXMetricPayload]) {
    for p in payloads { queue.async { self.metric(p.jsonRepresentation(),kind:"metrics",from:p.timeStampBegin,to:p.timeStampEnd) } }
  }
  func didReceive(_ payloads: [MXDiagnosticPayload]) {
    for p in payloads { queue.async { self.metric(p.jsonRepresentation(),kind:"diagnostics",from:p.timeStampBegin,to:p.timeStampEnd,crashVersion:p.crashDiagnostics?.first?.applicationVersion) } }
  }
  private func metric(_ data: Data, kind: String, from: Date, to: Date, crashVersion: String? = nil) {
    let digest = SHA256.hash(data:data).prefix(12).map { String(format:"%02x",$0) }.joined()
    let file = journal.directory.appendingPathComponent("metric-"+digest+".json")
    guard !FileManager.default.fileExists(atPath:file.path) else { return }
    let candidates = journal.records().filter { $0.started <= to.timeIntervalSince1970 && $0.heartbeat >= from.timeIntervalSince1970 }
    var report: [String:Any] = ["type":kind,"from":from.timeIntervalSince1970,"to":to.timeIntervalSince1970,
      "overlappingSessions":candidates.map { $0.id.uuidString },"originalBytes":data.count]
    if data.count <= 2*1024*1024 { report["payload"] = try? JSONSerialization.jsonObject(with:data) }
    else if data.count <= 12*1024*1024, let compressed = try? (data as NSData).compressed(using:.zlib),
            compressed.length <= 2*1024*1024 {
      report["zlibBase64"] = (compressed as Data).base64EncodedString()
    } else { report["omitted"] = "Payload exceeds local storage limit" }
    if let bytes = try? JSONSerialization.data(withJSONObject:report) { try? bytes.write(to:file,options:.atomic) }
    // MetricKit provides a reporting interval. Preserve ambiguity across sessions.
    if let version = crashVersion {
      let related = candidates.filter {
        $0.metadata["version"] == version || $0.metadata["build"] == version
      }
      if !related.contains(where:{ $0.outcome == "confirmed" }) {
        var record = RallySessionRecord(id:UUID(),metadata:["version":version,"source":"MetricKit"],
          started:from.timeIntervalSince1970,heartbeat:to.timeIntervalSince1970,status:"unknown",outcome:"metricCrash")
        record.needsNotice = true
        record.metricFile = file.lastPathComponent
        record.append("Apple Crash Diagnostic · "+file.lastPathComponent,at:to.timeIntervalSince1970)
        try? journal.save(record)
        DispatchQueue.main.async { RallyDiagnosticUI.showPending() }
      }
    }
    journal.prune()
  }
  func access<T>(_ work: @escaping (RallySessionJournal) throws -> T, then: @escaping (Result<T,Error>)->Void) {
    queue.async {
      let result = Result { try self.journal.flush(); return try work(self.journal) }
      DispatchQueue.main.async { then(result) }
    }
  }
  #if DEBUG
  func simulateExit() {
    queue.async {
      self.journal.live?.status = "active"
      self.append("DEBUG simulated unexpected exit",critical:true)
      exit(0)
    }
  }
  func simulateFlutterError() { channel?.invokeMethod("testFlutterError",arguments:nil) }
  #endif
}
