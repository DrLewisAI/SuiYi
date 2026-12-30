import AppKit
import InputMethodKit
import SwiftUI
import Carbon

@objc(SuiYiInputController)
final class SuiYiInputController: IMKInputController, ChromiumTarget, WeChatTarget {
    @MainActor private var current: InputSession?
    @MainActor private var returnCheck: Task<Void, Never>?
    @MainActor private lazy var editProtection = ChromiumEditProtection()
    @MainActor private var didInsert = false
    @MainActor private var handlingKey = false

    // IMK can insert at the active selection without an absolute offset.
    // During a keystroke the controller is the recipient of that event;
    // for panel clicks and queued fills additionally check the front app.
    @MainActor var acceptsCurrentInsertion: Bool {
        guard current != nil, let client = client() else { return false }
        if handlingKey { return true }
        guard let bundle = client.bundleIdentifier() else { return false }
        return NSWorkspace.shared.frontmostApplication?.bundleIdentifier == bundle
    }
    @MainActor private var chromiumClient: Bool?
    @MainActor private var weChatClient: Bool?
    @MainActor var usesWeChatComposition: Bool {
        if let weChatClient { return weChatClient }
        guard let bundle = client()?.bundleIdentifier() else { return false }
        let enabled = WeChatComposition.applies(to: bundle)
        weChatClient = enabled
        return enabled
    }

    func setWeChatPreedit(_ text: String, replacing range: NSRange) {
        guard range.length == 0 else { return }
        client()?.setMarkedText(NSAttributedString(string: text),
                                selectionRange: NSRange(location: 0, length: 0),
                                replacementRange: range)
    }
    @MainActor private var requestedMark: NSRange?
    @MainActor private func browserClient() -> Bool {
        if let chromiumClient { return chromiumClient }
        guard let id = client()?.bundleIdentifier() else { return false }
        let compatible = ChromiumEditProtection.applies(to: id, url: NSWorkspace.shared.frontmostApplication?.bundleURL)
        chromiumClient = compatible
        return compatible
    }

    // Web editors can consume or reject a mark while their next selectedRange
    // still describes a different DOM node. Never send the draft as preedit.
    @MainActor var usesWebPreview: Bool {
        guard let id = client()?.bundleIdentifier() else { return false }
        return ChromiumEditProtection.applies(to:id,url:nil)
            || id == "com.apple.Safari" || id == "com.apple.SafariTechnologyPreview"
            || id.hasPrefix("com.apple.Safari.WebApp.") || id == "org.mozilla.firefox"
    }

    override func activateServer(_ sender: Any!) {
        super.activateServer(sender)
        MainActor.assumeIsolated {
            PatternStore.shared.activate()
            returnCheck?.cancel()
            current?.activate()
            // During a TIS switch, IMK may replace the controller and the client
            // doesn't have caret geometry until after activateServer returns.
            guard current == nil, InputSession.canResume else { return }
            returnCheck = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(85))
                guard !Task.isCancelled, let self, self.current == nil else { return }
                self.current = InputSession.resume(for: self)
            }
        }
    }

    override func deactivateServer(_ sender: Any!) {
        MainActor.assumeIsolated { detach() }
        super.deactivateServer(sender)
    }
    override func inputControllerWillClose() {
        MainActor.assumeIsolated { detach() }
        super.inputControllerWillClose()
    }

    @MainActor private func detach() {
        editProtection.end()
        requestedMark = nil
        tap.reset()
        returnCheck?.cancel()
        returnCheck = nil
        current?.park()
        current = nil
    }

    private var tap = ShiftTap()
    override func recognizedEvents(_ sender: Any!) -> Int {
        Int(NSEvent.EventTypeMask([.keyDown, .keyUp, .flagsChanged]).rawValue)
    }

    private func inputSession() -> InputSession {
        MainActor.assumeIsolated {
            let state = current ?? InputSession.resume(for: self) ?? InputSession(owner: self)
            current = state
            return state
        }
    }

    override func handle(_ event: NSEvent!, client sender: Any!) -> Bool {
        guard let event else { return false }
        let code = Int(event.keyCode)
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let shiftKey = code == 56 || code == 60
        if event.type == .flagsChanged || shiftKey {
            var eventFlags = flags
            if shiftKey && event.type == .keyDown { eventFlags.insert(.shift) }
            if shiftKey && event.type == .keyUp { eventFlags.remove(.shift) }
            let toggles = tap.changed(code:code,flags:eventFlags,time:event.timestamp)
            MainActor.assumeIsolated {
                if toggles { inputSession().toggleEnglish() }
                if code == 57 { inputSession().capsChanged(flags.contains(.capsLock)) }
            }
            return toggles
        }
        guard event.type == .keyDown else {
            if event.type == .keyUp {
                MainActor.assumeIsolated {
                    if code == 51 || code == 117 { current?.releasedDelete() }
                    if code == 49 { current?.releasedSpace() }
                }
            }
            return false
        }
        let released = tap.beforeKey(flags:flags,time:event.timestamp)
        if released { MainActor.assumeIsolated { inputSession().toggleEnglish() } }
        let key = IMEStroke(code: code, text: event.characters ?? event.charactersIgnoringModifiers ?? "",
                            modifiers: flags.rawValue, repeating: event.isARepeat)
        return MainActor.assumeIsolated {
            editProtection.end()
            let state = inputSession()
            let protect = key.isBrowserEdit && (state.active || state.deletingUntilRelease) && browserClient()
            let wasComposing = protect && marked.location != NSNotFound && marked.length > 0
            didInsert = false
            handlingKey = true
            defer { handlingKey = false }
            let handled = state.process(key)
            if protect && handled && !didInsert && !wasComposing {
                editProtection.protect(self)
            }
            return handled
        }
    }

    override func commitComposition(_ sender: Any!) {
        // Clear browser-only editing state before committing a translated line.
        MainActor.assumeIsolated {
            editProtection.end()
            current?.commitFromHost()
        }
    }

    // Compare the IMK session proxy, not a generated string. This is only
    // retained for the lifetime of the current controller and composition.
    var editingClientID: ObjectIdentifier? {
        guard let client = client() else { return nil }
        return ObjectIdentifier(client as AnyObject)
    }
    var selection: NSRange { client()?.selectedRange() ?? NSRange(location: NSNotFound, length: 0) }
    var marked: NSRange {
        MainActor.assumeIsolated {
            // Chromium can keep returning the last composition range even
            // across fields. A range alone is not proof of an active mark.
            let none = NSRange(location: NSNotFound, length: 0)
            guard browserClient() else { return client()?.markedRange() ?? none }
            guard let expected = requestedMark else { return none }
            let raw = client()?.markedRange() ?? none
            return ChromiumEditProtection.resolve(raw, selection: selection, requested: expected)
        }
    }
    func markTranslation(_ text: String) {
        MainActor.assumeIsolated {
            if browserClient() && !text.isEmpty {
                let start = requestedMark?.location ?? selection.location
                if start != NSNotFound { requestedMark = NSRange(location: start, length: text.utf16.count) }
            } else { requestedMark = nil }
        }
        client()?.setMarkedText(text, selectionRange: NSRange(location: text.utf16.count, length: 0),
                                replacementRange: NSRange(location: NSNotFound, length: 0))
    }

    func markEditEvent(replacing range: NSRange) {
        guard range.length == 0 else { return }
        MainActor.assumeIsolated {
            let start = range.location == NSNotFound ? selection.location : range.location
            if start != NSNotFound { requestedMark = NSRange(location: start, length: 1) }
        }
        client()?.setMarkedText("\u{200B}", selectionRange: NSRange(location: 1, length: 0),
                                replacementRange: range)
    }

    @MainActor func insertOutput(_ text: String) {
        guard let editor = editingClientID else { return }
        _ = sendOutput(text, to:editor)
    }
    @MainActor func dispatchTranslation(_ text: String, to editor: ObjectIdentifier) -> Bool {
        guard current != nil else { return false }
        return sendOutput(text, to:editor)
    }
    @MainActor private func sendOutput(_ text: String, to editor: ObjectIdentifier) -> Bool {
        editProtection.end()
        guard let receiver = client(), ObjectIdentifier(receiver as AnyObject) == editor else { return false }
        didInsert = true
        requestedMark = nil
        receiver.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
        return true
    }
    func caretRect() -> NSRect {
        var position = NSRect.zero
        _ = client()?.attributes(forCharacterIndex: 0, lineHeightRectangle: &position)
        return position
    }

    @MainActor func location(_ caret: NSRect) -> InputLocation? {
        guard let target = client(), let bundle = target.bundleIdentifier(),
              let foreground = NSWorkspace.shared.frontmostApplication,
              foreground.bundleIdentifier == bundle else { return nil }
        return InputLocation(pid: foreground.processIdentifier,
                             clientID: target.uniqueClientIdentifierString() ?? "",
                             range: target.selectedRange(), caret: caret)
    }
}

