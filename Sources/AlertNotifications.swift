import Foundation
import UserNotifications

/// Where bananaShell shows its Claude completion alerts. Exactly one destination
/// is used at a time, so an alert never appears in both places.
enum AlertDestination: String, CaseIterable, Identifiable {
    case notch, notificationCenter
    static let storageKey = "alertDestination"
    static var current: Self {
        UserDefaults.standard.string(forKey: storageKey).flatMap(Self.init(rawValue:)) ?? .notch
    }
    var id: String { rawValue }
    var title: String { self == .notch ? "Notch" : "Notification Center" }
}

/// Delivers completions to Notification Center when it is chosen in Settings,
/// and opens the terminal of a clicked one.
final class AlertNotifications: NSObject, UNUserNotificationCenterDelegate {
    @MainActor var openTerminal: ((UUID) -> Void)?
    private let center = UNUserNotificationCenter.current()

    func start() {
        center.delegate = self
        // Ask for badges up front: the dock count for finished Claude replies needs it.
        Task { _ = try? await center.requestAuthorization(options: [.alert, .badge]) }
    }

    /// A finished Claude response, shown in Notification Center instead of the notch.
    func postCompletion(title: String, summary: String?, source: ClaudeCompletion.Source, pane: UUID) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.subtitle = source.announcement
        content.body = summary ?? "Check the terminal for the result"
        content.userInfo = ["pane": pane.uuidString]
        let request = UNNotificationRequest(identifier: "completion." + UUID().uuidString, content: content, trigger: nil)
        Task {
            do {
                guard try await center.requestAuthorization(options: [.alert, .badge]) else { return }
                try await center.add(request)
            } catch { NSLog("Completion notification: %@", error.localizedDescription) }
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completion: @escaping (UNNotificationPresentationOptions) -> Void) {
        completion([.banner, .list])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completion: @escaping () -> Void) {
        let pane = response.actionIdentifier == UNNotificationDefaultActionIdentifier
            ? (response.notification.request.content.userInfo["pane"] as? String).flatMap(UUID.init(uuidString:)) : nil
        Task { @MainActor in
            defer { completion() }
            if let pane { openTerminal?(pane) }
        }
    }
}
