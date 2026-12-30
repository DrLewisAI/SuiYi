#if os(iOS)
import Foundation

enum PhoneDocument {
    static func identifier(_ proxy: AnyObject?) -> UUID? {
        SYPhoneDocumentID(proxy)
    }
}

extension Composer {
    // Local mode keeps the original Apple-translation action, including
    // language-pack preparation. Online mode uses one cancellable live job.
    var phoneLiveActive: Bool { phoneLive != nil && mode == .translate && !directLatin && engine != .apple }
    var phoneJob: Job? { phoneLiveActive && !phonePaused && !busy && results.isEmpty ? liveJob : nil }

    func enablePhoneTranslation() {
        guard phoneLive == nil else { return }
        let live = LiveEnglish()
        live.allowed = { [weak self, weak live] in
            guard let self, let live, self.phoneLiveActive, live.job == self.phoneJob else { return false }
            return true
        }
        // Gate every remote call, including retries, against the active
        // document and the system's current Full Access setting.
        phoneLive = live
    }

    func refreshPhoneLive(force: Bool = false, immediate:Bool=false) {
        guard let live = phoneLive else { return }
        guard let input = phoneJob else {
            if live.job != nil || !live.text.isEmpty { stopPhoneLive() }
            return
        }
        if writing.manual && !force {
            if live.job != input { stopPhoneLive() }
            return
        }
        if force && (live.retryOriginal || live.canRequestOriginal) {cancelPendingPhoneCommit()}
        live.refresh(input, provisional: !roman.isEmpty, force: force, immediate:immediate) { [weak self] job in
            guard let self, self.phoneJob == job, self.networkAllowed() else { throw TranslationIssue.denied }
            if let issue = self.phoneAccessProblem { throw issue }
            try Task.checkCancellation()
            return try await self.remote(job)
        }
    }

    func stopPhoneLive() {
        guard let live = phoneLive else { return }
        live.stop()
        cancelPhone?()
    }

    func acceptPhoneLive() {
        // An unfinished initial, a locked prefix or a personal candidate
        // may be deliberately absent from the preview. Never commit only
        // the translated prefix and reset the rest of the user's spelling.
        guard phoneLiveActive, let live = phoneLive, live.ready, !live.rephrasing,
              roman.isEmpty, live.job == phoneJob, verifyPhoneField() else { return }
        let text = live.text
        if let commitPhone {
            guard commitPhone(text, live.placed) else {
                error = "请在原输入框中确认，避免重复写入。"
                return
            }
        } else {
            insert(text)
        }
        if !privateField, live.canLearn {
            expressions?.acceptEnglish(live.job,text:text,original:live.learningContrast)
        }
        reset()
        changeMode(.chinese)
    }

    func togglePhoneSync() {
        cancelPendingPhoneCommit()
        phoneSync.toggle()
        if !phoneSync { cancelPhone?() }
        guard let live = phoneLive, live.ready, live.job==phoneJob else { return }
        live.displayAgain()
    }
}
#endif

#if os(iOS)
/// One short-lived, process-local edit per stable UIKit document. iOS may
/// terminate a keyboard extension at any time. No contents go to disk.
@MainActor final class PhoneDraftCache {
    static let shared = PhoneDraftCache()
    private struct Slot {
        let session: PhoneSession
        let expires: TimeInterval
    }
    private var slots: [UUID:Slot] = [:]
    private var expiry: Task<Void,Never>?
    private let now: () -> TimeInterval
    init(now:@escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) { self.now = now }
    private func prune() {
        let t = now()
        slots = slots.filter { $0.value.expires > t }
        expiry?.cancel()
        if let next = slots.values.map(\.expires).min() {
            expiry = Task { [weak self] in
                do { try await Task.sleep(for:.seconds(max(0.05,next - t))) } catch { return }
                self?.prune()
            }
        }
    }
    func store(_ session:PhoneSession?, for id:UUID?) {
        guard let id else { return }
        slots[id] = session.map { Slot(session:$0,expires:now()+90) }
        if slots.count > 2, let earliest = slots.min(by:{ $0.value.expires < $1.value.expires })?.key {
            slots[earliest] = nil
        }
        prune()
    }
    func take(for id:UUID?) -> PhoneSession? {
        prune()
        guard let id else { return nil }
        return slots.removeValue(forKey:id)?.session
    }
}
#endif
