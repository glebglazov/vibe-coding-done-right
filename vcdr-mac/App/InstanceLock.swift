import Foundation
import Darwin

/// The claim one VCDR process holds on the VCDR folder for as long as it
/// runs, so two processes never record, transcribe and write History at the
/// same time. It is an exclusive `flock` on one file: the kernel lets go of
/// it when the descriptor closes, also when the process crashes.
nonisolated final class InstanceLock {
    static let fileName = "vcdr.instance.lock"

    /// Where every build of the app takes the lock, beside the Local Store
    /// they all share.
    static var defaultURL: URL {
        FileHistoryStore.localStorageRoot.appendingPathComponent(fileName)
    }

    private let descriptor: CInt

    private init(descriptor: CInt) {
        self.descriptor = descriptor
    }

    deinit {
        close(descriptor)
    }

    /// Takes the lock, or returns nil at once when another open of the file
    /// holds it, in this process or in another one.
    static func tryAcquire(at url: URL) -> InstanceLock? {
        try? FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        // O_CLOEXEC: a process this one starts must not inherit the
        // descriptor, or the lock would outlive this process.
        let descriptor = url.withUnsafeFileSystemRepresentation { path -> CInt in
            guard let path else { return -1 }
            return open(path, O_CREAT | O_RDWR | O_CLOEXEC, S_IRUSR | S_IWUSR)
        }
        guard descriptor >= 0 else { return nil }
        guard flock(descriptor, LOCK_EX | LOCK_NB) == 0 else {
            close(descriptor)
            return nil
        }
        return InstanceLock(descriptor: descriptor)
    }
}
