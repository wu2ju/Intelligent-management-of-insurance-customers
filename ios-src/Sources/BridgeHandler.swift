import UIKit
import WebKit
import UserNotifications
import EventKit
import EventKitUI

class BridgeHandler: NSObject, WKScriptMessageHandler, EKEventEditViewDelegate {

    private weak var viewController: ViewController?
    private let eventStore = EKEventStore()

    init(viewController: ViewController) {
        self.viewController = viewController
        super.init()
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == "iosBridge",
              let body = message.body as? [String: Any],
              let action = body["action"] as? String else { return }

        switch action {
        case "scheduleAlarm":
            scheduleAlarm(body)
        case "cancelAlarm":
            let id = (body["id"] as? NSNumber)?.intValue ?? 0
            UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["alarm_\(id)"])
            UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: ["alarm_\(id)"])
        case "requestNotificationPermission":
            requestNotificationPermission()
        case "saveTextFile":
            exportFile(body)
        case "shareFile":
            exportFile(body)
        case "addCalendarEvent":
            presentCalendarEvent(body)
        case "aiRequestAsync":
            aiRequest(body)
        default:
            break
        }
    }

    private func scheduleAlarm(_ body: [String: Any]) {
        let id = (body["id"] as? NSNumber)?.intValue ?? 0
        let timeMs = (body["timeMs"] as? NSNumber)?.doubleValue ?? 0
        let interval = max(1.0, timeMs / 1000.0 - Date().timeIntervalSince1970)
        guard interval < 365 * 24 * 3600 else { return }

        let content = UNMutableNotificationContent()
        content.title = (body["title"] as? String) ?? "保险客户智管 · 提醒"
        content.body = (body["msg"] as? String) ?? "到时间跟进客户了"
        content.sound = .default
        if #available(iOS 15.0, *) {
            content.interruptionLevel = .timeSensitive
        }
        content.userInfo = ["customerId": (body["customerId"] as? String) ?? ""]

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
        let request = UNNotificationRequest(identifier: "alarm_\(id)", content: content, trigger: trigger)
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { settings in
            if settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional {
                center.add(request, withCompletionHandler: nil)
            } else if settings.authorizationStatus == .notDetermined {
                center.requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
                    if granted { center.add(request, withCompletionHandler: nil) }
                }
            }
        }
    }

    private func requestNotificationPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
            DispatchQueue.main.async {
                let msg = granted ? "通知权限已开启，关闭 APP 也会准时收到拜访提醒" : "通知权限未开启，可到 iPhone「设置 → 通知 → 保险客户智管」中开启"
                self.showAlert(msg)
            }
        }
    }

    private func exportFile(_ body: [String: Any]) {
        let rawName = (body["filename"] as? String) ?? "backup.json"
        let safeName = rawName.components(separatedBy: CharacterSet(charactersIn: "\\/:*?\"<>|")).joined(separator: "_")
        let content = (body["content"] as? String) ?? ""
        guard let data = content.data(using: .utf8) else { return }

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("inscrm_export", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: nil)
        let url = dir.appendingPathComponent(safeName)
        do {
            try data.write(to: url, options: .atomic)
        } catch {
            showAlert("生成文件失败：\(error.localizedDescription)")
            return
        }
        DispatchQueue.main.async {
            guard let vc = self.viewController else { return }
            let av = UIActivityViewController(activityItems: [url], applicationActivities: nil)
            av.popoverPresentationController?.sourceView = vc.view
            av.popoverPresentationController?.sourceRect = CGRect(x: vc.view.bounds.midX, y: vc.view.bounds.maxY - 120, width: 1, height: 1)
            vc.present(av, animated: true)
        }
    }

    private func presentCalendarEvent(_ body: [String: Any]) {
        let title = (body["title"] as? String) ?? "拜访客户"
        let startMs = (body["startMs"] as? NSNumber)?.doubleValue ?? Date().timeIntervalSince1970 * 1000
        let endMs = (body["endMs"] as? NSNumber)?.doubleValue ?? (startMs + 3600000)
        let desc = (body["desc"] as? String) ?? ""

        let event = EKEvent(eventStore: eventStore)
        event.title = title
        event.startDate = Date(timeIntervalSince1970: startMs / 1000.0)
        event.endDate = Date(timeIntervalSince1970: endMs / 1000.0)
        event.notes = desc
        event.alarms = [EKAlarm(relativeOffset: -86400), EKAlarm(relativeOffset: -3600)]

        DispatchQueue.main.async {
            guard let vc = self.viewController else { return }
            let editor = EKEventEditViewController()
            editor.event = event
            editor.eventStore = self.eventStore
            editor.editViewDelegate = self
            vc.present(editor, animated: true)
        }
    }

    func eventEditViewController(_ controller: EKEventEditViewController, didCompleteWith action: EKEventEditViewAction) {
        controller.dismiss(animated: true)
        if action == .saved {
            showAlert("已写入 iPhone 日历，到点系统日历将准时提醒您")
        }
    }

    private func aiRequest(_ body: [String: Any]) {
        let cbId = (body["cbId"] as? String) ?? ""
        let urlStr = (body["url"] as? String) ?? ""
        let apiKey = (body["apiKey"] as? String) ?? ""
        let payload = (body["body"] as? String) ?? ""

        guard let url = URL(string: urlStr), let postData = payload.data(using: .utf8) else {
            resolveAI(cbId: cbId, ok: false, text: "{\"error\":{\"message\":\"接口地址无效\"}}")
            return
        }

        var req = URLRequest(url: url, timeoutInterval: 60)
        req.httpMethod = "POST"
        req.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if !apiKey.trimmingCharacters(in: .whitespaces).isEmpty {
            req.setValue("Bearer \(apiKey.trimmingCharacters(in: .whitespaces))", forHTTPHeaderField: "Authorization")
        }
        req.httpBody = postData

        URLSession.shared.dataTask(with: req) { data, response, error in
            if let err = error {
                let safeMsg = err.localizedDescription.replacingOccurrences(of: "\"", with: "'")
                self.resolveAI(cbId: cbId, ok: false, text: "{\"error\":{\"message\":\"网络连接失败：\(safeMsg)\"}}")
                return
            }
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            let text = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            self.resolveAI(cbId: cbId, ok: code >= 200 && code < 300, text: text)
        }.resume()
    }

    private func resolveAI(cbId: String, ok: Bool, text: String) {
        let js = "window.__aiResolve && window.__aiResolve(\(jsQuote(cbId)), \(ok ? "true" : "false"), \(jsQuote(text)))"
        DispatchQueue.main.async { [weak self] in
            self?.viewController?.webView.evaluateJavaScript(js, completionHandler: nil)
        }
    }

    private func showAlert(_ msg: String) {
        guard let vc = viewController else { return }
        let ac = UIAlertController(title: "提示", message: msg, preferredStyle: .alert)
        ac.addAction(UIAlertAction(title: "好的", style: .default))
        vc.present(ac, animated: true)
    }
}
