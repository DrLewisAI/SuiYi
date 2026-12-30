import AppKit

enum ManualDestination: Equatable {
    case caret
    // The current input client owns its insertion point but does not
    // expose a numeric range. Only a user-confirmed preview may use it.
    case currentInsertion
    case moved
    case selected(NSRange)
    case verifyEmpty
    case possiblyInserted
    case unavailable
}

/// SuiYi never deletes characters from the host to revise a translation. Only
/// the active IMK marked range is editable. Losing that range stops auto-writes.
@MainActor
protocol MarkedTarget: AnyObject {
    var editingClientID: ObjectIdentifier? { get }
    var selection: NSRange { get }
    var marked: NSRange { get }
    var usesWebPreview: Bool { get }
    var acceptsCurrentInsertion: Bool { get }
    func markTranslation(_ text: String)
    func insertOutput(_ text: String)
    func dispatchTranslation(_ text: String, to editor: ObjectIdentifier) -> Bool
}

extension MarkedTarget {
    var usesWebPreview: Bool { false }
    var acceptsCurrentInsertion: Bool { usesWebPreview }
    func dispatchTranslation(_ text: String, to editor: ObjectIdentifier) -> Bool {
        guard editingClientID == editor else { return false }
        insertOutput(text)
        return true
    }
}

@MainActor
final class MarkedTranslation {
    private weak var target: (any MarkedTarget)?
    private var editingClientID: ObjectIdentifier?
    private var origin: Int?
    private var owned: NSRange?
    private var last = ""
    private(set) var detached = false
    private(set) var attempted = false
    private var writing = false
    private var knownSelection = false
    var hasMark: Bool { owned != nil }

    func begin(_ field: any MarkedTarget) {
        guard !writing, !attempted, origin == nil else { return }
        if target == nil && editingClientID == nil { target = field }
        guard target === field else { return }
        // Missing metadata is transient. Bind on input or explicit acceptance,
        // never from a model completion. A different non-nil ID cannot take over.
        guard let client = field.editingClientID else { return }
        if editingClientID == nil { editingClientID = client }
        guard client == editingClientID, !detached else { return }
        let caret = field.selection
        observe(caret)
        guard caret.location != NSNotFound, caret.location >= 0 else { return }
        guard caret.length == 0, !Self.valid(field.marked) else { detached = true; return }
        origin = caret.location
    }

    private func observe(_ range: NSRange) {
        if range.location != NSNotFound, range.location >= 0, range.length == 0 {
            knownSelection = false
        } else if range.length > 0 && range.length != NSNotFound {
            knownSelection = true
        }
    }

    private static func valid(_ range: NSRange) -> Bool {
        range.location != NSNotFound && range.length != NSNotFound && range.length > 0
    }

    private func sameClient(_ field: any MarkedTarget) -> Bool {
        guard target === field else { return false }
        return editingClientID != nil && field.editingClientID == editingClientID
    }

    private func matches(_ target: any MarkedTarget) -> Bool {
        guard sameClient(target) else { return false }
        let caret = target.selection
        guard !detached, let origin, caret.location != NSNotFound else { return false }
        if let owned {
            // AppKit can report the exact marked string as selected to an IMK
            // server, even when the insertion point is at its trailing edge.
            guard target.marked == owned else { return false }
            return caret == owned || (caret.length == 0 && caret.location == NSMaxRange(owned))
        }
        return caret.length == 0 && caret.location == origin && !Self.valid(target.marked)
    }

    @discardableResult
    func update(_ value: String) -> Bool {
        guard !writing, let target, let origin else { return false }
        if value.isEmpty && !hasMark { return true }
        guard value.utf16.count < Int.max-origin, matches(target) else {
            detached = true
            return false
        }
        if last == value && hasMark { return true }
        writing = true
        defer { writing = false }
        attempted = true
        target.markTranslation(value)
        if value.isEmpty {
            owned = nil
            last = ""
            if !Self.valid(target.marked), target.selection == NSRange(location: origin, length: 0) {
                reset()
            }
            return true
        }
        let next = NSRange(location: origin, length: value.utf16.count)
        guard target.marked == next else {
            // A client may have committed text immediately or rejected the mark.
            // Do not write a second copy automatically in either case.
            detached = true
            owned = nil
            return false
        }
        last = value
        owned = next
        return true
    }

    // The original anchor only restricts automatic replacements. A user can
    // deliberately move the caret before accepting a preview. An earlier write
    // that may have been committed by the host is never replayed.
    func manualDestination(in field: any MarkedTarget) -> ManualDestination {
        guard !writing, sameClient(field) else { return .unavailable }
        if attempted {
            // A rejected mark may leave the insertion point exactly where
            // we started. A deliberate click can recover this case. Ordinary
            // confirmation, focus callbacks and key repeats must not retry.
            if detached, !hasMark, let origin, origin >= 0, origin != NSNotFound,
               !Self.valid(field.marked), field.selection == NSRange(location:origin,length:0) {
                return .verifyEmpty
            }
            return .possiblyInserted
        }
        guard !Self.valid(field.marked) else { return .unavailable }
        let caret = field.selection
        observe(caret)
        if caret.location == NSNotFound, caret.length == 0 || caret.length == NSNotFound,
           !knownSelection, !hasMark, field.acceptsCurrentInsertion {
            return .currentInsertion
        }
        guard caret.location != NSNotFound, caret.location >= 0,
              caret.length >= 0, caret.length < Int.max - caret.location else { return .unavailable }
        return caret.length == 0 ? .caret : .selected(caret)
    }

    @discardableResult
    func insertPreview(_ value: String, in field: any MarkedTarget,
                       replacing selection: NSRange? = nil) -> Bool {
        guard !value.isEmpty, !writing, !attempted, !hasMark, target === field else { return false }
        if editingClientID == nil { begin(field) }
        switch (manualDestination(in:field), selection) {
        case (.caret, nil), (.currentInsertion, nil): break
        case (.selected(let actual), .some(let expected)) where actual == expected: break
        default: return false
        }
        return dispatch(value, to:field)
    }

    func fillAfterUserChecked(_ value: String, in field: any MarkedTarget) -> Bool {
        guard !value.isEmpty, manualDestination(in:field) == .verifyEmpty else { return false }
        return dispatch(value, to:field)
    }

    func finish(_ value: String) -> Bool {
        guard !writing, hasMark, let target else { return false }
        guard !detached, matches(target) else { return false }
        return dispatch(value, to:target)
    }

    // Do not consume the draft if the editor disappeared between validation
    // and dispatch. IMK insertText is void, so never retry after dispatch.
    private func dispatch(_ value: String, to field:any MarkedTarget) -> Bool {
        guard !writing, let editingClientID, target === field else { return false }
        writing = true
        defer { writing = false }
        guard field.dispatchTranslation(value, to:editingClientID) else { return false }
        reset()
        return true
    }

    func cancel() {
        if hasMark { _ = update("") }
        reset()
    }
    func reset() {
        target = nil
        editingClientID = nil
        knownSelection = false
        origin = nil
        owned = nil
        detached = false
        attempted = false
        last = ""
    }
}
