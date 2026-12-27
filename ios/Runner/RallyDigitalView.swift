import UIKit
import WebKit

@MainActor final class RallyDigitalView: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
  private weak var browser:WKWebView?
  private var finish:(()->Void)?
  private var lastAward = 0.0
  var active:Bool { browser != nil }

  func open(in root:UIView, map:String, onReturn:@escaping ()->Void) -> Bool {
    guard !active, let url=Bundle.main.url(forResource:"index",withExtension:"html",subdirectory:"RallyAssets/Digital") else { return false }
    let config=WKWebViewConfiguration()
    config.websiteDataStore = .nonPersistent()
    let scripts=config.userContentController
    scripts.add(self,name:"rally")
    scripts.addUserScript(WKUserScript(source:"window.rallyMap=JSON.stringify("+map+");",injectionTime:.atDocumentStart,forMainFrameOnly:true))
    let web=WKWebView(frame:root.bounds,configuration:config)
    browser=web
    finish=onReturn
    web.navigationDelegate=self
    web.isOpaque=false
    web.backgroundColor=UIColor(red:0.06,green:0.04,blue:0.14,alpha:1)
    web.scrollView.isScrollEnabled=false
    web.scrollView.contentInsetAdjustmentBehavior = .never
    web.autoresizingMask=[.flexibleWidth,.flexibleHeight]
    web.alpha=0
    root.addSubview(web)
    let exit=UIButton(type:.system)
    exit.setTitle("‹ AR",for:.normal)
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
    web.configuration.userContentController.removeScriptMessageHandler(forName:"rally")
    web.stopLoading()
    let callback=finish
    finish=nil
    callback?()
    UIView.animate(withDuration:0.3,animations:{ web.alpha=0 }) { _ in web.removeFromSuperview() }
  }
}
