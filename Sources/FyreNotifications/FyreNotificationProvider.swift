import Foundation
import FyreBridge
#if canImport(UserNotifications)
import UserNotifications
#endif

/// Injectable transport adapter for ``FyreNotificationProvider`` so unit tests can verify
/// authorization and scheduling without requiring a signed `.app` bundle.
public protocol FyreNotificationCenterClient: Sendable {
    func requestAuthorization() async throws -> Bool
    func scheduleNotification(identifier: String, title: String, body: String) async throws
}

/// Opt-in `UserNotifications` provider implementing ``FyreNotificationCapability`` for the
/// Web Notification API (`Notification.requestPermission()` and `new Notification(...)`).
///
/// Packaged as a separate SwiftPM library (`FyreNotifications`) so apps that do not post
/// notifications never link `UserNotifications`.
public final class FyreNotificationProvider: FyreNotificationCapability, Sendable {
    public let capabilityID: String
    private let client: any FyreNotificationCenterClient

    public init(
        capabilityID: String = FyreCapabilityID.notifications,
        client: (any FyreNotificationCenterClient)? = nil
    ) {
        self.capabilityID = capabilityID
        self.client = client ?? SystemNotificationCenterClient()
    }

    public func requestPermission() async -> Bool {
        guard !Task.isCancelled else { return false }
        do {
            return try await client.requestAuthorization()
        } catch {
            return false
        }
    }

    public func post(title: String, body: String) async {
        guard !Task.isCancelled else { return }
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedBody = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty || !trimmedBody.isEmpty else { return }
        do {
            try await client.scheduleNotification(
                identifier: "dev.fyre.notification.\(UUID().uuidString)",
                title: trimmedTitle,
                body: trimmedBody
            )
        } catch {
            // Silently ignore scheduling errors (e.g. denied permission or unbundled CLI test host).
        }
    }
}

private struct SystemNotificationCenterClient: FyreNotificationCenterClient {
    /// `UNUserNotificationCenter.current()` asserts in unbundled macOS CLI tools (such as `swift test`),
    /// so verify we are running inside a real `.app` or `.appex` bundle before touching it.
    private static var hasAppBundle: Bool {
        let ext = Bundle.main.bundleURL.pathExtension.lowercased()
        return Bundle.main.bundleIdentifier != nil && (ext == "app" || ext == "appex")
    }

    func requestAuthorization() async throws -> Bool {
        #if canImport(UserNotifications)
        guard Self.hasAppBundle else { return false }
        #if os(tvOS)
        let options: UNAuthorizationOptions = [.badge]
        #else
        let options: UNAuthorizationOptions = [.alert, .sound, .badge]
        #endif
        return try await UNUserNotificationCenter.current().requestAuthorization(options: options)
        #else
        return false
        #endif
    }

    func scheduleNotification(identifier: String, title: String, body: String) async throws {
        #if canImport(UserNotifications) && !os(tvOS)
        guard Self.hasAppBundle else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: nil)
        try await UNUserNotificationCenter.current().add(request)
        #else
        _ = (identifier, title, body)
        #endif
    }
}
