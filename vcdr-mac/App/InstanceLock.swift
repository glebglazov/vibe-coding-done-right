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

    /// What one try to take the lock found.
    enum Acquisition {
        case acquired(InstanceLock)
        /// Another open of the file holds the lock, in this process or in
        /// another one.
        case busy
        /// The file cannot be opened or locked, for the reason `errno` names.
        case unavailable(errno: Int32)
    }

    /// Takes the lock, or says at once why not.
    static func tryAcquire(at url: URL) -> Acquisition {
        try? FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        // O_CLOEXEC: a process this one starts must not inherit the
        // descriptor, or the lock would outlive this process.
        let (descriptor, openError) = url.withUnsafeFileSystemRepresentation { path -> (CInt, Int32) in
            guard let path else { return (-1, EINVAL) }
            let descriptor = open(path, O_CREAT | O_RDWR | O_CLOEXEC, S_IRUSR | S_IWUSR)
            return (descriptor, errno)
        }
        guard descriptor >= 0 else { return .unavailable(errno: openError) }
        guard flock(descriptor, LOCK_EX | LOCK_NB) == 0 else {
            let lockError = errno
            close(descriptor)
            return lockError == EWOULDBLOCK ? .busy : .unavailable(errno: lockError)
        }
        return .acquired(InstanceLock(descriptor: descriptor))
    }
}
