import CryptoKit
import Flutter
import UIKit
import WebKit

@MainActor final class RallyDigitalView: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
  private weak var browser:WKWebView?
  private var finish:(()->Void)?
  private var pendingMap: String?
  private var lastAward = 0.0
  var active:Bool { browser != nil }

  func open(in root:UIView, map:String, replay:Bool = false, onReturn:@escaping ()->Void) -> Bool {
    guard !active, let url=Bundle.main.url(forResource:"index",withExtension:"html",subdirectory:"RallyAssets/Digital") else { return false }
    let config=WKWebViewConfiguration()
    config.websiteDataStore = .nonPersistent()
    let scripts=config.userContentController
    scripts.add(self,name:"rally")
    scripts.addUserScript(WKUserScript(source:"window.rallyMap=JSON.stringify("+map+");",injectionTime:.atDocumentStart,forMainFrameOnly:true))
    let web=WKWebView(frame:root.bounds,configuration:config)
    browser=web
    finish=onReturn
    pendingMap = replay ? nil : map
    web.navigationDelegate=self
    web.isOpaque=false
    web.backgroundColor=UIColor(red:0.06,green:0.04,blue:0.14,alpha:1)
    web.scrollView.isScrollEnabled=false
    web.scrollView.contentInsetAdjustmentBehavior = .never
    web.autoresizingMask=[.flexibleWidth,.flexibleHeight]
    web.alpha=0
    root.addSubview(web)
    let exit=UIButton(type:.system)
    exit.setTitle(replay ? "‹ Menü" : "‹ AR",for:.normal)
    exit.tintColor = .white
    exit.backgroundColor=UIColor.black.withAlphaComponent(0.65)
    exit.layer.cornerRadius=14
    exit.translatesAutoresizingMaskIntoConstraints=false
    web.addSubview(exit)
    NSLayoutConstraint.activate([exit.trailingAnchor.constraint(equalTo:web.safeAreaLayoutGuide.trailingAnchor,constant:-8),
      exit.topAnchor.constraint(equalTo:web.safeAreaLayoutGuide.topAnchor,constant:6),
      exit.widthAnchor.constraint(equalToConstant:62),exit.heightAnchor.constraint(equalToConstant:44)])
    exit.addTarget(self,action:#selector(close),for:.touchUpInside)
    UIView.animate(withDuration:0.32) { web.alpha=1 }
    web.loadFileURL(url,allowingReadAccessTo:url.deletingLastPathComponent())
    return true
  }
  func userContentController(_ controller:WKUserContentController,didReceive message:WKScriptMessage) {
    guard let web=browser, message.webView === web, message.frameInfo.isMainFrame,
          web.url?.isFileURL==true, let event=message.body as? String else { return }
    switch event {
    case "ready":
      guard let map = pendingMap else { return }
      pendingMap = nil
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
    case "turbo" where CACurrentMediaTime()-lastAward>2:
      lastAward=CACurrentMediaTime()
      RallyRecords.shared.awardPursuit(150)
      web.evaluateJavaScript("window.rallyScore="+String(RallyWorldPortal.score),completionHandler:nil)
    default: break
    }
  }
  func webViewWebContentProcessDidTerminate(_ webView:WKWebView) { if webView === browser { close() } }
  func webView(_ webView:WKWebView,didFailProvisionalNavigation navigation:WKNavigation!,withError error:Error) {
    if webView === browser { close() }
  }
  @objc func close() {
    guard let web=browser else { return }
    browser=nil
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
    return Self(directory: base.appendingPathComponent("RallyWorlds-v1"))
  }

  func files() throws -> [URL] {
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    return try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
      .filter { $0.pathExtension == "json" }
      .sorted { $0.lastPathComponent < $1.lastPathComponent }
  }

  private struct MapData: Codable {
    let cells: [[Int]]
    let points: Int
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
    let key = SHA256.hash(data: canonical).map { String(format: "%02x", $0) }.joined()
    let existing = try files()
    guard !existing.contains(where: { $0.lastPathComponent.hasSuffix("-"+key+".json") }) else { return }
    let name = String(format: "%08d-", existing.count+1) + key + ".json"
    try JSONEncoder().encode(MapData(cells: cells, points: map.points))
      .write(to: directory.appendingPathComponent(name), options: .atomic)
  }

  func replay(id: String, points: Int) throws -> String {
    guard let file = try files().first(where: { $0.lastPathComponent == id }) else {
      throw CocoaError(.fileNoSuchFile)
    }
    let map = try decode(Data(contentsOf: file))
    let data = try JSONEncoder().encode(MapData(cells: map.cells, points: points))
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
    let channel = FlutterMethodChannel(name: "drivebot/worlds", binaryMessenger: messenger)
    let game = RallyDigitalView()
    channel.setMethodCallHandler { call, reply in
      MainActor.assumeIsolated {
        do {
          switch call.method {
          case "list": reply(try RallyWorldStore.local().files().map(\.lastPathComponent))
          case "open":
            guard let id = call.arguments as? String,
                  let window = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
                    .first(where: { $0.activationState == .foregroundActive })?.windows.first(where: \.isKeyWindow)
            else { reply(false); return }
            let map = try Self.map(for: id, points: RallyWorldPortal.score)
            reply(game.open(in: window, map: map, replay: true, onReturn: {}))
          default: reply(FlutterMethodNotImplemented)
          }
        } catch {
          reply(FlutterError(code: "world", message: error.localizedDescription, details: nil))
        }
      }
    }
  }
}
