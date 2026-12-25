import Foundation
import UserNotifications

/// Shows prayer time notifications while the app is open as well (iOS otherwise swallows banner and
/// sound), and opens the page a tapped notification names.
@MainActor final class NotificationResponder: NSObject, UNUserNotificationCenterDelegate {
    /// iOS holds the delegate weakly.
    static let shared = NotificationResponder()

    private var open: ((URL) -> Void)?
    /// A tap can start the app before the router is connected.
    private var waiting: URL?

    func connect(_ open: @escaping (URL) -> Void) {
        self.open = open
        if let waiting { open(waiting) }
        waiting = nil
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions { [.banner, .list, .sound] }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse
    ) async {
        guard let text = response.notification.request.content.userInfo["url"] as? String,
            let url = URL(string: text)
        else { return }
        await MainActor.run { if let open { open(url) } else { waiting = url } }
    }
}
