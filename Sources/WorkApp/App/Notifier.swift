import AppKit
import Observation
import UserNotifications

@MainActor
@Observable
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    enum Permission { case unknown, allowed, denied }

    private(set) var permission = Permission.unknown
    @ObservationIgnored var open: (WorkAlert.Target) -> Void = { _ in }
    @ObservationIgnored private let center: UNUserNotificationCenter?

    init(isRehearsal: Bool = false) {
        center = isRehearsal || Bundle.main.bundleURL.pathExtension != "app" ? nil : .current()
        super.init()
        center?.delegate = self
    }

    func refresh() async {
        guard let center else { return }
        permission = switch await center.notificationSettings().authorizationStatus {
        case .notDetermined: .unknown
        case .denied: .denied
        default: .allowed
        }
    }

    func request() async {
        guard let center else { return }
        _ = try? await center.requestAuthorization(options: [.alert, .sound])
        await refresh()
    }

    func apply(_ change: AlertWatch.Change) {
        guard let center else { return }
        if !change.settled.isEmpty { center.removeDeliveredNotifications(withIdentifiers: change.settled) }
        for alert in change.fresh {
            let content = UNMutableNotificationContent()
            content.title = alert.title
            content.subtitle = alert.place ?? ""
            content.body = alert.sentence
            content.sound = alert.kind == .stopped ? nil : .default
            content.userInfo = alert.target.values
            center.add(UNNotificationRequest(identifier: alert.id, content: content, trigger: nil))
        }
    }

    func openSystemSettings() {
        let id = Bundle.main.bundleIdentifier ?? ""
        URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=\(id)").map { _ = NSWorkspace.shared.open($0) }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
        withCompletionHandler done: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        done([.banner, .list, .sound])
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler done: @escaping () -> Void
    ) {
        let target = WorkAlert.Target(response.notification.request.content.userInfo)
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                if let target { self.open(target) }
                done()
            }
        }
    }
}

@MainActor
struct Companions {
    let notifier: Notifier
    let updates: AppUpdate
}
