import UIKit
import UserNotifications

@main
class AppDelegate: UIResponder, UIApplicationDelegate, UNUserNotificationCenterDelegate {

    var window: UIWindow?

    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        UNUserNotificationCenter.current().delegate = self

        let w = UIWindow(frame: UIScreen.main.bounds)
        w.rootViewController = ViewController()
        w.backgroundColor = UIColor(red: 0.106, green: 0.227, blue: 0.420, alpha: 1.0)
        w.makeKeyAndVisible()
        self.window = w

        if let info = launchOptions?[.localNotification] {
            _ = info
        }
        if let userInfo = launchOptions?[.remoteNotification] as? [AnyHashable: Any], let cid = userInfo["customerId"] as? String {
            postOpenCustomer(cid)
        }
        return true
    }

    func applicationDidBecomeActive(_ application: UIApplication) {
        UNUserNotificationCenter.current().getDeliveredNotifications { notes in
            if !notes.isEmpty {
                UNUserNotificationCenter.current().removeAllDeliveredNotifications()
            }
        }
    }

    // APP 在前台时也显示系统横幅和声音
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification, withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        if #available(iOS 14.0, *) {
            completionHandler([.banner, .sound, .badge])
        } else {
            completionHandler([.alert, .sound])
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler completionHandler: @escaping () -> Void) {
        let info = response.notification.request.content.userInfo
        if let cid = info["customerId"] as? String, !cid.isEmpty {
            postOpenCustomer(cid)
        }
        completionHandler()
    }

    private func postOpenCustomer(_ cid: String) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            NotificationCenter.default.post(name: NSNotification.Name("OpenCustomerFromPush"), object: nil, userInfo: ["customerId": cid])
        }
    }
}
