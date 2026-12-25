import UIKit
import WebKit
import UniformTypeIdentifiers

class ViewController: UIViewController, WKUIDelegate, WKNavigationDelegate {

    var webView: WKWebView!
    private var bridgeHandler: BridgeHandler!
    private var pendingCustomerId: String?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 0.106, green: 0.227, blue: 0.420, alpha: 1.0)

        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true

        webView = WKWebView(frame: view.bounds, configuration: config)
        webView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        webView.uiDelegate = self
        webView.navigationDelegate = self
        webView.isOpaque = false
        webView.backgroundColor = UIColor(red: 0.957, green: 0.965, blue: 0.980, alpha: 1.0)
        view.addSubview(webView)

        bridgeHandler = BridgeHandler(viewController: self)
        webView.configuration.userContentController.add(bridgeHandler, name: "iosBridge")

        NotificationCenter.default.addObserver(self, selector: #selector(onOpenCustomerNotification(_:)), name: NSNotification.Name("OpenCustomerFromPush"), object: nil)

        if let url = Bundle.main.url(forResource: "index", withExtension: "html") {
            webView.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        }
    }

    deinit {
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "iosBridge")
        NotificationCenter.default.removeObserver(self)
    }

    @objc private func onOpenCustomerNotification(_ note: Notification) {
        if let cid = note.userInfo?["customerId"] as? String {
            openCustomer(cid: cid)
        }
    }

    func openCustomer(cid: String) {
        pendingCustomerId = cid
        flushPendingCustomer()
    }

    private func flushPendingCustomer() {
        guard let cid = pendingCustomerId else { return }
        pendingCustomerId = nil
        webView.evaluateJavaScript("if(window.__openCustomer){window.__openCustomer(\(jsQuote(cid)));}", completionHandler: nil)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            self?.flushPendingCustomer()
        }
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if let url = navigationAction.request.url, let scheme = url.scheme?.lowercased() {
            if scheme == "tel" || scheme == "mailto" || scheme == "sms" {
                if UIApplication.shared.canOpenURL(url) {
                    UIApplication.shared.open(url, options: [:], completionHandler: nil)
                }
                decisionHandler(.cancel)
                return
            }
            if scheme == "http" || scheme == "https" {
                UIApplication.shared.open(url, options: [:], completionHandler: nil)
                decisionHandler(.cancel)
                return
            }
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        let ac = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        ac.addAction(UIAlertAction(title: "知道了", style: .default) { _ in completionHandler() })
        present(ac, animated: true)
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        let ac = UIAlertController(title: "请确认", message: message, preferredStyle: .alert)
        ac.addAction(UIAlertAction(title: "取消", style: .cancel) { _ in completionHandler(false) })
        ac.addAction(UIAlertAction(title: "确定", style: .default) { _ in completionHandler(true) })
        present(ac, animated: true)
    }

    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping ([URL]?) -> Void) {
        let types: [UTType] = [.json, .text, .data]
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: true)
        picker.allowsMultipleSelection = false
        let delegate = PickerDelegate { urls in completionHandler(urls) }
        objc_setAssociatedObject(picker, &PickerDelegate.key, delegate, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        picker.delegate = delegate
        present(picker, animated: true)
    }
}

func jsQuote(_ s: String) -> String {
    guard let data = try? JSONSerialization.data(withJSONObject: [s], options: []),
          let arr = String(data: data, encoding: .utf8) else {
        return "\"\""
    }
    // ["..."] -> "..."
    let start = arr.index(arr.startIndex, offsetBy: 1)
    let end = arr.index(arr.endIndex, offsetBy: -1)
    return String(arr[start..<end])
}

private class PickerDelegate: NSObject, UIDocumentPickerDelegate {
    static var key: UInt8 = 0
    let callback: ([URL]?) -> Void
    init(callback: @escaping ([URL]?) -> Void) { self.callback = callback }
    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) { callback(urls) }
    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { callback(nil) }
}
