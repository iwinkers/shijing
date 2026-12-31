import AppKit
import UserNotifications

/// 新闻 / 体育栏目拉到新内容时发一条系统通知。
/// 授权被拒就静默，不影响刷新本身；App 在前台时也弹横幅，不然人根本没察觉。
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    static let shared = Notifier()

    private var asked = false

    /// 启动时调一次：注册代理（前台也显示横幅）并请求授权
    func prepare() {
        guard !asked else { return }
        asked = true
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.getNotificationSettings { settings in
            // 已决定（允许/拒绝）后不再重复弹请求；只有首次未决定时申请。
            guard settings.authorizationStatus == .notDetermined else {
                NSLog("通知授权状态：%ld（无需再次申请）", settings.authorizationStatus.rawValue)
                return
            }
            center.requestAuthorization(options: [.alert, .sound]) { granted, err in
                if let err { NSLog("✗ 通知授权失败：%@", err.localizedDescription) }
                NSLog("通知授权：%@", granted ? "已允许" : "被拒绝")
            }
        }
    }

    /// 发一条即时通知
    func post(key: String, title: String, body: String) {
        if !asked { prepare() }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let id = "shijing-\(key)-\(Int(Date().timeIntervalSince1970))"
        let request = UNNotificationRequest(identifier: id, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request) { err in
            if let err { NSLog("✗ 通知没能送出：%@", err.localizedDescription) }
        }
    }

    /// 前台也弹横幅，否则只有角标/通知中心里能看到
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list, .sound])
    }
}
