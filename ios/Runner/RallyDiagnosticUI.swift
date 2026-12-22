import UIKit
#if DEBUG
import DriveBotJolt
#endif

@preconcurrency @MainActor
enum RallyDiagnosticUI {
  private static var showingNotice = false
  private static var presenter: UIViewController? {
    let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first { $0.activationState == .foregroundActive }
    var vc = scene?.windows.first(where:\.isKeyWindow)?.rootViewController
    while let next = vc?.presentedViewController { vc = next }
    return vc
  }
  private static func present(_ next: UIViewController) {
    guard let vc = presenter else { return }
    if let menu = vc as? UIAlertController, let parent = menu.presentingViewController {
      if menu.isBeingDismissed, let transition = menu.transitionCoordinator {
        transition.animate(alongsideTransition:nil) { _ in parent.present(next,animated:true) }
      } else {
        menu.dismiss(animated:true) { parent.present(next,animated:true) }
      }
    } else { vc.present(next,animated:true) }
  }
  static func showPending() {
    RallyDiagnostics.shared.access({ $0.records().first(where:\.needsNotice) }) { result in
      guard case .success(let report?) = result, !showingNotice, let vc = presenter, vc.viewIfLoaded?.window != nil else { return }
      showingNotice = true
      let id = report.id
      let message = report.outcome == "metricCrash" ? "Apple hat einen verzögerten Absturzbericht bereitgestellt." :
        "Das Spiel wurde beim letzten Mal möglicherweise unerwartet beendet. Ein Diagnosebericht ist verfügbar."
      let alert = UIAlertController(title:"Room Rallye",message:message,preferredStyle:.alert)
      func acknowledge() {
        showingNotice = false
        RallyDiagnostics.shared.access({ store in
          if var r = store.read(id) { r.needsNotice = false; try store.save(r) }
        }) { _ in }
      }
      alert.addAction(UIAlertAction(title:"Diagnosebericht exportieren",style:.default) { _ in acknowledge(); export(id) })
      alert.addAction(UIAlertAction(title:"Weiterspielen",style:.cancel) { _ in acknowledge() })
      vc.present(alert,animated:true)
    }
  }
  static func records() {
    let sheet = UINavigationController(rootViewController:RallyRecordsView(style:.insetGrouped))
    sheet.overrideUserInterfaceStyle = .dark
    sheet.modalPresentationStyle = .fullScreen
    present(sheet)
  }
  static func settings() {
    RallyPressureMonitor.shared.flush()
    RallyDiagnostics.shared.access({ journal in (journal.incidentCount,journal.records().filter(\.isIncident)) }) { result in
      guard case .success(let (total,reports)) = result, let vc = presenter else { return }
      let mb = RallyLog.memoryMB
      let message = "Speicher \(mb) MiB · Maximum \(RallyLog.peakMB) MiB\nNative Speicherwarnungen \(RallyPressureMonitor.shared.received)\nUnerwartete Session-Beendigungen \(total)"
      let menu = UIAlertController(title:"Diagnose & Stabilität",message:message,preferredStyle:.alert)
      menu.addAction(UIAlertAction(title:"Aktuellen Diagnosebericht exportieren",style:.default) { _ in export(nil) })
      if let last = reports.first {
        menu.addAction(UIAlertAction(title:"Letzten Absturzbericht exportieren",style:.default) { _ in export(last.id) })
      }
      menu.addAction(UIAlertAction(title:"Gespeicherte Absturzberichte (\(reports.count))",style:.default) { _ in history(reports) })
      menu.addAction(UIAlertAction(title:"Diagnoseberichte löschen",style:.destructive) { _ in confirmDeletion() })
      #if DEBUG
      menu.addAction(UIAlertAction(title:"Diagnosetests",style:.default) { _ in debugMenu() })
      #endif
      menu.addAction(UIAlertAction(title:"Fertig",style:.cancel))
      vc.present(menu,animated:true)
    }
  }
  private static func history(_ records: [RallySessionSummary]) {
    let alert = UIAlertController(title:"Gespeicherte Absturzberichte",message:records.isEmpty ? "Keine Berichte vorhanden." : "Bericht auswählen.",preferredStyle:.alert)
    for r in records {
      let date = DateFormatter.localizedString(from:Date(timeIntervalSince1970:r.heartbeat),dateStyle:.short,timeStyle:.short)
      alert.addAction(UIAlertAction(title:date+" · "+(r.outcome == "suspected" ? "Vermutet" : "Bestätigt"),style:.default) { _ in
        RallyDiagnostics.shared.access({ $0.read(r.id) }) { result in
          if case .success(let record?) = result { details(record) }
        }
      })
    }
    alert.addAction(UIAlertAction(title:"Schließen",style:.cancel))
    present(alert)
  }
  private static func details(_ record: RallySessionRecord) {
    let native = record.crash?["text"]?.split(separator:"\n").filter {
      $0.contains("Exception Type") || $0.contains("Exception Codes") || $0.contains("Crashed Thread")
    }.joined(separator:"\n") ?? ""
    let lines = record.events.suffix(5).map { String($0.message.prefix(160)) }.joined(separator:"\n")
    let message = [record.metadata["version"].map { "Version "+$0 },record.metadata["build"].map { "Build "+$0 },
                   record.id.uuidString,native,lines].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator:"\n")
    let alert = UIAlertController(title:record.outcome == "suspected" ? "Unerwartetes Ende vermutet" : "Absturz bestätigt",
                                  message:message,preferredStyle:.alert)
    alert.addAction(UIAlertAction(title:"Diagnosebericht exportieren",style:.default) { _ in export(record.id) })
    alert.addAction(UIAlertAction(title:"Schließen",style:.cancel))
    present(alert)
  }
  private static func confirmDeletion() {
    let alert = UIAlertController(title:"Alle Diagnoseberichte löschen?",message:"Die Aufzeichnung der laufenden Spielsession wird fortgesetzt.",preferredStyle:.alert)
    alert.addAction(UIAlertAction(title:"Löschen",style:.destructive) { _ in
      RallyDiagnostics.shared.access({ try $0.clear() }) { result in
        if case .failure(let error) = result { showError(error) }
        else {
          for key in ["DriveBot.lastPhysicsDiagnostic","rally.diagnostics.v1"] { UserDefaults.standard.removeObject(forKey:key) }
        }
      }
    })
    alert.addAction(UIAlertAction(title:"Abbrechen",style:.cancel))
    present(alert)
  }
  private static func showError(_ error: Error) {
    let alert = UIAlertController(title:"Diagnose",message:error.localizedDescription,preferredStyle:.alert)
    alert.addAction(UIAlertAction(title:"Schließen",style:.cancel))
    present(alert)
  }
  static func export(_ id: UUID?) {
    RallyDiagnostics.shared.access({ journal -> URL in
      let record = id == nil ? journal.live : id.flatMap(journal.read)
      guard let record else { throw CocoaError(.fileNoSuchFile) }
      var bundle: [String:Any] = ["session":try JSONSerialization.jsonObject(with:JSONEncoder().encode(record))]

      if id == nil {
        bundle["legacyEvents"] = UserDefaults.standard.stringArray(forKey:"rally.diagnostics.v1")
        if let summary = journal.records().first(where:{ $0.outcome == "Dart diagnostic" }), let outside = journal.read(summary.id) {
          bundle["outsideGameErrors"] = try JSONSerialization.jsonObject(with:JSONEncoder().encode(outside))
        }
        bundle["previousPhysicsDiagnostic"] = UserDefaults.standard.string(forKey:"DriveBot.lastPhysicsDiagnostic")
        bundle["previousPlacement"] = UserDefaults.standard.string(forKey:"DriveBot.placementStage")
      }
      let out = RallySessionJournal.exportURL
      var header = try JSONSerialization.data(withJSONObject:bundle)
      header.removeLast() // Replace the closing brace with the streamed payload array.
      header.append(contentsOf:",\"metricKit\":[".utf8)
      try header.write(to:out,options:.atomic)
      let stream = try FileHandle(forWritingTo:out)
      defer { try? stream.close() }
      try stream.seekToEnd()
      for (index,metric) in journal.files(prefix:"metric-").enumerated() {
        if index > 0 { try stream.write(contentsOf:Data([44])) }
        try stream.write(contentsOf:Data(contentsOf:metric,options:.mappedIfSafe))
      }
      try stream.write(contentsOf:Data("]}".utf8))
      return out
    }) { result in
      switch result {
      case .failure(let error): showError(error)
      case .success(let file):
        guard let vc = presenter else { return }
        let share = UIActivityViewController(activityItems:[file],applicationActivities:nil)
        let anchor: UIView = vc.view.window ?? vc.view
        share.popoverPresentationController?.sourceView = anchor
        share.popoverPresentationController?.sourceRect = CGRect(origin:CGPoint(x:anchor.bounds.midX,y:anchor.bounds.midY),size:.zero)
        share.completionWithItemsHandler = { _,_,_,_ in try? FileManager.default.removeItem(at:file) }
        present(share)
      }
    }
  }
  #if DEBUG
  private static func debugMenu() {
    let alert = UIAlertController(title:"Diagnosetests · Debug",message:"Crash und simulierter Abbruch beenden den Prozess.",preferredStyle:.alert)
    let tests: [(String,()->Void)] = [
      ("Test-Crash",{ abort() }),
      ("Flutter-Fehler",{ RallyDiagnostics.shared.simulateFlutterError() }),
      ("Speicherwarnung",{ NotificationCenter.default.post(name:UIApplication.didReceiveMemoryWarningNotification,object:nil) }),
      ("Physikfehler",{
        let invalid = DBJoltVehicleState()
        invalid.success = true
        if case .failure(let error) = SerializedJoltWorld.decode(invalid) {
          let report = PhysicsDiagnostics.make(vehicleID:"debug",error:error,failure:error as? PhysicsFailure,
                                               lastSuccessfulOperation:"debug.inject")
          PhysicsDiagnostics.save(report)
        }
      }),
      ("Unerwartetes Ende",{ RallyDiagnostics.shared.simulateExit() }),
      ("Main Thread 10 s blockieren",{ Thread.sleep(forTimeInterval:10) })]
    for (label,test) in tests { alert.addAction(UIAlertAction(title:label,style:.destructive) { _ in test() }) }
    alert.addAction(UIAlertAction(title:"Abbrechen",style:.cancel))
    present(alert)
  }
  #endif
}
