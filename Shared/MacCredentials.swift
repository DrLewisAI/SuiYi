#if os(macOS)
import AppKit
import Foundation

/// Successful authorizations live only within this process, for one active
/// desktop session. The other app receives only a reset signal, never a key.
final class MacCredentials: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [Engine: String] = [:]
    private var blocked: [Engine: TimeInterval] = [:]
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    private static let resetName = Notification.Name("org.suiyi.community.invalidate-credentials")
    private var generation = UUID()
    private var querying: Set<Engine> = []
    private let now: () -> TimeInterval

    init(observing: Bool = true, now: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        self.now = now
        guard observing else { return }
        let desktop = NSWorkspace.shared.notificationCenter
        for event in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification,
                      NSWorkspace.sessionDidResignActiveNotification] {
            observe(desktop, event)
        }
        let distributed = DistributedNotificationCenter.default()
        observe(distributed, .init("com.apple.screenIsLocked"))
        observe(distributed, Self.resetName)
    }

    private func observe(_ center: NotificationCenter, _ name: Notification.Name) {
        let token = center.addObserver(forName: name, object: nil, queue: nil) { [weak self] _ in self?.clear() }
        observers.append((center, token))
    }

    deinit {
        for (center, token) in observers { center.removeObserver(token) }
    }

    func clear() {
        lock.lock()
        defer { lock.unlock() }
        generation = UUID()
        values.removeAll()
        blocked.removeAll()
    }

    func notifyChange() {
        clear()
        DistributedNotificationCenter.default().postNotificationName(Self.resetName, object: nil,
                                                                       userInfo: nil, deliverImmediately: true)
    }

    /// Never hold this lock during a system dialog. A concurrent request can
    /// use the local translator instead of queuing another password prompt.
    func authorized(_ service: Engine, interactive: Bool, read: () throws -> String) throws -> String {
        lock.lock()
        if let value = values[service] { lock.unlock(); return value }
        guard !querying.contains(service), interactive || (blocked[service] ?? -1) <= now() else {
            lock.unlock()
            throw TranslationIssue.lockedKey
        }
        querying.insert(service)
        let start = generation
        lock.unlock()
        let result = Result { try read() }
        lock.lock()
        defer { querying.remove(service); lock.unlock() }
        guard start == generation else { throw TranslationIssue.lockedKey }
        switch result {
        case .success(let value):
            values[service] = value
            blocked.removeValue(forKey: service)
            return value
        case .failure(let error):
            if error as? TranslationIssue == .lockedKey { blocked[service] = now() + 60 }
            throw error
        }
    }
}
#endif
