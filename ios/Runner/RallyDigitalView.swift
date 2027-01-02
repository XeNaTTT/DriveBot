import CryptoKit
import CoreMotion
import Flutter
import UIKit
import WebKit

// A pickup identifies a bill, never an amount. The sequence survives map
// changes within this web view and starts over with a new wallet session.
struct RallyDigitalBills {
  private let session = UUID().uuidString
  private var last = 0

  mutating func collect(_ event: String, credit: (String, Int) -> Bool) -> Bool {
    guard event.hasPrefix("bill:"), let number = Int(event.dropFirst(5)),
          number == last + 1, credit("bill-\(session)-\(number)", 50) else { return false }
    last = number
    return true
  }
}

@MainActor final class RallyDigitalView: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
  // Portal runs reuse the AR motion stream. Only garage launches need a sensor owner.
  private var garageMotion: CMMotionManager?
  private var neutral: Double?
  private var orientation: UIInterfaceOrientation = .unknown
  private var sending = false
  private var sequence = 0

  func steer(_ gravity: CMAcceleration) {
    guard let web = browser, pendingMap == nil, !sending,
          let scene = web.window?.windowScene, scene.activationState == .foregroundActive else { return }
    if orientation != scene.interfaceOrientation {
      orientation = scene.interfaceOrientation
      neutral = nil
    }
    let raw = SteeringInput.landscape(gravity, orientation:orientation)
    guard raw.isFinite else { return }
    if neutral == nil { neutral = raw }
    let value = SteeringInput.normalizedTilt(raw - (neutral ?? raw))
    sequence += 1
    sending = true
    web.evaluateJavaScript("window.rallyTilt=\(value);window.rallyMotionFrame=\(sequence)") { [weak self,weak web] _,_ in
      guard let self, let web, self.browser === web else { return }
      self.sending = false
    }
  }

  private func startGarageMotion() {
    let source = CMMotionManager()
    guard source.isDeviceMotionAvailable else { return }
    garageMotion = source
    source.deviceMotionUpdateInterval = 1.0/60
    source.startDeviceMotionUpdates(to:.main) { [weak self] sample,_ in
      if let sample { self?.steer(sample.gravity) }
    }
  }

  private weak var loading: UIImageView?
  private weak var meter: UIProgressView?
  private func showLoading(_ web: WKWebView, folder: URL) {
    let cover = UIImageView(frame:web.bounds)
    cover.autoresizingMask = [.flexibleWidth,.flexibleHeight]
    cover.contentMode = .scaleAspectFill
    cover.clipsToBounds = true
    cover.backgroundColor = ComicControls.ink
    cover.image = UIImage(contentsOfFile:folder.appendingPathComponent("sunset.jpg").path)
    cover.isUserInteractionEnabled = true
    web.addSubview(cover)
    let bar = UIProgressView(progressViewStyle:.bar)
    bar.translatesAutoresizingMaskIntoConstraints = false
    bar.progressTintColor = ComicControls.mint
    bar.trackTintColor = ComicControls.ink
    bar.transform = CGAffineTransform(scaleX:1,y:5)
    bar.accessibilityLabel = "Digitale Welt laden"
    cover.addSubview(bar)
    NSLayoutConstraint.activate([
      bar.widthAnchor.constraint(equalTo:cover.widthAnchor,multiplier:0.62),
      bar.centerXAnchor.constraint(equalTo:cover.centerXAnchor),
      bar.bottomAnchor.constraint(equalTo:cover.safeAreaLayoutGuide.bottomAnchor,constant:-28)])
    loading = cover
    meter = bar
  }
  private weak var browser:WKWebView?
  private var finish:(()->Void)?
  private static var campaignKey:String { RRSlots.key("room_rallye.digital.campaign.v1") }
  private static let campaignRewards = [500, 800, 1200, 1500, 2000, 5000]
  private var crossing=RallyStoryCrossing()
  private var timeout:DispatchWorkItem?
  private var saving=false
  private var pendingMap: String?
  private static let shops: [RallyItem] = [.nos,.motorcycle,.siren,.wings,.rocket]
  private var buy: ((RallyItem)->Bool)?
  private var confiscate: (() -> Void)?
  private var lastArrest = 0
  private var bills = RallyDigitalBills()
  private var credit: ((String,Int)->Bool)?
  private var progress: RallyMissionProgressStore?
  private var rewards: RallyMissionRewards?
  private var job: (id: String, kind: String, start: Double)?
  private var lastAward = 0.0
  func showStandings(_ summary: String) {
    guard let data = try? JSONEncoder().encode(summary) else { return }
    browser?.evaluateJavaScript("window.gpStandings="+String(decoding:data,as:UTF8.self),completionHandler:nil)
  }
  var grandPrixEvent: ((String)->Void)?
  var active:Bool { browser != nil }

  func open(in root: UIView, map: String, archiveMap: String? = nil, replay: Bool = false, vehicle: String,
            progress: RallyMissionProgressStore, inventory: RallyInventory,
            storySpeed:Float? = nil, storyYaw:Float = 0, arrival:(()->Void)? = nil,
            buy: @escaping (RallyItem) -> Bool, credit: @escaping (String,Int) -> Bool,
            confiscate: @escaping () -> Void, onReturn: @escaping () -> Void) -> Bool {
    guard !active, let url=Bundle.main.url(forResource:"index",withExtension:"html",subdirectory:"RallyAssets/Digital") else { return false }
    let config=WKWebViewConfiguration()
    self.progress = progress
    rewards = RallyMissionRewards(progress: progress)
    self.buy = buy
    self.confiscate = confiscate
    lastArrest = 0
    bills = RallyDigitalBills()
    self.credit = credit
    job = nil
    guard let payload = Self.payload(map:map,vehicle:vehicle,progress:progress,inventory:inventory,storySpeed:storySpeed,storyYaw:storyYaw)
    else { return false }
    config.websiteDataStore = .nonPersistent()
    let scripts=config.userContentController
    scripts.add(self,name:"rally")
    let saved = UserDefaults.standard.data(forKey: Self.campaignKey) ?? Data("{}".utf8)
    let encoded = saved.base64EncodedString()
    scripts.addUserScript(WKUserScript(source: "window.rallyCampaign=atob('"+encoded+"');",
                                       injectionTime: .atDocumentStart, forMainFrameOnly: true))
    scripts.addUserScript(WKUserScript(source:"window.rallyMap=JSON.stringify("+payload+");",
      injectionTime:.atDocumentStart,forMainFrameOnly:true))
    let web=WKWebView(frame:root.bounds,configuration:config)
    crossing.arrival = storySpeed == nil ? nil : arrival
    browser=web
    finish=onReturn
    pendingMap = archiveMap ?? map
    saving = !replay
    web.navigationDelegate=self
    web.isOpaque=false
    web.backgroundColor=UIColor(red:0.06,green:0.04,blue:0.14,alpha:1)
    web.scrollView.isScrollEnabled=false
    web.isMultipleTouchEnabled = true
    web.scrollView.isMultipleTouchEnabled = true
    web.scrollView.contentInsetAdjustmentBehavior = .never
    web.autoresizingMask=[.flexibleWidth,.flexibleHeight]
    web.alpha=0
    root.addSubview(web)
    showLoading(web,folder:url.deletingLastPathComponent())
    let exit=UIButton(type:.system)
    exit.setTitle(replay ? "‹ Menü" : "‹ AR",for:.normal)
    exit.tintColor = .white
    exit.titleLabel?.font = ComicControls.lettering(14)
    exit.backgroundColor = ComicControls.ink.withAlphaComponent(0.94)
    ComicControls.outline(exit, radius:16, edge:.white)
    exit.translatesAutoresizingMaskIntoConstraints=false
    web.addSubview(exit)
    NSLayoutConstraint.activate([exit.trailingAnchor.constraint(equalTo:web.safeAreaLayoutGuide.trailingAnchor,constant:-8),
      exit.topAnchor.constraint(equalTo:web.safeAreaLayoutGuide.topAnchor,constant:6),
      exit.widthAnchor.constraint(equalToConstant:62),exit.heightAnchor.constraint(equalToConstant:44)])
    exit.addTarget(self,action:#selector(close),for:.touchUpInside)
    UIView.animate(withDuration:0.32) { web.alpha=1 }
    let watchdog=DispatchWorkItem { [weak self,weak web] in
      if let web, self?.browser === web, self?.pendingMap != nil { self?.close() }
    }
    timeout=watchdog
    DispatchQueue.main.asyncAfter(deadline:.now()+35,execute:watchdog)
    web.loadFileURL(url,allowingReadAccessTo:url.deletingLastPathComponent())
    return true
  }
  static func payload(map: String, vehicle: String, progress: RallyMissionProgressStore,
                      inventory: RallyInventory,storySpeed:Float? = nil, storyYaw:Float = 0) -> String? {
    guard var result = (try? JSONSerialization.jsonObject(with: Data(map.utf8))) as? [String:Any]
    else { return nil }
    let profiles = ["sport","offroad","compact","pickup","sedan","convertible","motorcycle"]
    result["vehicle"] = profiles.contains(vehicle) ? vehicle : "sport"
    if let speed=storySpeed, speed.isFinite {
      result["story"] = ["chapter":1,"energy":100,"speed":min(26,max(2,speed*130)),
        "yaw":storyYaw,"wings":inventory.wings,"siren":inventory.sirenActive,
        "nos":min(1,max(0,inventory.remaining/10))] as [String:Any]
    }
    result["entryYaw"] = storyYaw
    result["cash"] = inventory.cash
    result["gear"] = shops.indices.filter { inventory.collected.contains(shops[$0]) }
    result["levels"] = levels(progress)
    let catalog: [[String:Any]] = RallyMissionCatalog.all.map { def in
      ["id":def.id, "title":def.title, "kind":def.kind.rawValue, "stars":def.wantedStars,
       "reward":def.baseReward, "level":def.requiredGiverLevel, "giver":def.giverID.rawValue]
    }
    result["catalog"] = catalog
    guard let data = try? JSONSerialization.data(withJSONObject: result) else { return nil }
    return String(decoding:data,as:UTF8.self)
  }

  private static func levels(_ progress: RallyMissionProgressStore) -> [String:Int] {
    Dictionary(uniqueKeysWithValues: RallyMissionGiverID.allCases.map {
      ($0.rawValue, progress.level(for: $0))
    })
  }

  func userContentController(_ controller:WKUserContentController,didReceive message:WKScriptMessage) {
    guard let web=browser, message.webView === web, message.frameInfo.isMainFrame,
          web.url?.isFileURL==true, let event=message.body as? String else { return }
    if event == "ready" || event.hasPrefix("gp:") { grandPrixEvent?(event) }
    if event.hasPrefix("load:"), pendingMap != nil, let percent = Int(event.dropFirst(5)), (0...95).contains(percent) {
      meter?.setProgress(Float(percent)/100,animated:true)
      return
    }
    if event.hasPrefix("bill:") {
      guard pendingMap == nil, let credit, bills.collect(event, credit:credit) else { return }
      let cash = RallyInventory.starter().cash
      web.evaluateJavaScript("window.rallyCash=\(cash)",completionHandler:nil)
      return
    }
    if event.hasPrefix("arrest:"), let id = Int(event.dropFirst(7)), id>lastArrest, pendingMap == nil {
      lastArrest=id
      job=nil
      confiscate?()
      RallyRecords.shared.deductArrestPenalty()
      web.evaluateJavaScript("window.rallyScore=\(RallyWorldPortal.score);window.rallyCash=0;window.rallyPurchase=-1;window.rallyMap=JSON.stringify({...JSON.parse(window.rallyMap),gear:[]})",completionHandler:nil)
      return
    }
    if event.hasPrefix("buy:") {
      let items = Self.shops
      guard let index = Int(event.dropFirst(4)), items.indices.contains(index),
            buy?(items[index]) == true else { return }
      let cash = RallyInventory.starter().cash
      web.evaluateJavaScript("""
        (() => {
          window.rallyCash=\(cash);
          window.rallyPurchase=\(index);
          const map=JSON.parse(window.rallyMap);
          map.gear.push(\(index));
          window.rallyMap=JSON.stringify(map);
        })()
        """,completionHandler:nil)
      return
    }
    if event.hasPrefix("job:") {
      let kind = String(event.dropFirst(4))
      job = (UUID().uuidString, kind, CACurrentMediaTime())
      return
    }
    if event.hasPrefix("done:"), let active = job {
      job = nil
      let info = event.split(separator: ":")
      guard info.count == 3, String(info[1]) == active.kind,
            CACurrentMediaTime()-active.start >= 1 else { return }
      if let kind = RallyWorldEventKind(rawValue:active.kind), let credit {
        let encounter = RallyWorldEvent(id:UUID(), rewardID:active.id, kind:kind,
          position:.zero, reward:kind.reward, expiresAtActiveTime:55, interactionRadius:0.065)
        guard let record = rewards?.payoutWorldEvent(event:encounter,credit:credit) else { return }
        RallyRecords.shared.awardPursuit(record.totalAmount)
        let cash = RallyInventory.starter().cash
        web.evaluateJavaScript("window.rallyScore=\(RallyWorldPortal.score);window.rallyCash=\(cash)",completionHandler:nil)
        return
      }
      guard let definition = RallyMissionCatalog.template(id: active.kind), let progress, let credit,
            progress.level(for: definition.giverID) >= definition.requiredGiverLevel else { return }
      let bonus = info[2] == "clean" ? definition.bonusReward : 0
      let result = RallyMissionResult(missionID: UUID(), definition: definition,
        giver: RallyMissionGiver.giver(for: definition.giverID), succeeded: true,
        message: definition.title, failureReason: nil, baseReward: definition.baseReward,
        bonusReward: bonus, bonusLabel: nil, penaltyAmount: 0, totalReward: definition.baseReward+bonus,
        cosmeticUnlockedID: definition.cosmeticRewardID, canRetry: false, isWorldEvent: false)
      guard let record = rewards?.payoutMission(result:result,rewardID:active.id,credit:credit) else { return }
      progress.recordCompletion(definition:definition,cosmeticID:record.cosmeticID)
      RallyRecords.shared.awardPursuit(record.totalAmount)
      let cash = RallyInventory.starter().cash
      guard let data = try? JSONSerialization.data(withJSONObject: Self.levels(progress)) else { return }
      let updated = String(decoding:data,as:UTF8.self)
      web.evaluateJavaScript("window.rallyScore=\(RallyWorldPortal.score);window.rallyCash=\(cash);window.rallyLevels=JSON.stringify(\(updated))",completionHandler:nil)
      return
    }
    switch event {
    case "calibrate": neutral = nil
    case "ready":
      timeout?.cancel(); timeout=nil
      crossing.ready()
      guard let map = pendingMap else { return }
      pendingMap = nil
      meter?.setProgress(1,animated:true)
      if let cover = loading {
        cover.isUserInteractionEnabled = false
        UIView.animate(withDuration:0.24,animations:{ cover.alpha=0 }) { _ in cover.removeFromSuperview() }
      }
      guard saving else { startGarageMotion(); return }
      do { try RallyWorldStore.local().save(map) } catch {
        let notice = UILabel()
        notice.text = " Welt konnte nicht gespeichert werden "
        notice.textColor = .white
        notice.backgroundColor = .black
        notice.sizeToFit()
        notice.center = web.center
        web.addSubview(notice)
        DispatchQueue.main.asyncAfter(deadline: .now()+4) { notice.removeFromSuperview() }
      }
    case "back": close()
    case let payload where payload.hasPrefix("campaign:"):
      saveCampaign(Data(payload.dropFirst(9).utf8), web: web)
    case "turbo" where CACurrentMediaTime()-lastAward>2:
      lastAward=CACurrentMediaTime()
      RallyRecords.shared.awardPursuit(150)
      web.evaluateJavaScript("window.rallyScore="+String(RallyWorldPortal.score),completionHandler:nil)
    default: break
    }
  }
  private func saveCampaign(_ bytes: Data, web: WKWebView) {
    guard bytes.count <= 16384,
          let state = (try? JSONSerialization.jsonObject(with: bytes)) as? [String: Any],
          state["version"] as? Int == 1,
          let stars = state["stars"] as? [String: Int],
          stars.count <= Self.campaignRewards.count,
          (0..<stars.count).allSatisfy({ (1...3).contains(stars[String($0)] ?? 0) }),
          state["records"] is [String: Double], state["resume"] is [String: Any] else { return }
    let defaults = UserDefaults.standard
    var old = [String: Int]()
    if let prior = defaults.data(forKey: Self.campaignKey),
       let decoded = (try? JSONSerialization.jsonObject(with: prior)) as? [String: Any] {
      old = decoded["stars"] as? [String: Int] ?? [:]
    }
    guard stars.count <= old.count + 1,
          old.allSatisfy({ (stars[$0.key] ?? 0) >= $0.value }) else { return }
    defaults.set(bytes, forKey: Self.campaignKey)
    if stars.count > old.count {
      RallyRecords.shared.awardPursuit(Self.campaignRewards[old.count])
      web.evaluateJavaScript("window.rallyScore="+String(RallyWorldPortal.score),completionHandler:nil)
    }
  }

  func webViewWebContentProcessDidTerminate(_ webView:WKWebView) { if webView === browser { close() } }
  func webView(_ webView:WKWebView,didFailProvisionalNavigation navigation:WKNavigation!,withError error:Error) {
    if webView === browser { close() }
  }
  func webView(_ webView:WKWebView,didFail navigation:WKNavigation!,withError error:Error) {
    if webView === browser { close() }
  }
  @objc func close() {
    guard let web=browser else { return }
    timeout?.cancel(); timeout=nil; crossing.close()
    garageMotion?.stopDeviceMotionUpdates()
    garageMotion=nil; sending=false; neutral=nil
    browser=nil
    grandPrixEvent=nil
    confiscate=nil
    credit=nil
    progress=nil
    rewards=nil
    buy=nil
    job=nil
    pendingMap = nil
    web.configuration.userContentController.removeScriptMessageHandler(forName:"rally")
    web.stopLoading()
    let callback=finish
    finish=nil
    callback?()
    UIView.animate(withDuration:0.3,animations:{ web.alpha=0 }) { _ in web.removeFromSuperview() }
  }
}

