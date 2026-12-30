import AppKit

@MainActor
protocol ChromiumTarget: MarkedTarget {
    func markEditEvent(replacing: NSRange)
}

/// Chromium dispatches a raw key to the page even after interpretKeyEvents
/// consumes it, unless it observes a composition before or after the event.
/// A short-lived IMK mark gives this one editing event composition semantics.
/// Never insert a character, read host text, delete backwards or replace a
/// selection. The normal pinyin and translation UI remains out of the document.
@MainActor
final class ChromiumEditProtection {
    private weak var target: (any ChromiumTarget)?
    private var range: NSRange?
    private var clearing: Task<Void, Never>?
    static func applies(to id: String, url: URL?) -> Bool {
        if ["com.google.Chrome", "org.chromium.Chromium", "com.microsoft.edgemac",
            "com.brave.Browser", "company.thebrowser.Browser", "com.vivaldi.Vivaldi",
            "com.operasoftware.Opera", "com.openai.codex"].contains(where: { id == $0 || id.hasPrefix($0 + ".") }) {
            return true
        }
        guard let url else { return false }
        return FileManager.default.fileExists(atPath: url.appendingPathComponent("Contents/Frameworks/Electron Framework.framework").path)
    }

    // In some Chromium sessions IMK reports a stale {0,1} marker while
    // selectedRange correctly tracks the entire marked text, in UTF-16. Only
    // accept the exact range we just requested. Never infer from length alone.
    static func resolve(_ raw: NSRange, selection: NSRange, requested: NSRange) -> NSRange {
        if raw == requested { return raw }
        if raw.location == 0, (raw.length == 1 || raw.length == requested.length),
           selection == requested, requested.length > 0 { return requested }
        return NSRange(location: NSNotFound, length: 0)
    }

    func protect(_ field: any ChromiumTarget) {
        end()
        let caret = field.selection
        let previous = field.marked
        guard caret.location != NSNotFound, caret.length != NSNotFound,
              caret.location >= 0, caret.length >= 0, caret.location < Int.max - caret.length,
              previous.location == NSNotFound || previous.length == 0 else { return }
        let endOfSelection = NSMaxRange(caret)
        // An implicit replacement would erase selected text. Put the transient
        // composition at its boundary instead. Never replace a nonempty range.
        let location = caret.length == 0 ? NSNotFound : endOfSelection
        field.markEditEvent(replacing: NSRange(location: location, length: 0))
        let expected = NSRange(location: endOfSelection, length: 1)
        range = expected
        target = field
        clearing = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .milliseconds(caret.length > 0 ? 24 : 6)) } catch { return }
            self?.end()
        }
    }

    func end() {
        clearing?.cancel()
        clearing = nil
        let pending = range
        range = nil
        let field = target
        target = nil
        guard let pending, let field, field.marked == pending else { return }
        let caret = field.selection
        if caret == pending || caret == NSRange(location: NSMaxRange(pending), length: 0) {
            field.markTranslation("")
        }
    }
}