/// Private, in-memory identity. No text, window title or URL is read. A new
/// controller must have the same process, selection and insertion point.
struct InputLocation: Equatable {
    let pid: pid_t
    let clientID: String
    let range: NSRange
    let caret: NSRect

    func matches(_ other: Self, elapsed: TimeInterval, switchedSource: Bool = false,
                 sameController: Bool = false) -> Bool {
        guard pid == other.pid, range == other.range, elapsed >= 0, elapsed < 90 else { return false }
        let positioned = caret.height > 0 && other.caret.height > 0 &&
            abs(caret.minX - other.caret.minX) < 3 && abs(caret.minY - other.caret.minY) < 3
        let sameID = !clientID.isEmpty && clientID == other.clientID
        if sameID && positioned { return true }
        if sameController && positioned && elapsed < 30 && range.location != NSNotFound { return true }
        if sameID && sameController && caret == .zero && other.caret == .zero && elapsed < 5 { return true }
        // A browser can rebuild its IMK client on a keyboard-source change.
        // Limit this exception to a quick round trip without an app change.
        return switchedSource && sameController && elapsed < 30 && positioned &&
            abs(caret.height - other.caret.height) < 2

    }
}

struct IMEStroke {
    let code: Int
    let text: String
    let flags: NSEvent.ModifierFlags

    let repeating: Bool
    // Some Mac layouts give an Option shortcut printable text even when
    // the physical key has been consumed (Option-T → U+2020). Match the
    // physical shortcut, never search the document for this character.
    var isInputModeShortcut: Bool {
        guard flags.intersection([.control,.command]).isEmpty else { return false }
        if code == 49 { return flags.contains(.shift) || flags.contains(.option) }
        return flags.contains(.option) && [17,14,6,9,37].contains(code)
    }
    var isBrowserEdit: Bool {
        isDelete || [36, 48, 76, 115, 116, 119, 121, 123, 124, 125, 126].contains(code)
    }
    var isDelete: Bool {
        code == 51 || code == 117 || text == "\u{7f}" || text == "\u{8}" ||
        (code == 4 && flags.contains(.control))
    }
    init(code: Int, text: String, modifiers: UInt, repeating: Bool = false) {
        self.repeating = repeating
        self.code = code
        self.text = text
        flags = NSEvent.ModifierFlags(rawValue: modifiers).intersection(.deviceIndependentFlagsMask)
    }

    // Some clients send the key code without a usable Unicode string. Respect a
    // non-QWERTY Latin layout when it supplies its own letter.
    private static let physical: [Int:String] = [
        0:"a",1:"s",2:"d",3:"f",4:"h",5:"g",6:"z",7:"x",8:"c",9:"v",11:"b",
        12:"q",13:"w",14:"e",15:"r",16:"y",17:"t",31:"o",32:"u",34:"i",
        35:"p",37:"l",38:"j",40:"k",45:"n",46:"m"
    ]
    var letter: String? {
        guard flags.intersection([.command, .control, .option]).isEmpty else { return nil }
        let value = text.lowercased()
        if value.utf8.count == 1, let first = value.utf8.first, (97...122).contains(first) { return value }
        if text.isEmpty || text == "\0" || text == "\u{fffd}" { return Self.physical[code] }
        return nil
    }
    var latinText: String {
        if let letter, text.isEmpty || text == "\0" || text == "\u{fffd}" {
            return flags.contains(.shift) != flags.contains(.capsLock) ? letter.uppercased() : letter
        }
        return text
    }
    var number: Int? {
        if let number = Int(text), (1...9).contains(number) { return number }
        guard !flags.contains(.shift) else { return nil }
        return [18:1, 19:2, 20:3, 21:4, 23:5, 22:6, 26:7, 28:8, 25:9,
                83:1, 84:2, 85:3, 86:4, 87:5, 88:6, 89:7, 91:8, 92:9][code]
    }
}

@MainActor @Observable
final class InputSession {
    // Only the visible panel is exclusive. All text and requests belong to self.
    private static weak var visible: InputSession?
    private static var paused: [InputSession] = []
    static var canResume: Bool { !paused.isEmpty }
    static func frontApplicationChanged() {
        for item in paused { item.leftApplication = true }
    }
    private static func anotherSourceIsSelected() -> Bool {
        guard let source = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(),
              let ptr = TISGetInputSourceProperty(source, kTISPropertyBundleID) else { return false }
        return Unmanaged<CFString>.fromOpaque(ptr).takeUnretainedValue() as String != Bundle.main.bundleIdentifier
    }
    @ObservationIgnored private var leftApplication = false
    @ObservationIgnored private var switched = false
    @ObservationIgnored private var inputLocation: InputLocation?
    @ObservationIgnored private var parkedAt = 0.0
    @ObservationIgnored private weak var formerOwner: SuiYiInputController?
    private static let uptime = { ProcessInfo.processInfo.systemUptime }
    let model = Composer()
    var page = 0
    private(set) var shown = false
    @ObservationIgnored private weak var owner: SuiYiInputController?
    @ObservationIgnored private var lastPreference: Engine?
    @ObservationIgnored private var expiry: Task<Void, Never>?
    @ObservationIgnored private var suspended = false
    @ObservationIgnored private var closed = false
    @ObservationIgnored private var anchor = NSRect.zero
    @ObservationIgnored private var popup: CandidatePanel?
    @ObservationIgnored private var compact: ChineseCandidatePanel?
    @ObservationIgnored private var punctuation = ChinesePunctuation()
    private(set) var highlight = 0
    var hasMore: Bool { (page + 1) * 5 < model.candidates.count || model.hasAdditionalCandidates }
    var compositionDisplay: String { model.reading }
    func editSpelling(at index:Int) {
        guard canInsert, !model.isDraft, !model.roman.isEmpty, model.displayedSpelling==model.roman else {return}
        model.pointInSpelling(index)
        firstPage()
        show()
    }
    private var selected: Candidate? { candidates.dropFirst(highlight).first }
    private func firstPage() { page = 0; highlight = 0 }
    var candidates: ArraySlice<Candidate> { model.candidates.dropFirst(page * 5).prefix(5) }
    var active: Bool {
        shown || !model.roman.isEmpty || (model.isDraft &&
          (!model.draft.isEmpty || model.busy || !model.results.isEmpty || model.error != nil))
    }

