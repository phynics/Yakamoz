import SwiftUI
import UserNotifications
import YakamozNetwork

extension EnvironmentValues {
    /// Nil in snapshot scenes. Only the application installs a real notification center.
    @Entry var approvalNotifications: ApprovalNotifications? = nil
}

/// One observer for the app, including while all of its windows are closed.
@MainActor
@Observable
final class ApprovalNotifications: NSObject, UNUserNotificationCenterDelegate {
    private static let enabledKey = "notifyOnApproval"
    private static let offeredKey = "offeredApprovalNotifications"
    private let defaults: UserDefaults
    private let center = UNUserNotificationCenter.current()
    private var alerts: NetworkApprovalAlerts
    private var allowed = false
    private(set) var isDenied = false
    private(set) var enabled: Bool
    private(set) var offered: Bool

    private let windows = NSHashTable<ApprovalWindowLink.Target>.weakObjects()
    @ObservationIgnored private var openWindow: OpenWindowAction?

    init(defaults: UserDefaults, profile: String?, session: NetworkClientSession, timelines: NetworkTimelineStore) {
        alerts = NetworkApprovalAlerts(profile: profile)
        self.defaults = defaults
        enabled = defaults.bool(forKey: Self.enabledKey)
        offered = defaults.bool(forKey: Self.offeredKey)
        super.init()
        center.delegate = self

        Task {
            await clearPreviousSession()
            await refreshAuthorization()
            let states = Observations {
                let page = session.state.isOnline
                    ? timelines.attention(in: .init(catalog: session.catalog, openSessions: session.openSessions))
                    : NetworkAttention()
                return (page.approvals, self.enabled && self.allowed)
            }
            for await (requests, canNotify) in states {
                let change = alerts.update(requests, allowed: canNotify, isActive: NSApp.isActive)
                let count = change.count > 0 ? String(change.count) : nil
                if NSApp.dockTile.badgeLabel != count { NSApp.dockTile.badgeLabel = count }
                if !change.remove.isEmpty {
                    center.removePendingNotificationRequests(withIdentifiers: change.remove)
                    center.removeDeliveredNotifications(withIdentifiers: change.remove)
                }
                for alert in change.post {
                    let content = UNMutableNotificationContent()
                    content.title = alert.timeline
                    content.body = "\(alert.runtime) is waiting for approval."
                    try? await center.add(UNNotificationRequest(identifier: alert.id, content: content, trigger: nil))
                }
            }
        }
    }

    /// Clear stale alerts before observing new requests. No previous session's click
    /// can be routed because the Timeline store is entirely in memory.
    private func clearPreviousSession() async {
        let pending: [String] = await withCheckedContinuation { continuation in
            center.getPendingNotificationRequests { continuation.resume(returning: $0.map(\.identifier)) }
        }
        center.removePendingNotificationRequests(withIdentifiers: alerts.priorNotifications(in: pending))
        let delivered: [String] = await withCheckedContinuation { continuation in
            center.getDeliveredNotifications { continuation.resume(returning: $0.map(\.request.identifier)) }
        }
        center.removeDeliveredNotifications(withIdentifiers: alerts.priorNotifications(in: delivered))
    }

    func markOffered() {
        offered = true
        defaults.set(true, forKey: Self.offeredKey)
    }

    func setEnabled(_ value: Bool) {
        markOffered()
        enabled = value
        defaults.set(value, forKey: Self.enabledKey)
        guard value else { return }
        // Only this explicit change can prompt. Neither discovery nor an incoming
        // request may interrupt the user with an authorization dialog.
        Task {
            _ = try? await center.requestAuthorization(options: [.alert])
            await refreshAuthorization()
        }
    }

    func refreshAuthorization() async {
        let status = await withCheckedContinuation { continuation in
            center.getNotificationSettings { continuation.resume(returning: $0.authorizationStatus) }
        }
        allowed = status == .authorized || status == .provisional
        isDenied = status == .denied
    }

    func register(_ target: ApprovalWindowLink.Target, openWindow: OpenWindowAction) {
        windows.add(target)
        self.openWindow = openWindow
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse
    ) async {
        guard response.actionIdentifier == UNNotificationDefaultActionIdentifier else { return }
        await open(response.notification.request.identifier)
    }

    private func open(_ notification: String) {
        guard let key = alerts.destination(for: notification) else { return }
        let order = NSApp.orderedWindows
        let targets = windows.allObjects.filter { $0.window != nil }.sorted { lhs, rhs in
            let left = order.firstIndex { $0 === lhs.window } ?? Int.max
            let right = order.firstIndex { $0 === rhs.window } ?? Int.max
            return left < right
        }
        if let index = NetworkApprovalAlerts.window(for: key.objectID, frontToBack: targets.map { $0.secondID == key.objectID ? key.objectID : $0.timelineID }) {
            let target = targets[index]
            target.selection?.wrappedValue = .timeline(key)
            target.window?.makeKeyAndOrderFront(nil)
        } else {
            openWindow?(value: TimelineWindow(key: key))
        }
    }
}

/// Associates a selection with its actual window without retaining closed windows.
struct ApprovalWindowLink: NSViewRepresentable {
    @Binding var selection: NetworkSidebarSelection?
    var secondID: UUID?
    @Environment(\.approvalNotifications) private var notifications
    @Environment(\.openWindow) private var openWindow

    final class Target: NSView {
        var selection: Binding<NetworkSidebarSelection?>?
        var secondID: UUID?
        var timelineID: UUID? {
            if case let .timeline(key) = selection?.wrappedValue { return key.objectID }
            return nil
        }
    }

    func makeNSView(context: Context) -> Target {
        let target = Target()
        notifications?.register(target, openWindow: openWindow)
        return target
    }

    func updateNSView(_ target: Target, context: Context) {
        target.selection = $selection
        target.secondID = secondID
    }
}

struct ApprovalNotificationSetting: View {
    var offer = false
    @Environment(\.approvalNotifications) private var notifications
    @Environment(\.scenePhase) private var phase
    @State private var showingOffer = false
    private let title = "Notify me when a Runtime waits for approval"

    var body: some View {
        if let notifications {
            VStack(alignment: .leading, spacing: 8) {
                if !offer || showingOffer {
                    Toggle(title, isOn: Binding(
                        get: { notifications.enabled }, set: notifications.setEnabled
                    ))
                    if notifications.enabled && notifications.isDenied {
                        Text("macOS has disabled notifications for Yakamoz.").font(.callout)
                        Button("Open System Settings…") {
                            if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") {
                                NSWorkspace.shared.open(url)
                            }
                        }
                    }
                }
            }
            .onAppear {
                if offer && !notifications.offered {
                    showingOffer = true
                    notifications.markOffered()
                }
            }
            .task(id: phase) {
                if phase == .active { await notifications.refreshAuthorization() }
            }
        } else if !offer {
            Toggle(title, isOn: .constant(false))
        }
    }
}
