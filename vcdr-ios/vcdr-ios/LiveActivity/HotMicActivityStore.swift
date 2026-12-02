import ActivityKit
import Foundation
import OSLog

/// The ActivityKit surface `HotMicActivityController` drives, expressed in
/// activity identifiers instead of `Activity` handles.
///
/// ActivityKit only vends a real `Activity` from a running process talking to
/// the system daemon, so without this seam the controller's contract — one card
/// per session, refreshed while the app beats, none left behind — could only be
/// checked on a device. `ActivityKitPresenceStore` is the production adapter.
@MainActor
protocol HotMicActivityStore {
    /// Whether the user still has Live Activities enabled for this app.
    var areActivitiesEnabled: Bool { get }
    /// Every Hot Mic Live Activity the system currently holds for this app —
    /// including cards this process never requested, left by a previous run.
    var liveActivityIDs: [String] { get }
    /// Requests a new activity showing `state`, whose claim expires at
    /// `staleDate`, answering its identifier, or `nil` when the system refuses.
    func request(state: MicPresenceCardState, staleDate: Date) async -> String?
    /// Re-stamps an on-screen card: which face it shows, and how far its claim
    /// now reaches.
    func update(id: String, state: MicPresenceCardState, staleDate: Date) async
    /// Re-stamps a card like `update`, and asks iOS to present it as an alert:
    /// the only update that shows a banner on a device with no Dynamic Island.
    func announce(id: String, state: MicPresenceCardState, staleDate: Date) async
    func end(id: String) async
    /// Freezes a card on an outcome face and lets iOS dismiss it at
    /// `dismissAt`.
    func conclude(id: String, state: MicPresenceCardState, dismissAt: Date) async
}

/// Production adapter over ActivityKit.
@MainActor
struct ActivityKitPresenceStore: HotMicActivityStore {
    private static let announcementTitle: LocalizedStringResource = "VCDR"
    private static let announcementBody: LocalizedStringResource = "Recording"

    var areActivitiesEnabled: Bool { ActivityAuthorizationInfo().areActivitiesEnabled }

    var liveActivityIDs: [String] { Activity<HotMicActivityAttributes>.activities.map(\.id) }

    func request(state: MicPresenceCardState, staleDate: Date) async -> String? {
        do {
            let attrs = HotMicActivityAttributes()
            // `Activity.request` is synchronous and talks to the ActivityKit
            // daemon; under cold-launch contention (parallel ANE model compile)
            // that IPC has been observed to block for ~8s. Running it directly
            // would pin this `@MainActor` call for that whole time, stalling the
            // recording-start path and freezing SwiftUI updates. Offload to a GCD
            // thread via the blocking-task bridge — same pattern as model load —
            // so the main actor stays free. `Activity` and its attributes/content
            // are Sendable, so the value crosses back cleanly.
            let activity = try await withThrowingBlockingTask(qos: .userInitiated) {
                try Activity.request(
                    attributes: attrs,
                    content: ActivityContent(state: state, staleDate: staleDate)
                )
            }
            return activity.id
        } catch {
            Logger.app.error("Live Activity request failed: \(error)")
            return nil
        }
    }

    /// Past `staleDate`, iOS renders the not-ready face on its own — the only
    /// correction that still happens once this process is gone.
    func update(id: String, state: MicPresenceCardState, staleDate: Date) async {
        await activity(id)?.update(ActivityContent(state: state, staleDate: staleDate))
    }

    func announce(id: String, state: MicPresenceCardState, staleDate: Date) async {
        await activity(id)?.update(
            ActivityContent(state: state, staleDate: staleDate),
            alertConfiguration: AlertConfiguration(
                title: Self.announcementTitle,
                body: Self.announcementBody,
                sound: .default
            )
        )
    }

    func end(id: String) async {
        await activity(id)?.end(nil, dismissalPolicy: .immediate)
    }

    func conclude(id: String, state: MicPresenceCardState, dismissAt: Date) async {
        await activity(id)?.end(
            ActivityContent(state: state, staleDate: nil),
            dismissalPolicy: .after(dismissAt)
        )
    }

    private func activity(_ id: String) -> Activity<HotMicActivityAttributes>? {
        Activity<HotMicActivityAttributes>.activities.first { $0.id == id }
    }
}