    // English is an actual input state. Translation keeps its current
    // mode while it changes. Only the language preference is shared in memory.
    private static var preferredLatin = false
    private(set) var english = false
    private(set) var caps = false
    private var bypassCaps = false
    var latin: Bool { english || (caps && !bypassCaps) }
    private struct HeldInput {
        let draft: MacDraftSnapshot
        let engine: Engine
        let subscription: Bool
        let english: Bool
        let editor: ObjectIdentifier?
        let selection: NSRange?
        let time: TimeInterval
        let preview: LiveEnglish.Wordings?
    }
    @ObservationIgnored private var heldInput: HeldInput?
    @ObservationIgnored private var heldExpiry: Task<Void,Never>?
    @ObservationIgnored private var returnEnglish: Bool?
    var toggleHint: String {
        guard let shortcut = model.typingPreferences?.shortcut, shortcut != .original else { return "⌥T" }
        return shortcut.rawValue
    }
    private func dropHeld() {
        heldExpiry?.cancel()
        heldExpiry = nil
        heldInput = nil
    }
    private func restoreTypingLanguage() {
        if let prior = returnEnglish {
            english = prior
            returnEnglish = nil
            bypassCaps = false
            if owner != nil { Self.preferredLatin = prior }
        }
    }
    private var regularAutomatic = true
    var autoTranslate:Bool { regularAutomatic && !usingSubscription }
    private(set) var usingSubscription = false
    private static let preferEditorKey="preferEditor." + CommunityEditor.client.id.rawValue
    private(set) var preferSubscription = false
    private func refreshSubscriptionPreference() {
        guard owner != nil else { return }
        preferSubscription=UserDefaults.standard.bool(forKey:Self.preferEditorKey)
    }
    @ObservationIgnored private var preparedEditor:(any LocalEnglishEditor)?
    @ObservationIgnored private var deletingComposition = false
    @ObservationIgnored private var badge: LanguageBadge?
    @ObservationIgnored private var writingHost = false
    @ObservationIgnored private weak var testTarget: (any MarkedTarget)?
    @ObservationIgnored private let allowAutomatic: Bool
    @ObservationIgnored private let inline = MarkedTranslation()
    @ObservationIgnored private let chatPreedit = WeChatComposition()
    let live = LiveEnglish()
    private(set) var destination: ManualDestination?
    @ObservationIgnored private var suppressSpaceRepeat = false
    // A queued confirmation is tied to both the source and the destination.
    // It does not grant permission to type at a different caret later.
    private struct PendingFill {
        let job: Job
        let requested: Job
        let editor: ObjectIdentifier
        let caret: NSRange?
    }
    private var pendingFill: PendingFill?
    var queuedCommit: Job? { pendingFill?.job }
    private(set) var copiedEnglish = false
    var inWeChat: Bool { (target as? any WeChatTarget)?.usesWeChatComposition == true }
    var confirmOnSpace: Bool { liveMode && !latin }
    // IMK clients can omit keyUp entirely. Confirm a held Space from the
    // repeat delivered by the keyboard, never from a missing release event.
    func releasedSpace() { suppressSpaceRepeat = false }
    private func cancelQueuedCommit() {
        pendingFill = nil
        releasedSpace()
    }
    private func confirmOrQueue() {
        guard liveMode, canInsert, model.roman.isEmpty, let job = model.liveJob, model.canRequest else { return }
        suppressSpaceRepeat = true
        guard !live.rephrasing, !live.retryPreview else {return}
        if live.retryWording, live.job == job {
            pendingFill=nil
            changeWording()
            return
        }
        if live.phase == .failed, let failed=live.job, failed.draft == job.draft, failed.language == job.language {
            // Retry only the failed operation. The old confirmation expired.
            retryTranslation()
            return
        }
        if live.ready && live.job?.draft == job.draft && live.job?.language == job.language {
            _ = finishEnglish()
        } else if !autoTranslate {
            if !live.busy {refreshLive(force:true)}
        } else {
            guard let target else { return }
            inline.begin(target)
            let location = target.selection
            // A deliberately local request may have the same source but
            // a different engine. Never turn its queued confirmation into
            // a cloud retry.
            let local = live.job.flatMap { request in
                request.engine == .apple && request.draft == job.draft &&
                    request.language == job.language ? request : nil
            }
            if let editor = target.editingClientID {
                let needsCaret = !inline.hasMark && location.location != NSNotFound
                pendingFill = PendingFill(job:job, requested:local ?? job, editor:editor, caret:needsCaret ? location : nil)
            } else { pendingFill = nil }
            if live.phase == .waiting || !live.busy || live.job != (local ?? job) {
                refreshLive(force:true,localOnly:local != nil)
            }
        }
    }

    private func finishQueuedIfReady() {
        guard let pending = pendingFill else { return }
        pendingFill = nil
        guard live.ready, !live.rephrasing, !live.retryWording, live.error == nil,
              liveMode, model.roman.isEmpty, model.liveJob == pending.job,
              live.job == pending.requested, canInsert, let target else { return }
        guard target.editingClientID == pending.editor else { destination = .unavailable; return }
        if !inline.hasMark, let caret = pending.caret, target.selection != caret {
            // The user can confirm again at the newly chosen position.
            destination = inline.manualDestination(in:target)
            if destination == .caret { destination = .moved }
            return
        }
        _ = finishEnglish()
    }
    private(set) var copyFailed = false
    private func clearFillStatus() {
        destination = nil
        copiedEnglish = false
        copyFailed = false
    }

    func copyEnglish() {
        guard liveMode, live.ready, canInsert else { return }
        let clipboard = NSPasteboard.general
        clipboard.clearContents()
        copiedEnglish = clipboard.setString(live.text, forType: .string)
        copyFailed = !copiedEnglish
    }
    var liveMode: Bool { allowAutomatic && model.mode == .translate }
    private var target: (any MarkedTarget)? { owner ?? testTarget }

    func toggleEnglish() {
        dismissPrediction(reset:true)
        guard !closed && !suspended else { return }
        cancelQueuedCommit()
        if !model.roman.isEmpty {
            // An intentional tap while spelling accepts that spelling as Latin.
            model.takeSpellingAsEnglish()
            firstPage()
        }
        let next = !latin
        bypassCaps = caps && !next
        english = next
        if owner != nil && !model.isDraft { Self.preferredLatin = english }
        punctuation.boundary()
        languageChanged()
    }

    func capsChanged(_ value: Bool) {
        guard caps != value else { return }
        caps = value
        bypassCaps = false
        languageChanged()
    }

    private func languageChanged() {
        if model.isDraft || !model.roman.isEmpty { show(); return }
        guard let owner else { return }
        if badge == nil { badge = LanguageBadge() }
        badge?.flash(latin ? (caps ? "英  ABC" : "英  abc") : "中  拼音", at: owner.caretRect())
    }

