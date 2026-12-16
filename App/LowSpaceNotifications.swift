import Foundation
import UserNotifications

@MainActor
final class LowSpaceNotifications: NSObject, UNUserNotificationCenterDelegate {
    private static let identifier = "lowDiskSpace"
    private static let sentKey = "criticalNotificationSent"
    private let center = UNUserNotificationCenter.current()
    private var alert = SpaceAlert(sent: UserDefaults.standard.bool(forKey: sentKey))
    private var sending = false
    private var latest: DiskSpace?

    func start() async {
        center.delegate = self
        _ = try? await center.requestAuthorization(options: [.alert, .sound])
        update(latest)
    }

    func update(_ disk: DiskSpace?) {
        guard let disk else { return }
        latest = disk
        var next = alert
        guard let action = next.update(for: disk) else { return }

        switch action {
        case .clear:
            center.removeDeliveredNotifications(withIdentifiers: [Self.identifier])
            save(next)
        case .send:
            guard !sending else { return }
            sending = true
            Task {
                defer { sending = false }
                let settings = await center.notificationSettings()
                guard settings.authorizationStatus == .authorized,
                      let latest, latest.level == .critical else { return }
                let content = UNMutableNotificationContent()
                content.title = "Your startup disk is almost full"
                content.body = "Only \(latest.freeText) GB free on \(latest.name). Free up space in Storage Settings."
                content.sound = .default
                let request = UNNotificationRequest(identifier: Self.identifier, content: content, trigger: nil)
                do {
                    try await center.add(request)
                    save(next)
                    update(self.latest)
                } catch {
                    NSLog("Could not send disk space warning: %@", error.localizedDescription)
                }
            }
        }
    }

    private func save(_ state: SpaceAlert) {
        alert = state
        UserDefaults.standard.set(state.sent, forKey: Self.sentKey)
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }
}
