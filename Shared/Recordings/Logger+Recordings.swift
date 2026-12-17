import OSLog

/// Recording Store logger. Lives in `Shared/` beside the store, because both
/// apps compile the store and only `Shared/` reaches both.
extension Logger {
    nonisolated static let recordings = AppLog(
        subsystem: Bundle.main.bundleIdentifier ?? "vcdr.recordings",
        category: "recordings"
    )
}
