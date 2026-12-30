import AppKit

@MainActor
protocol WeChatTarget: MarkedTarget {
    var usesWeChatComposition: Bool { get }
    func setWeChatPreedit(_ text: String, replacing range: NSRange)
}

/// Some editors echo a key when the input method handles it exclusively in
/// a separate candidate panel. Keep a native preedit while Rime is composing.
/// The spelling stays in the candidate panel. Only insertOutput commits text.
@MainActor
final class WeChatComposition {
    static func applies(to bundle: String?) -> Bool {
        bundle?.lowercased() == "com.tencent.xinwechat"
    }

    private static let automatic = NSRange(location: NSNotFound, length: 0)
    private static let blank = "\u{3000}"
    private weak var field: (any WeChatTarget)?
    private var identity: ObjectIdentifier?
    private var anchor: Int?
    private var release: Task<Void, Never>?
    private(set) var writing = false
    var isTransient: Bool { release != nil }

    func hold(_ target: any WeChatTarget, briefly: Bool = false) {
        guard !writing, target.usesWeChatComposition, let client = target.editingClientID else { return }
        release?.cancel()
        release = nil
        if field !== target || identity != client { consumed() }
        var replacement = Self.automatic
        if field == nil {
            // Never take ownership of a pre-existing composition for a shortcut.
            if briefly {
                let mark = target.marked
                guard mark.location == NSNotFound || mark.length == 0 || mark.length == NSNotFound else { return }
            }
            let caret = target.selection
            // Don't replace a selection just to start an unconfirmed spelling.
            if caret.location != NSNotFound && caret.length != NSNotFound {
                guard caret.location >= 0, caret.length >= 0, caret.location < Int.max - caret.length else { return }
                anchor = NSMaxRange(caret)
                if caret.length > 0 { replacement = NSRange(location: NSMaxRange(caret), length: 0) }
            }
            field = target
            identity = client
        }
        writing = true
        target.setWeChatPreedit(Self.blank, replacing: replacement)
        writing = false
        if briefly {
            // Both shortcut directions use this short, cancellable preedit.
            // The next key or the translation callback can end it sooner.
            release = Task { @MainActor [weak self] in
                do { try await Task.sleep(for: .milliseconds(18)) } catch { return }
                self?.cancel()
            }
        }
    }

    /// With an active preedit, the regular IMK commit replaces it atomically.
    func consumed() {
        release?.cancel()
        release = nil
        field = nil
        identity = nil
        anchor = nil
    }

    func cancel() {
        guard !writing, let field else { return }
        let expected = anchor
        let client = identity
        consumed()
        guard field.editingClientID == client else { return }
        // Use only the native cancel operation, never delete characters or
        // overwrite an explicit range. Some WeChat fields omit range metadata.
        let range = field.marked
        if range.location != NSNotFound && range.length != NSNotFound && range.length > 0 {
            guard range.length == 1 else { return }
            if let expected, range.location != expected && range.location != 0 { return }
        }
        let caret = field.selection
        if caret.location != NSNotFound && caret.length != NSNotFound && caret.length > 0 {
            guard caret.length == 1, expected == nil || caret.location == expected else { return }
        }
        writing = true
        field.setWeChatPreedit("", replacing: Self.automatic)
        writing = false
    }
}