    var deletingUntilRelease: Bool { deletingComposition }
    func releasedDelete() { deletingComposition = false }

    private(set) var choosingEngine = false
    func toggleEnginePicker() {
        guard canInsert, !writingHost, model.isDraft else { return }
        cancelQueuedCommit()
        choosingEngine.toggle()
    }

    // A toolbar selection belongs only to this draft. Keep the same host
    // mark and source caret. LiveEnglish keys history by engine and rejects
    // completions from the previous engine, including in-flight rewrites.
    func previewWith(_ engine: Engine) {
        choosingEngine = false
        guard canInsert, !writingHost, model.isDraft, engine != model.engine || usingSubscription else { return }
        cancelQueuedCommit()
        copiedEnglish = false
        if usingSubscription {
            live.stop()
            setSubscription(false)
        }
        model.setEngine(engine)
        if autoTranslate && liveMode && model.draft.isEmpty && model.roman.isEmpty { live.prepareAutomatic(engine) }
        show(immediate:true)
    }

    // Pinning selects a manual editor on entry. It never authorizes a
    // submission or changes the engine stored by the app or phone.
    func toggleSubscriptionPreference() {
        guard canInsert, liveMode, !writingHost, model.language == .english else {return}
        preferSubscription.toggle()
        if owner != nil {UserDefaults.standard.set(preferSubscription,forKey:Self.preferEditorKey)}
    }

    private func prepareSubscription() {
        guard owner != nil, CommunityEditor.available else {return}
        guard !model.sensitiveField, !IsSecureEventInputEnabled() else {return}
        preparedEditor=CommunityEditor.client.init()
    }

    private func setSubscription(_ enabled:Bool) {
        guard enabled != usingSubscription else {return}
        preparedEditor?.cancel()
        preparedEditor=nil
        usingSubscription=enabled
        live.timeoutMilliseconds = enabled ? 23_000 : nil
    }

    var canChooseSubscription:Bool {
        liveMode && !usingSubscription && CommunityEditor.available && model.language == .english && !model.busy &&
        !live.rephrasing && live.phase != .translating && !model.sensitiveField
    }
    var subscriptionWillRewrite:Bool {
        model.engine == .helium && model.canChangeWording(live)
    }

    func chooseSubscription() {
        guard canInsert, !writingHost, canChooseSubscription, !IsSecureEventInputEnabled() else {return}
        choosingEngine=false
        cancelQueuedCommit()
        copiedEnglish=false
        let rewrite=subscriptionWillRewrite
        setSubscription(true)
        if rewrite {
            changeWording()
            return
        }
        live.stop()
        model.setEngine(.helium)
        if model.canRequest {
            refreshLive(force:true)
        } else {
            // Only initialize the official client. stdin remains empty until
            // the user presses Translate, Space or Return on a finished draft.
            prepareSubscription()
        }
    }

    private func submitSubscription(_ job:Job) async throws -> [Suggestion] {
        guard usingSubscription, canInsert, model.canRequest, model.liveJob?.draft == job.draft,
              job.usesCompactEnglish, !model.sensitiveField, !IsSecureEventInputEnabled(),
              model.networkAllowed(), !HeliumMeter.automatic else {throw TranslationIssue.subscriptionUnavailable}
        try Task.checkCancellation()
        guard CommunityEditor.available else {throw TranslationIssue.subscriptionUnavailable}
        let editor:any LocalEnglishEditor
        if let preparedEditor, !preparedEditor.expired { editor=preparedEditor }
        else { editor=CommunityEditor.client.init() }
        preparedEditor=nil
        do {
            return try await CommunityEditor.run(editor, job:PatternStore.shared.prepare(job))
        } catch let issue as TranslationIssue {throw issue}
        catch {throw TranslationIssue.subscriptionUnavailable}
    }

    func changeWording() {
        guard usingSubscription else {model.changeWording(live); return}
        guard model.canChangeWording(live) else {return}
        live.requestWording(label:CommunityEditor.source) { [weak self] job in
            guard let self else {throw CancellationError()}
            return try await self.submitSubscription(job)
        }
    }

    func toggleAutomatic() {
        guard model.mode == .translate, !usingSubscription else { return }
        cancelQueuedCommit()
        if autoTranslate {
            live.stop()
            inline.cancel()
            model.cancel()
        } else {
            model.cancel()
        }
        clearFillStatus()
        regularAutomatic.toggle()
        if autoTranslate && liveMode && model.draft.isEmpty && model.roman.isEmpty { live.prepareAutomatic(model.engine) }
        show()
    }

    private func refreshLive(force: Bool = false, localOnly: Bool = false, authorize: Bool = false, immediate: Bool = false) {
        guard liveMode, !closed, !suspended, !writingHost else { return }
        var input = model.liveJob
        if !force && !authorize && !localOnly && live.localOverride(for:input) {return}
        if !autoTranslate && !force && !authorize && !localOnly {
            if input != live.job {
                if usingSubscription, model.roman.isEmpty, live.job == nil, let input, let target {
                    inline.begin(target)
                    if live.restoreManual(input) {return}
                }
                live.stop()
                inline.cancel()
                clearFillStatus()
            }
            return
        }
        if usingSubscription && !localOnly && (!force || !model.canRequest || authorize) {return}
        if queuedCommit != nil && queuedCommit != input { cancelQueuedCommit() }
        if let input, let target, !input.draft.isEmpty { inline.begin(target) }
        else if model.roman.isEmpty && model.draft.isEmpty && !inline.attempted { inline.reset() }
        if localOnly, let job = input {
            input = Job(mode: .translate, engine: .apple, language: job.language, tone: .natural, draft: job.draft)
        }
        let provider: (Job) async throws -> [Suggestion]
        let subscription = usingSubscription && !localOnly
        if subscription {
            provider = { [weak self] job in
                guard let self else {throw CancellationError()}
                return try await self.submitSubscription(job)
            }
        } else if authorize { provider = { try await Cloud.translate($0, interactive: true) } }
        else { provider = model.remote }
        live.refresh(input, provisional: !model.roman.isEmpty, force: force, immediate: immediate,
                     completeReading: model.hasCompleteHeliumReading, localFor:localOnly ? model.liveJob:nil,
                     label:subscription ? CommunityEditor.source:nil, provider:provider)
    }

    private func placeEnglish(_ line: String) -> Bool {
        guard liveMode, canInsert, !writingHost else { return false }
        chatPreedit.cancel()
        writingHost = true
        defer { writingHost = false }
        clearFillStatus()
        // Unreliable composition ranges cannot tell us whether text is
        // already in the document. Preview only, then insert once on demand.
        let placed = (autoTranslate || (usingSubscription && inline.hasMark)) &&
                     !inWeChat && target?.usesWebPreview != true && inline.update(line)
        if !placed, !line.isEmpty, let target { destination = inline.manualDestination(in: target) }
        if line.isEmpty { pendingFill = nil }
        if queuedCommit != nil {
            Task { @MainActor [weak self] in self?.finishQueuedIfReady() }
        }
        return placed
    }

    enum CommitIntent {
        case confirm
        case replace(NSRange)
        case checkedMissing
        case host
    }