struct RallyWorldStore {
  let directory: URL

  static func local() throws -> Self {
    let base = try FileManager.default.url(for: .applicationSupportDirectory,
      in: .userDomainMask, appropriateFor: nil, create: true)
    return Self(directory: base.appendingPathComponent(RRSlots.key("RallyWorlds-v1")))
  }

  func files() throws -> [URL] {
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    var folder = directory
    var flags = URLResourceValues()
    flags.isExcludedFromBackup = true
    try folder.setResourceValues(flags)
    return try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
      .filter { $0.pathExtension == "json" }
      .sorted { $0.lastPathComponent < $1.lastPathComponent }
  }

  struct MapData: Codable {
    let cells: [[Int]]
    let points: Int
    var surfaces: [RallySurface]? = nil
    var worldID: UUID? = nil
    var floorPhoto: String? = nil
  }

  private func decode(_ data: Data) throws -> MapData {
    let map = try JSONDecoder().decode(MapData.self, from: data)
    guard map.cells.contains([0,0]), map.cells.allSatisfy({ $0.count == 2 }) else {
      throw CocoaError(.fileReadCorruptFile)
    }
    return map
  }

  func save(_ source: String) throws {
    let map = try decode(Data(source.utf8))
    // Compare geometry independently of dictionary iteration and the current score.
    // Keep the original order on disk because it determines landmark placement.
    let cells = Array(map.cells.prefix(8192))
    let canonical = try JSONEncoder().encode(cells.sorted { $0.lexicographicallyPrecedes($1) })
    let key = map.worldID?.uuidString ?? SHA256.hash(data: canonical).map { String(format: "%02x", $0) }.joined()
    let existing = try files()
    let saved = existing.first { $0.lastPathComponent.hasSuffix("-"+key+".json") }
    if saved != nil && map.surfaces == nil { return }
    let name = String(format: "%08d-", existing.count+1) + key + ".json"
    var file = saved ?? directory.appendingPathComponent(name)
    try JSONEncoder().encode(MapData(cells: cells, points: map.points, surfaces: map.surfaces, worldID: map.worldID, floorPhoto: map.floorPhoto))
      .write(to: file, options: [.atomic,.completeFileProtection])
    var flags = URLResourceValues()
    flags.isExcludedFromBackup = true
    try file.setResourceValues(flags)
  }

