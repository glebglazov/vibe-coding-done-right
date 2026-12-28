import Foundation

/// Names the Host App for the record deep link.
///
/// The system can answer late, name the app the keyboard was in before, or
/// give no name at all. So the keyboard asks when it appears, to wake the
/// lookup, and asks again at the tap, to get the current host. When the first
/// ask already ended with no name, the tap does not wait for a second one.
@MainActor
final class HostAppLookup {
    // MARK: - Constants

    /// Nobody waits for the first ask, so it can be patient.
    static let warmUpTimeout: TimeInterval = 2
    /// The user waits for this one, and VCDR opens only after it.
    static let tapTimeout: TimeInterval = 0.3

    private let resolve: @MainActor (_ timeout: TimeInterval) async throws -> String?
    private var warmUp: Task<Void, Never>?
    private var foundNothing = false

    init(resolve: @escaping @MainActor (_ timeout: TimeInterval) async throws -> String?) {
        self.resolve = resolve
    }

    isolated deinit {
        warmUp?.cancel()
    }

    /// Call each time the keyboard appears: the host can be another app now.
    func keyboardAppeared() {
        warmUp?.cancel()
        foundNothing = false
        warmUp = Task { [weak self, resolve] in
            let host = try? await resolve(Self.warmUpTimeout)
            guard !Task.isCancelled else { return }
            self?.foundNothing = host == nil
        }
    }

    func hostAtTap() async -> HostBundleID? {
        guard !foundNothing else { return nil }
        warmUp?.cancel()
        return (try? await resolve(Self.tapTimeout)).flatMap(HostBundleID.init)
    }
}