    @discardableResult func finishEnglish(_ intent: CommitIntent = .confirm) -> Bool {
        guard live.ready, !live.rephrasing, liveMode, canInsert, !writingHost, let target,
              model.roman.isEmpty, let current=model.liveJob, let displayed=live.job,
              current == displayed || (displayed.engine == .apple && current.draft == displayed.draft &&
                                         current.language == displayed.language) else { return false }
        chatPreedit.cancel()
        writingHost = true
        defer { writingHost = false }
        let text = live.text
        let committed: Bool
        switch intent {
        case .host:
            // AppKit focus/commit callbacks never authorize a new insertion.
            guard inline.hasMark, !live.retryWording else { return false }
            committed = inline.finish(text)
        case .confirm:
            // Only a real marked range can be finalized. Every unplaced
            // preview takes the same one-shot insertion path.
            committed = inline.hasMark ? inline.finish(text) : inline.insertPreview(text, in: target)
        case .checkedMissing:
            guard destination == .verifyEmpty else { return false }
            committed = inline.fillAfterUserChecked(text, in:target)
        case .replace(let selection):
            guard destination == .selected(selection) else { return false }
            committed = inline.insertPreview(text, in: target, replacing: selection)
        }
        guard committed else {
            destination = inline.manualDestination(in: target)
            return false
        }
        if case .host = intent { /* host focus changes are not preferences */ }
        else if live.canLearn {
            model.expressions?.acceptEnglish(displayed,text:text,original:live.learningContrast)
        }
        clearFillStatus()
        pendingFill = nil
        live.stop()
        model.reset()
        setSubscription(false)
        // Never keep auto-upload armed after hiding the translation UI.
        model.changeMode(.chinese)
        restoreTypingLanguage()
        firstPage()
        hide()
        return true
    }

    func commitFromHost() {
        guard !chatPreedit.writing else { return }
        chatPreedit.cancel()
        guard liveMode, !writingHost, inline.hasMark else { return }
        if live.ready && canInsert { _ = finishEnglish(.host) }
    }

    private func stopLive(cancelMark: Bool) {
        guard !writingHost else { return }
        cancelQueuedCommit()
        writingHost = true
        clearFillStatus()
        if cancelMark { inline.cancel() } else { inline.reset() }
        live.stop()
        writingHost = false
    }

    private func removeInput(_ stroke: IMEStroke) -> Bool {
        if stroke.repeating && deletingComposition && model.roman.isEmpty { return true }
        if !stroke.repeating { deletingComposition = false }
        if !model.roman.isEmpty {
            deletingComposition = true
            if !stroke.flags.intersection([.option, .command]).isEmpty { model.discardPinyin() }
            else if stroke.code == 117 && model.spellingTail > 0 { model.forwardDelete() }
            else { model.backspace() }
        } else if model.isDraft {
            if model.busy || !model.results.isEmpty { model.cancel() }
            else if stroke.code == 117 { model.forwardDelete() }
            else if !model.draft.isEmpty { model.backspace() }
            // The original document is off limits throughout a translation.
        } else { return false }
        firstPage()
        if model.roman.isEmpty && !model.isDraft { hide() } else { show() }
        return true
    }