  func replay(id: String, points: Int) throws -> String {
    guard let file = try files().first(where: { $0.lastPathComponent == id }) else {
      throw CocoaError(.fileNoSuchFile)
    }
    let map = try decode(Data(contentsOf: file))
    let data = try JSONEncoder().encode(MapData(cells: map.cells, points: points, surfaces: map.surfaces, floorPhoto: map.floorPhoto))
    return String(decoding: data, as: UTF8.self)
  }
}

@MainActor enum RallyWorldMenu {
  static func map(for id: String, points: Int) throws -> String {
    if id == "living-room" {
      let payload = try JSONSerialization.data(withJSONObject: ["preset": id, "points": points])
      return String(decoding: payload, as: UTF8.self)
    }
    return try RallyWorldStore.local().replay(id: id, points: points)
  }

  static func connect(_ messenger: FlutterBinaryMessenger) {
    let cup = FlutterMethodChannel(name:"drivebot/grandprix",binaryMessenger:messenger)
    cup.setMethodCallHandler { call,reply in
      MainActor.assumeIsolated {
        guard call.method == "status" else { reply(FlutterMethodNotImplemented); return }
        do { reply(try GrandPrixController.garageTitle()) }
        catch { reply(FlutterError(code:"campaign",message:"Spielstand nicht lesbar",details:nil)) }
      }
    }
    let channel = FlutterMethodChannel(name: "drivebot/worlds", binaryMessenger: messenger)
    let game = RallyDigitalView()
    channel.setMethodCallHandler { call, reply in
      MainActor.assumeIsolated {
        do {
          switch call.method {
          case "slots":
            RallyRecords.shared.flush()
            reply(RRSlots.ids.enumerated().map { index, id in
              ["id":id, "title":"Spiel \(index+1) · \(RRSlots.score(id)) Punkte",
               "active":id == RRSlots.current ? "yes" : "no"]
            })
          case "newGame":
            reply(!game.active && RRSlots.activate(nil))
          case "switchGame":
            guard !game.active, let id = call.arguments as? String else { reply(false); return }
            reply(RRSlots.activate(id))
          case "list": reply(try RallyWorldStore.local().files().map(\.lastPathComponent))
          case "open":
            let options = call.arguments as? [String:String]
            guard let id = options?["id"] ?? (call.arguments as? String),
                  let window = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
                    .first(where: { $0.activationState == .foregroundActive })?.windows.first(where: \.isKeyWindow)
            else { reply(false); return }
            let map = try Self.map(for: id, points: RallyWorldPortal.score)
            var inventory = RallyInventory.starter()
            reply(game.open(in: window, map: map, replay: true, vehicle: options?["vehicle"] ?? "sport",
              progress: RallyMissionProgressStore(), inventory: inventory, buy: { inventory.purchase($0) }, credit: { inventory.awardMission(id:$0,amount:$1) }, confiscate: { inventory.confiscate() }, onReturn: {}))
          default: reply(FlutterMethodNotImplemented)
          }
        } catch {
          reply(FlutterError(code: "world", message: error.localizedDescription, details: nil))
        }
      }
    }
  }
}
