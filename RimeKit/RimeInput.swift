#if SUIYI_RIME
import Foundation

/// One engine for the process, one composition per active editor. InputMethodKit
/// and the practice app serialize edits on MainActor. No per-key subprocess.
@MainActor
final class RimeInput {
    #if os(iOS)
    // The containing app can read its embedded extension's signed resources.
    // The keyboard also works offline, without an App Group or a writable copy.
    static let directory = Pinyin.keyboardResources.appendingPathComponent("PhoneRime", isDirectory:true)
    #else
    static let directory: URL = {
        let own=Bundle.main.bundleURL
        let keyboard=Bundle.main.bundleIdentifier=="org.suiyi.community.mac" ?
            own.appendingPathComponent("Contents/Helpers/SuiYiCommunityInput.app"):own
        return keyboard.appendingPathComponent("Contents/Resources/CoreRime",isDirectory:true)
    }()
    #endif
    #if os(iOS)
    static let grammar="suiyi-talk-202612.gram"
    #else
    static let grammar="suiyi-talk-202612.gram"
    #endif
    private static let ready: Bool = {
        let files = FileManager.default
        let names = ["build/default.yaml", "build/suiyi.schema.yaml", "build/suiyi.table.bin",
                     "build/suiyi.prism.bin", grammar]
        guard names.allSatisfy({ files.isReadableFile(atPath: directory.appendingPathComponent($0).path) }) else {
            return false
        }
        #if os(iOS)
        let cache = files.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("Rime")
        #else
        let cache = files.homeDirectoryForCurrentUser.appendingPathComponent("Library/Caches/SuiYiCommunity/Rime")
            .appendingPathComponent(Bundle.main.bundleIdentifier ?? "offline-tests")
        #endif
        do { try files.createDirectory(at: cache, withIntermediateDirectories: true) }
        catch { return false }
        guard SYRimeStart(directory.path, cache.path, 0) != 0, let test = SYRimeOpen() else { return false }
        defer { SYRimeClose(test) }
        guard SYRimeSet(test, "nihao") != 0 else { return false }
        SYRimeRead(test, 1)
        return SYRimeCount(test) == 1 && String(cString: SYRimeItem(test, 0)) == "你好"
    }()

    static var version: String? { ready ? String(cString: SYRimeVersion()) : nil }

    private let handle: OpaquePointer
    private(set) var raw = ""
    private(set) var preedit = ""
    private(set) var preview = ""
    private(set) var candidates = [Candidate]()
    private(set) var more = false
    // Decode the visible strip first. Opening or scrolling can ask Rime
    // for more without rebuilding the pending spelling.
    #if os(iOS)
    private static let initialLimit = 12
    #else
    private static let initialLimit = 25
    #endif
    private var limit = RimeInput.initialLimit

    init?() {
        guard Self.ready, let session = SYRimeOpen() else { return nil }
        handle = session
    }

    deinit { SYRimeClose(handle) }

    private func refresh() {
        SYRimeRead(handle, Int32(limit))
        raw = String(cString: SYRimeRaw(handle))
        preedit = String(cString: SYRimePreedit(handle))
        preview = String(cString: SYRimePreview(handle))
        more = SYRimeHasMore(handle) != 0 && limit < 512
        candidates = (0..<Int(SYRimeCount(handle))).compactMap { i in
            let label = String(cString: SYRimeItem(handle, Int32(i)))
            guard !label.isEmpty else { return nil }
            // Rime owns the consumed syllables. The front end must not guess
            // them from the number of Han characters in an abbreviation.
            return Candidate(text: label, consumed: 0, engineIndex: i)
        }
    }

    func reset() {
        SYRimeReset(handle)
        raw = ""
        preedit = ""
        preview = ""
        candidates = []
        limit = Self.initialLimit
        more = false
    }

    /// Resolve a suggested spelling with the same grammar in an isolated
    /// session. Never touch the pending Rime choices, editor or learning.
    func resolvePreview(_ spelling:String) -> String? {
        guard raw.isEmpty, (1...64).contains(spelling.utf8.count),
              spelling.utf8.allSatisfy({ (97...122).contains($0) }),
              SYRimeSet(handle,spelling) != 0 else { return nil }
        defer { SYRimeReset(handle) }
        SYRimeRead(handle,0)
        let text = String(cString:SYRimePreview(handle))
        guard !text.isEmpty, text.unicodeScalars.allSatisfy({
            (0x3400...0x9fff).contains($0.value) || (0x20000...0x323af).contains($0.value)
        }) else { return nil }
        return text
    }

    func append(_ value: String) {
        guard let key = value.utf8.first, value.utf8.count == 1, raw.count < 64 else { return }
        let expected = raw + value
        limit = Self.initialLimit
        _ = SYRimeType(handle, Int32(key))
        refresh()
        // No implicit raw commit, even if a malformed spelling reaches the engine.
        if expected != raw {
            _ = SYRimeSet(handle, expected)
            refresh()
        }
    }

    @discardableResult func replaceSpelling(_ next: String) -> Bool {
        guard next.utf8.count <= 64, next.utf8.allSatisfy({ (97...122).contains($0) || $0 == 39 }) else { return false }
        let before = raw
        limit = Self.initialLimit
        if next.isEmpty { reset(); return true }
        _ = SYRimeSet(handle, next)
        refresh()
        if raw == next { return true }
        _ = SYRimeSet(handle, before)
        refresh()
        return false
    }

    /// Both platforms restore a partial conversion by its selected text.
    /// Indices can move when an unfinished syllable is edited. On failure
    /// leave the whole original spelling available, never commit a prefix.
    func restore(_ spelling:String,choices:[Candidate]) -> [Candidate]? {
        guard replaceSpelling(spelling) else {return nil}
        var applied=[Candidate]()
        var prefix=""
        for old in choices {
            if !candidates.contains(where:{ $0.text==old.text }) {
                includeCandidates(through:max(50,(old.engineIndex ?? 0)+1))
            }
            prefix+=old.text
            guard let match=candidates.first(where:{ $0.text==old.text }),
                  choose(match)==nil,!raw.isEmpty,preedit.hasPrefix(prefix) else {
                _=replaceSpelling(spelling)
                return nil
            }
            applied.append(match)
        }
        return applied
    }

    func backspace() {
        limit = Self.initialLimit
        let before = raw
        let marked = preedit
        _ = SYRimeBackspace(handle)
        refresh()
        // Rime may undo a partial selection first. Otherwise one delete must
        // make progress and can never fall through to the document.
        if before == raw && marked == preedit && !before.isEmpty {
            _ = SYRimeSet(handle, String(before.dropLast()))
            refresh()
        }
    }

    func includeCandidates(through count: Int) {
        guard more, count > limit else { return }
        limit = min(512, ((count+24)/25)*25)
        refresh()
    }

    func expand() {
        guard more else { return }
        limit = min(512, limit + 25)
        refresh()
    }

    func choose(_ candidate: Candidate) -> String? {
        guard let i = candidate.engineIndex, candidates.contains(candidate) else { return nil }
        let before = raw
        guard SYRimeChoose(handle, Int32(i)) != 0 else { return nil }
        let committed = String(cString: SYRimeCommit(handle))
        limit = Self.initialLimit
        refresh()
        if committed.isEmpty { return nil }  // A prefix was chosen, e.g. 你 + hao.
        guard !committed.unicodeScalars.contains(where: { $0.isASCII }) else {
            _ = SYRimeSet(handle, before)
            refresh()
            return nil
        }
        return committed
    }
}
#endif