    private func processLatin(_ stroke: IMEStroke) -> Bool {
        guard model.isDraft else {
            // Let the host apply its own keyboard layout, Shift and Caps Lock,
            // spaces, shortcuts, punctuation, URL completion and editing.
            return false
        }
        let s = stroke.latinText
        if s == " " || stroke.code == 49 {
            model.typeLiteral(" ")
        } else if s.count == 1, s.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) }),
                  !stroke.flags.contains(.function) {
            model.typeLiteral(s)
        } else { return false }
        show()
        return true
    }

    init(owner: SuiYiInputController?, target: (any MarkedTarget)? = nil, automatic: Bool = true) {
        self.allowAutomatic = automatic
        self.testTarget = target
        self.owner = owner
        #if SUIYI_RIME
        if owner != nil {
            model.typingPreferences = .shared
            model.expressions=ExpressionSession(.shared)
            model.shelf = .shared
            refreshDefaults()
            model.quickInsertion={ [weak self] text in
                guard let self,self.canInsert,!IsSecureEventInputEnabled(),let target=self.target,
                      target.acceptsCurrentInsertion,let client=target.editingClientID,
                      client==self.quickEditor, target.selection==self.quickCaret,
                      target.selection.length==0 || target.selection.location==NSNotFound else {return false}
                self.chatPreedit.consumed()
                self.writingHost=true
                defer {self.writingHost=false}
                return target.dispatchTranslation(text,to:client)
            }
        }
        #endif
        self.english = owner == nil ? false : Self.preferredLatin
        if owner != nil { preferSubscription=UserDefaults.standard.bool(forKey:Self.preferEditorKey) }
        model.onPointing = { [weak self] in self?.cancelQueuedCommit() }
        if owner != nil { live.warmHelium = Cloud.warmHelium }
        live.present = { [weak self] in self?.placeEnglish($0) ?? false }
        live.allowed = { [weak self] in
            guard let self else { return false }
            return self.liveMode && self.canInsert && self.model.networkAllowed()
        }
        model.networkAllowed = { true }
        model.remote = { try await Cloud.translate($0, interactive: false) }
        model.insert = { [weak self] value in
            guard let self, self.canInsert, let target = self.target else { return }
            self.chatPreedit.consumed()
            self.hide()
            target.insertOutput(value)
        }
    }

    @ObservationIgnored private var quickEditor:ObjectIdentifier?
    @ObservationIgnored private var quickCaret:NSRange?
    @ObservationIgnored private var lastWriting:WritingSettings?
    private func refreshDefaults(){
        if owner != nil && !model.isDraft && model.roman.isEmpty {
            var options=PatternStore.shared.writing
            if !PatternStore.shared.ready {
                if let loaded=try? PatternOptions.get() {options=loaded.writing ?? WritingSettings()}
                else {options.manual=true}
            }
            if lastWriting != options {
                model.applyWriting(options)
                regularAutomatic = !options.manual
                lastWriting=options
            }
            model.sensitiveField=IsSecureEventInputEnabled()
        }
    }
    private var canInsert: Bool {
        !closed && !suspended && (Self.visible === self || Self.visible == nil)
    }

    static func resume(for controller: SuiYiInputController) -> InputSession? {
        guard !paused.isEmpty else { return nil }
        let caret = controller.caretRect()
        let location = controller.location(caret)
        let now = uptime()
        let matching = paused.lastIndex { item in
            if let old = item.inputLocation, let location {
                let switchedSource = item.switched && !item.leftApplication
                let same = item.formerOwner === controller
                let valid = old.matches(location, elapsed: now - item.parkedAt, switchedSource: switchedSource, sameController: same)
                return valid
            }
            return item.formerOwner === controller
        }
        guard let matching else { return nil }
        let session = paused.remove(at: matching)
        session.formerOwner = nil
        session.owner = controller
        session.activate()
        return session
    }

    func park() {
        guard !closed else { return }
        guard active else { close(); return }
        formerOwner = owner
        parkedAt = Self.uptime()
        switched = Self.anotherSourceIsSelected()
        leftApplication = false
        suspend()
        Task { @MainActor [weak self, start = parkedAt] in
            try? await Task.sleep(for: .milliseconds(160))
            guard let self, self.suspended, self.parkedAt == start, !self.closed else { return }
            if Self.anotherSourceIsSelected() { self.switched = true }
        }
        owner = nil
        Self.paused.removeAll { $0 === self }
        Self.paused.append(self)
        if Self.paused.count > 6 { Self.paused.removeFirst().close() }
    }

    func activate() {
        guard !closed else { return }
        if suspended {
            suspended = false
            expiry?.cancel()
            expiry = nil
            if active { show() }
        }
    }

    // Transient focus changes must not wipe pinyin, candidates, draft, page or
    // a pending translation. A different input client never sees this snapshot.
    func suspend() {
        dismissPrediction(reset:true)
        dropHeld()
        guard !closed && !suspended else { return }
        preparedEditor?.cancel()
        preparedEditor=nil
        model.discardRecent()
        chatPreedit.cancel()
        badge?.dismiss()
        if liveMode {
            if inline.hasMark {
                // When the user leaves the editor, the host owns any text it
                // has already accepted. Never retroactively replace it.
                stopLive(cancelMark: false)
                model.reset()
                setSubscription(false)
                model.changeMode(.chinese)
            } else if live.phase == .failed {
                // A focus change is not consent to resubmit a failed draft.
                cancelQueuedCommit()
                inline.reset()
                clearFillStatus()
            } else {
                // A temporary focus loss should not discard the user's chosen
                // wording. Rebind only on normal session resume, never auto-fill.
                let saved = !inline.attempted ? live.snapshot(for:model.liveJob) : nil
                stopLive(cancelMark:false)
                if let saved { live.remember(saved) }
            }
        }
        let retain = active
        suspended = true
        hide()
        guard retain else { return }
        expiry?.cancel()
        expiry = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(90)) } catch { return }
            guard let self, self.suspended else { return }
            self.close()
        }
    }

    func close() {
        Self.paused.removeAll { $0 === self }
        closed = true
        clear()
        owner = nil
    }

    private func hide() {
        choosingEngine = false
        badge?.dismiss()
        if Self.visible === self { Self.visible = nil }
        shown = false
        compact?.orderOut(nil)
        popup?.orderOut(nil)
        popup = nil
    }

    func clear() {
        dismissPrediction(reset:true)
        dropHeld()
        chatPreedit.cancel()
        expiry?.cancel()
        expiry = nil
        stopLive(cancelMark: !suspended)
        setSubscription(false)
        model.reset()
        punctuation = ChinesePunctuation()
        firstPage()
        hide()
    }

    func show(immediate: Bool = false) {
        guard !closed, !suspended else { return }
        if owner == nil { refreshLive(immediate:immediate); return }
        if model.mode == .translate { refreshSubscriptionPreference() }
        guard let owner else { return }
        if let previous = Self.visible, previous !== self { previous.suspend() }
        Self.visible = self
        refreshLive(immediate:immediate)
        if !shown {
            let caret = owner.caretRect()
            quickEditor=target?.editingClientID
            quickCaret=target?.selection
            inputLocation = owner.location(caret)
            if caret != .zero || anchor == .zero { anchor = caret }
        }
        if !model.isDraft {
            guard !model.roman.isEmpty else { hide(); return }
            popup?.orderOut(nil)
            popup = nil
            if compact == nil { compact = ChineseCandidatePanel() }
            shown = true
            compact?.present(self, near: anchor)
        } else {
            compact?.orderOut(nil)
            if popup == nil { popup = CandidatePanel(session: self) }
            shown = true
            popup?.present(near: anchor)
        }
    }

    func change(_ mode: InputMode) {
        dismissPrediction(reset:true)
        guard !suspended, !closed else { return }
        if mode != model.mode { choosingEngine = false; chatPreedit.cancel() }
        if model.mode != mode && liveMode { stopLive(cancelMark:true) }
        if mode != model.mode && model.isDraft {
            model.reset()
        }
        if mode == .chinese {
            setSubscription(false)
            english = false
            if owner != nil { Self.preferredLatin = false }
            restoreTypingLanguage()
        }
        if mode == .translate { refreshSubscriptionPreference() }
        let entering = mode == .translate && !model.isDraft
        model.changeMode(mode)
        if entering || (model.isDraft && lastPreference == nil) {
            let preferred = Keys.preferred
            model.setEngine(preferred)
            lastPreference = preferred
            if entering && liveMode {
                if preferSubscription && model.language == .english {
                    model.setEngine(.helium)
                    setSubscription(true)
                    prepareSubscription()
                }
            }
        }
        if entering && autoTranslate && liveMode && model.roman.isEmpty && model.draft.isEmpty {
            live.prepareAutomatic(model.engine)
        }
        punctuation.boundary()
        firstPage()
        show()
    }
    func chooseMode(_ mode: InputMode) {
        guard model.mode != mode else { return }
        toggleTranslation(pickCurrent:false)
    }
    func cycle() { toggleTranslation(pickCurrent:false) }

    /// A mode switch never accepts an inline preview. Retain one in-memory
    /// source until the next input, a focus transition, or the short deadline.
    func toggleTranslation(pickCurrent:Bool = true) {
        guard !closed, !suspended, canInsert else { return }
        cancelQueuedCommit()
        if model.isDraft {
            let saved = model.snapshotDraft()
            let selectedEngine = model.engine
            let subscription = usingSubscription
            let wasEnglish = english
            let previous = model.roman.isEmpty ? live.snapshot(for:model.liveJob) : nil
            let safeToResume = !inline.detached && (!inline.attempted || inline.hasMark)
            change(.chinese)
            dropHeld()
            if let saved, safeToResume {
                heldInput = HeldInput(draft:saved,engine:selectedEngine,subscription:subscription,english:wasEnglish,editor:target?.editingClientID,
                                      selection:target?.selection,time:Self.uptime(),preview:previous)
                heldExpiry = Task { @MainActor [weak self] in
                    do { try await Task.sleep(for:.seconds(90)) } catch { return }
                    self?.heldInput = nil
                }
                if let owner {
                    if badge == nil { badge = LanguageBadge() }
                    badge?.flash("草稿暂存",at:owner.caretRect())
                }
            }
            return
        }
        let pending = heldInput
        dropHeld()
        let candidate = model.roman.isEmpty || !pickCurrent ? nil : selected
        returnEnglish = english
        english = false
        bypassCaps = caps
        if let pending, model.roman.isEmpty, Self.uptime()-pending.time < 90,
           pending.editor == target?.editingClientID, pending.selection == target?.selection {
            model.changeMode(.translate)
            model.setEngine(pending.engine)
            if pending.subscription { setSubscription(true) }
            model.restoreDraft(pending.draft)
            english = pending.english
            if let saved = pending.preview, saved.job == model.liveJob { live.remember(saved) }
            firstPage()
            show()
        } else {
            change(.translate)
            if let candidate,candidate.quickID==nil,!candidate.emojiChoice { pick(candidate) }
        }
    }


    // A suggestion is never marked text. Only Tab or a click may insert
    // it. A normal letter replaces the strip without losing word context.
    private(set) var predicted:[String]=[]
    @ObservationIgnored private var predictionTarget:ObjectIdentifier?
    @ObservationIgnored private var predictionCaret:NSRange?
    @ObservationIgnored private var predictionVersion=UUID()
    @ObservationIgnored private var predictionExpiry:Task<Void,Never>?
    @ObservationIgnored private var contextEditor:ObjectIdentifier?
    @ObservationIgnored private var contextCaret:NSRange?

    func dismissPrediction(reset:Bool) {
        predictionExpiry?.cancel()
        predictionExpiry=nil
        predictionTarget=nil; predictionCaret=nil
        predictionVersion=UUID()
        if !predicted.isEmpty {
            predicted=[]
            if !model.isDraft && model.roman.isEmpty {hide()}
        }
        if reset {
            model.finishRetraction()
            model.expressions?.boundary()
            contextEditor=nil;contextCaret=nil
        } else {model.expressions?.hide()}
    }
    private func presentPrediction() {
        guard canInsert,!model.isDraft,!latin,model.roman.isEmpty,let target,
              let editor=target.editingClientID,target.acceptsCurrentInsertion,
              let session=model.expressions else {return}
        let selection=target.selection
        guard selection.length==0,selection.location != NSNotFound else {
            dismissPrediction(reset:true)
            return
        }
        contextEditor=editor
        contextCaret=selection
        let words=Array(session.predictions.prefix(3))
        guard !words.isEmpty else {return}
        predicted=words
        predictionTarget=editor;predictionCaret=selection
        let token=UUID()
        predictionVersion=token
        predictionExpiry?.cancel()
        predictionExpiry=Task { @MainActor [weak self] in
            do {try await Task.sleep(for:.seconds(7))} catch {return}
            guard let self, self.predictionVersion==token else {return}
            self.dismissPrediction(reset:false)
        }
        guard let owner else {return}
        if let previous=Self.visible,previous !== self {previous.suspend()}
        Self.visible=self
        if compact==nil {compact=ChineseCandidatePanel()}
        compact?.present(self,near:owner.caretRect())
    }
    @discardableResult func takePrediction(_ line:String)->Bool {
        guard canInsert,let target,let editor=predictionTarget,
              target.editingClientID==editor,target.acceptsCurrentInsertion,
              predictionCaret==target.selection,target.marked.location==NSNotFound,
              model.roman.isEmpty,!model.isDraft,!latin,predicted.contains(line) else {
            dismissPrediction(reset:true)
            return false
        }
        dismissPrediction(reset:false)
        writingHost=true
        let ok=target.dispatchTranslation(line,to:editor)
        writingHost=false
        guard ok else {dismissPrediction(reset:true);return false}
        model.confirmLocalText(line,code:nil,mark:"")
        presentPrediction()
        return true
    }
    private func handlePrediction(_ stroke:IMEStroke)->Bool {
        guard !model.isDraft,model.roman.isEmpty,model.expressions != nil else {return false}
        if let expected=contextEditor,(target?.editingClientID != expected || contextCaret != target?.selection) {
            dismissPrediction(reset:true)
            return false
        }
        let simple=stroke.flags.intersection([.option,.command,.control,.shift]).isEmpty
        if simple && stroke.code==48, let first=predicted.first {
            return stroke.repeating || takePrediction(first)
        }
        if simple && stroke.code==53 && !predicted.isEmpty {dismissPrediction(reset:true);return true}
        if stroke.isDelete && !stroke.repeating {model.retractSelection()}
        if stroke.letter==nil || !simple || latin {dismissPrediction(reset:true)}
        else if !predicted.isEmpty {dismissPrediction(reset:false)}
        return false
    }

    func pick(_ item: Candidate, followedBy mark: String = "") {
        guard canInsert, model.candidates.contains(item) else { return }
        model.selectCandidate(item,followedBy:mark)
        firstPage()
        if !model.roman.isEmpty || model.isDraft { show() }
        else { hide();presentPrediction() }
    }

    @ObservationIgnored private var manualEditor:ObjectIdentifier?
    func choose(_ item: Suggestion) {
        guard canInsert,!writingHost,!model.busy,model.results.contains(item) else {return}
        // The composer-only regression client has no application target.
        if target==nil,owner==nil,model.expressions==nil {
            model.choose(item)
            model.changeMode(.chinese)
            return
        }
        guard let target,target.acceptsCurrentInsertion,let editor=target.editingClientID,
              manualEditor==nil || editor==manualEditor else {
            model.error="请点回原输入框，再填入译文。"
            return
        }
        let selection=target.selection
        guard selection.location==NSNotFound || selection.length==0 else {
            model.error="请先取消选区，避免覆盖正文。"
            return
        }
        let job=model.job
        let record=model.source==job.engine.rawValue
        writingHost=true
        defer {writingHost=false}
        chatPreedit.cancel()
        guard target.dispatchTranslation(item.text,to:editor) else {
            model.error="未能填入，已保留译文。"
            return
        }
        if record {model.expressions?.acceptEnglish(job,text:item.text,original:nil)}
        manualEditor=nil
        model.reset()
        model.changeMode(.chinese)
        restoreTypingLanguage()
        hide()
    }

    func move(_ delta: Int) {
        if delta > 0 && (page + 1) * 5 >= model.candidates.count { model.loadMoreCandidates() }
        let next = max(0, min((model.candidates.count - 1) / 5, page + delta))
        if next != page { page = next; highlight = 0; show() }
    }

    private func step(_ delta: Int) {
        if page * 5 + highlight + delta >= model.candidates.count { model.loadMoreCandidates() }
        let count = model.candidates.count
        guard count > 0 else { return }
        let next = max(0, min(count-1, page * 5 + highlight + delta))
        page = next / 5
        highlight = next % 5
        show()
    }

    func paste() {
        guard !model.busy, !suspended, !closed else { return }
        if !model.isDraft { change(.translate) }
        if let string = NSPasteboard.general.string(forType: .string), !string.isEmpty {
            model.insertPaste(string)
        } else { model.error = "剪贴板里没有文字。" }
        show(immediate:true)
    }

    func retryTranslation() {
        guard liveMode, canInsert, !live.busy, !live.rephrasing, live.retryOriginal || live.canRequestOriginal,
              let failed=live.job, failed==model.liveJob || live.localOverride(for:model.liveJob) else {return}
        pendingFill=nil
        refreshLive(force:true,localOnly:failed.engine == .apple)
    }

    func request(localOnly: Bool = false) {
        if liveMode {
            refreshLive(force: true, localOnly: localOnly)
            return
        }
        guard !suspended, !closed, model.canRequest, model.results.isEmpty else { return }
        manualEditor=target?.editingClientID
        model.request(localOnly: localOnly)
        show()
    }

    func authorizeAndRetry() {
        if liveMode && live.needsAuthorization { refreshLive(force: true, authorize: true); return }
        guard canInsert, model.canRequest, model.error == TranslationIssue.lockedKey.rawValue else { return }
        let previous = model.remote
        model.remote = { try await Cloud.translate($0, interactive: true) }
        request()
        model.remote = previous
    }

    func process(_ stroke: IMEStroke) -> Bool {
        guard !closed else { return false }
        refreshDefaults()
        if handlePrediction(stroke) {return true}
        if stroke.code == 49 && stroke.repeating && suppressSpaceRepeat { return true }
        if stroke.code != 49 { cancelQueuedCommit() }
        else if !stroke.repeating { releasedSpace() }
        guard let field = target as? any WeChatTarget, field.usesWeChatComposition else {
            return route(stroke)
        }
        // The WeChat editor needs a native composition response for consumed
        // keys, even though our compact Rime panel owns the visible spelling.
        if model.isDraft || chatPreedit.isTransient { chatPreedit.cancel() }
        let wasSpelling = !model.roman.isEmpty
        let handled = route(stroke)
        guard handled, !closed, !suspended else { return handled }
        if !model.isDraft && !model.roman.isEmpty {
            chatPreedit.hold(field)
        } else if stroke.isInputModeShortcut {
            // Switching back to direct English with pending pinyin already
            // wrote the literal spelling. All other handled mode switches
            // need a native IMK response on *both* entry and exit.
            if stroke.code == 14 && !model.isDraft && wasSpelling && latin { chatPreedit.cancel() }
            else { chatPreedit.hold(field, briefly: true) }
        } else if model.isDraft && !inline.hasMark && !inline.attempted &&
                    (stroke.isDelete || stroke.flags.intersection([.option, .command, .control]).isEmpty) {
            chatPreedit.hold(field, briefly: true)
        } else {
            chatPreedit.cancel()
        }
        return true
    }

    private func route(_ stroke: IMEStroke) -> Bool {
        let key = stroke.code
        let flags = stroke.flags
        badge?.dismiss()
        if suspended { activate() }
        if model.isDraft && key == 48 && flags.intersection([.command,.option,.control,.shift]) == .shift {
            if !stroke.repeating { toggleEnginePicker() }
            return true
        }
        if choosingEngine {
            choosingEngine = false
            if key == 53 { return true }
            if flags.intersection([.command,.option,.control,.shift]).isEmpty,
               let number = stroke.number, Engine.desktopOptions.indices.contains(number-1) {
                previewWith(Engine.desktopOptions[number-1])
                return true
            }
        }
        if stroke.isDelete { return removeInput(stroke) }
        deletingComposition = false
        if flags.contains(.command) {
            if model.isDraft && !model.busy {
                if [123,124].contains(key) {
                    model.moveCursor(key == 123 ? -1001 : 1001, extending:flags.contains(.shift))
                    show()
                    return true
                }
                if key == 0 && model.roman.isEmpty && !model.draft.isEmpty {
                    model.selectDraft(from:0,to:model.draft.count)
                    return true
                }
                if (key == 8 || key == 7), model.roman.isEmpty, !model.selectionInDraft.isEmpty {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(model.selectedDraftText,forType:.string)
                    if key == 7 { model.backspace();show() }
                    return true
                }
                if key == 9 && !flags.contains(.shift) && model.roman.isEmpty && !model.selectionInDraft.isEmpty {
                    paste()
                    return true
                }
            }
            return false
        }
        if flags.contains(.control) { return false }
        if caps != flags.contains(.capsLock) { caps = flags.contains(.capsLock);bypassCaps = false }
        if model.isDraft && !active && !usingSubscription {
            let preferred = Keys.preferred
            if lastPreference != preferred {
                model.setEngine(preferred)
                lastPreference = preferred
            }
        }
        #if SUIYI_RIME
        if key == 49 &&
           model.typingPreferences?.matchesTranslationSpace(shift: flags.contains(.shift),
                                                            option: flags.contains(.option)) == true {
            if !stroke.repeating { toggleTranslation() }
            return true
        }
        if key == 29 && flags.contains(.option) && !flags.contains(.shift) &&
            !model.roman.isEmpty && model.typingPreferences != nil {
            if !stroke.repeating {
                model.forgetCurrentSpelling()
                firstPage()
                show()
            }
            return true
        }
        #endif
        if flags.contains(.option) {
            switch key {
            case 14: if !stroke.repeating { toggleEnglish() }
            case 36,76,37:
                guard model.mode == .translate, model.canRequest, model.results.isEmpty else { return active }
                request(localOnly: true)
            case 17: if !stroke.repeating { toggleTranslation(pickCurrent:false) }
            case 6:
                if model.isDraft { toggleTranslation(pickCurrent:false) }
                if latin { toggleEnglish() }
            case 9: paste()
            default: return false
            }
            return true
        }
        if !model.isDraft && heldInput != nil { dropHeld() }
        if key == 53 {
            if model.isDraft && !model.busy && model.results.isEmpty {
                if !model.roman.isEmpty { model.discardPinyin(); firstPage(); show() }
                else { clear(); change(.chinese) }
                return true
            }
            guard active else { return false }
            if model.busy || !model.results.isEmpty { model.cancel(); show() }
            else { clear() }
            return true
        }
        if key == 48 && active && !latin { cycle(); return true }
        if model.busy { return true }
        if !model.results.isEmpty {
            if let n = stroke.number, n <= model.results.count {
                choose(model.results[n - 1])
            } else if key == 51 { model.cancel(); show() }
            return true
        }
        if [123,124,115,119].contains(key),
           (model.isDraft && model.roman.isEmpty) || (!model.roman.isEmpty && (model.spellingTail>0 || key==115 || key==119)) {
            let step = key == 115 ? -1001 : (key == 119 ? 1001 : (key == 123 ? -1 : 1))
            model.moveCursor(step,extending:flags.contains(.shift))
            show()
            return true
        }
        if model.roman.isEmpty && liveMode && (key == 36 || key == 76 || (key == 49 && !latin)) {
            if stroke.repeating && key != 49 {return true}
            if model.canRequest { confirmOrQueue() }
            else if !active { change(.chinese) }
            return true
        }
        if latin && model.roman.isEmpty && ![36,76].contains(key) {
            return processLatin(stroke)
        }
        if !model.roman.isEmpty {
            if key == 123 { step(-1); return true }
            if key == 124 { step(1); return true }
            if [126,27,116].contains(key) { move(-1); return true }
            if [125,24,121].contains(key) { move(1); return true }
            if let n = stroke.number {
                if n <= 5, let item = candidates.dropFirst(n-1).first { pick(item) }
                return true
            }
        }
        if [36,76,49].contains(key) {
            if !model.roman.isEmpty {
                if let item = selected {
                    if key == 49 && stroke.repeating { return true }
                    if item.quickID==nil && !item.emojiChoice {pick(item)}
                    else if let first=model.candidates.first {pick(first)}
                } else { model.error = "没有匹配的汉字，请修改拼音。"; show() }
                return true
            }
            guard model.isDraft, active else { punctuation.boundary(); return false }
            if key == 49 { model.type(" "); show() }
            else { request() }
            return true
        }
        if let letter = stroke.letter {
            if model.isDraft && model.roman.isEmpty && flags.contains(.shift) {
                model.typeLiteral(stroke.latinText)
                show()
                return true
            }
            if !model.isDraft && model.roman.isEmpty {
                if flags.contains(.shift) { return false }
                punctuation.boundary()
            }
            model.type(letter)
            firstPage()
            show()
            return true
        }
        guard !flags.contains(.function) else { return false }
        let typed = stroke.text
        guard typed.count == 1, let scalar = typed.unicodeScalars.first, scalar.value >= 32,
              !CharacterSet.controlCharacters.contains(scalar) else { return false }
        if typed == "'" && !model.roman.isEmpty {
            model.type("'")
            firstPage()
            show()
            return true
        }
        let mark = punctuation.resolve(typed)
        if !model.roman.isEmpty {
            guard let option = selected else { return true }
            guard option.engineIndex != nil || option.consumed == model.roman.count else { pick(option); return true }
            pick(option, followedBy: mark ?? typed)
            return true
        }
        if !model.isDraft {
            guard let mark else { return false }
            model.type(mark)
            return true
        }
        guard active else { return false }
        model.type(mark ?? typed)
        firstPage()
        show()
        return true
    }
}
