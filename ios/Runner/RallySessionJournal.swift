import Foundation

struct RallySessionRecord: Codable {
  struct Event: Codable { let time: Double; let message: String }
  var id: UUID
  var metadata: [String:String]
  var started: Double
  var heartbeat: Double
  var status: String
  var outcome: String?
  var needsNotice = false
  var events: [Event] = []
  var crash: [String:String]?
  var metricFile: String?


  mutating func append(_ message: String, at now: Double) {
    heartbeat = now
    events.removeAll { $0.time < now-120 }
    if events.count >= 512 { events.removeFirst(events.count-511) }
    events.append(Event(time:now,message:String(message.prefix(4096))))
  }
}

// Listings skip the native stacks and event arrays. Load one full report on demand.
struct RallySessionSummary: Decodable {
  let id: UUID
  let metadata: [String:String]
  let started, heartbeat: Double
  let outcome: String?
  let metricFile: String?
  let needsNotice: Bool
  var isIncident: Bool { ["confirmed","suspected","metricCrash"].contains(outcome ?? "") }
}

// Owned by one serial queue. A record is replaced atomically, including its status.
final class RallySessionJournal {
  static let exportURL = FileManager.default.temporaryDirectory.appendingPathComponent("Room-Rallye-Diagnose.json")
  let directory: URL
  private let fm = FileManager.default
  var live: RallySessionRecord?
  private let encoder = JSONEncoder()
  init(directory: URL) { self.directory = directory }
  func prepare() throws {
    try fm.createDirectory(at:directory,withIntermediateDirectories:true)
    var url = directory, values = URLResourceValues()
    values.isExcludedFromBackup = true
    try url.setResourceValues(values)
  }
  func url(_ id: UUID) -> URL { directory.appendingPathComponent(id.uuidString+".json") }
  func read(_ id: UUID) -> RallySessionRecord? {
    guard let bytes = try? Data(contentsOf:url(id)) else { return nil }
    return try? JSONDecoder().decode(RallySessionRecord.self,from:bytes)
  }
  func save(_ record: RallySessionRecord) throws {
    try encoder.encode(record).write(to:url(record.id),options:.atomic)
  }
  func files(prefix: String = "") -> [URL] {
    let files = (try? fm.contentsOfDirectory(at:directory,includingPropertiesForKeys:[.contentModificationDateKey])) ?? []
    return files.filter { prefix.isEmpty ? UUID(uuidString:$0.deletingPathExtension().lastPathComponent) != nil :
      $0.lastPathComponent.hasPrefix(prefix) }.sorted {
      modified($0) > modified($1)
    }
  }
  private func modified(_ f: URL) -> Date { (try? f.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate) ?? .distantPast }
  func prune() {
    let archived = records().filter { $0.id != live?.id }
    let incident = archived.filter(\.isIncident)
    let routine = archived.filter { !$0.isIncident }
    for r in Array(incident.dropFirst(8))+Array(routine.dropFirst(6)) { try? fm.removeItem(at:url(r.id)) }
    let retained = Set(incident.prefix(8).compactMap(\.metricFile))
    for f in files(prefix:"metric-").dropFirst(12) where !retained.contains(f.lastPathComponent) { try? fm.removeItem(at:f) }
  }
  func records() -> [RallySessionSummary] {
    files().compactMap { file -> RallySessionSummary? in
      guard let data = try? Data(contentsOf:file,options:.mappedIfSafe) else { return nil }
      return try? JSONDecoder().decode(RallySessionSummary.self,from:data)
    }.sorted { $0.heartbeat > $1.heartbeat }
  }
  func finishInterruptedSessions() throws {
    for summary in records() where summary.outcome == nil {
      guard var record = read(summary.id) else { continue }
      record.outcome = record.status == "active" ? "suspected" : "lifecycle"
      record.needsNotice = record.outcome == "suspected"
      try save(record)
    }
  }
  func begin(id: UUID, metadata: [String:String], active: Bool, now: Double) throws {
    try close(at:now)
    live = RallySessionRecord(id:id,metadata:metadata,started:now,heartbeat:now,status:active ? "active" : "inactive")
    live?.append("Spiel geöffnet",at:now)
    try flush()
    prune()
  }
  func close(at now: Double) throws {
    guard var record = live else { return }
    record.append("Spiel verlassen",at:now)
    record.status = "closed"
    record.outcome = "normal"
    try save(record)
    live = nil
  }
  func flush() throws { if let live { try save(live) } }
  private struct IncidentCount: Codable {
    var total = 0
    var recent: [UUID] = []
  }
  private var countURL: URL { directory.appendingPathComponent("incident-count.json") }
  private func counter() -> IncidentCount {
    (try? JSONDecoder().decode(IncidentCount.self,from:Data(contentsOf:countURL))) ?? IncidentCount()
  }
  var incidentCount: Int { counter().total }
  func countIncidents() throws {
    var count = counter()
    let fresh = records().filter { ["suspected","confirmed"].contains($0.outcome ?? "") && !count.recent.contains($0.id) }
    guard !fresh.isEmpty else { return }
    count.total += fresh.count
    count.recent = Array((count.recent+fresh.map(\.id)).suffix(32))
    try encoder.encode(count).write(to:countURL,options:.atomic)
  }
  func clear() throws {
    if fm.fileExists(atPath:Self.exportURL.path) { try fm.removeItem(at:Self.exportURL) }
    if fm.fileExists(atPath:countURL.path) { try fm.removeItem(at:countURL) }
    for f in files()+files(prefix:"metric-") { try fm.removeItem(at:f) }
    live?.events.removeAll()
    try flush()
  }
}
