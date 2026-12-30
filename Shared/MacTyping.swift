#if os(macOS)
import Foundation
import CryptoKit
import Darwin

/// Per-user preference for a short, already-confirmed Rime candidate.
/// The learning file stores no raw text. Imported words are a separate, local, read-only file.
@MainActor final class MacTyping {
    static let shared = MacTyping(directory: FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/SuiYiCommunity/Typing", isDirectory: true))

    enum Shortcut: String, Codable, CaseIterable {
        case shiftSpace = "⇧ 空格"
        case optionSpace = "⌥ 空格"
        case original = "仅 ⌥T"
    }

    private struct Choice: Codable, Equatable {
        let token: String
        var strength: Int
        var index: Int
    }
    private struct Preferences: Codable {
        var salt = UUID().uuidString
        var learning = true
        var useImported: Bool?
        var mutedSpellings: Set<String>?
        var shortcut = Shortcut.shiftSpace
        var ranks: [String:[Choice]] = [:]
    }
    static let maxSpellings = 768
    private let directory: URL
    private let file: URL
    private var preferences = Preferences()
    private struct Revision: Equatable {
        let inode: UInt64
        let seconds: Int
        let nanoseconds: Int
    }
    private var loadedRevision: Revision?
    private struct Adjustment {
        let ticket:UUID
        let saved:Revision
        let time:TimeInterval
        let ranks:[String:[Choice]]
    }
    private var adjustment:Adjustment?
    private var importedRevision: Revision?
    private(set) var imported: SogouLexicon?
    var importEnabled: Bool { preferences.useImported ?? true }
    private func revision(_ file: URL) -> Revision? {
        // NSURL caches resource values and two atomic saves can have the
        // same timestamp. lstat also observes the replacement inode.
        var info = stat()
        guard lstat(file.path, &info) == 0 else { return nil }
        return Revision(inode:info.st_ino,seconds:info.st_mtimespec.tv_sec,nanoseconds:info.st_mtimespec.tv_nsec)
    }
    private(set) var lastSaveFailed = false
    var enabled: Bool { preferences.learning }
    var shortcut: Shortcut { preferences.shortcut }
    var count: Int { preferences.ranks.count }

    init(directory: URL) {
        self.directory = directory
        file = directory.appendingPathComponent("preferences-v1.plist")
        reload()
    }

    /// Check once at the start of composition and on a shortcut, never for
    /// every candidate. The practice app and the system input method share it.
    func reload() {
        let url = directory.appendingPathComponent(SogouLexicon.filename)
        let sourceRevision = revision(url)
        if sourceRevision != importedRevision {
            imported = sourceRevision == nil ? nil : SogouLexicon(url:url)
            importedRevision = sourceRevision
        }
        let current = revision(file)
        guard current != loadedRevision else { return }
        if current == nil {
            loadedRevision = nil
            preferences = Preferences()
            return
        }
        guard let data = try? Data(contentsOf:file), data.count < 1_000_000,
              let state = try? PropertyListDecoder().decode(Preferences.self, from:data) else {
            lastSaveFailed = true
            preferences.learning = false
            return
        }
        preferences = state
        loadedRevision = current
        lastSaveFailed = false
    }

    private func edit(expected:Revision?=nil,_ update: (inout Preferences) -> Void) {
        do {
            try FileManager.default.createDirectory(at:directory, withIntermediateDirectories:true,
                                                    attributes:[.posixPermissions:0o700])
            let descriptor = open(directory.appendingPathComponent("update.lock").path,
                                  O_CREAT | O_RDWR | O_CLOEXEC | O_NOFOLLOW, 0o600)
            guard descriptor >= 0 else { lastSaveFailed = true; return }
            defer { close(descriptor) }
            guard flock(descriptor, LOCK_EX | LOCK_NB) == 0 else { lastSaveFailed = true; return }
            defer { flock(descriptor,LOCK_UN) }
            reload()
            if let expected, loadedRevision != expected {return}
            adjustment=nil
            var next = preferences
            update(&next)
            let encoder = PropertyListEncoder()
            encoder.outputFormat = .binary
            try encoder.encode(next).write(to:file,options:.atomic)
            preferences = next
            loadedRevision = revision(file)
            lastSaveFailed = false
        } catch { lastSaveFailed = true }
    }

    func matchesTranslationSpace(shift: Bool, option: Bool) -> Bool {
        guard shift != option else { return false }
        reload()
        return shortcut == (shift ? .shiftSpace : .optionSpace)
    }

    func setEnabled(_ value: Bool) { edit { $0.learning = value } }
    func setShortcut(_ value: Shortcut) { edit { $0.shortcut = value } }
    func setImportEnabled(_ value: Bool) {
        edit { $0.useImported = value }
    }
    func forgetAll() {
        edit {
            $0.ranks.removeAll()
            $0.mutedSpellings = nil
            $0.salt = UUID().uuidString
        }
    }

    private static func token(_ value: String, salt: String) -> String {
        Data(SHA256.hash(data:Data((salt + "|" + value).utf8)).prefix(16)).base64EncodedString()
    }
    private static func valid(_ raw: String) -> Bool {
        (1...64).contains(raw.utf8.count) && raw.utf8.allSatisfy { (97...122).contains($0) || $0 == 39 }
    }
    static func isShortWord(_ value: String) -> Bool {
        (1...6).contains(value.unicodeScalars.count) && value.unicodeScalars.allSatisfy {
            (0x3400...0x9fff).contains($0.value) || (0x20000...0x323af).contains($0.value)
        }
    }
    private func choices(_ spelling: String) -> [Choice] {
        guard enabled, !preferences.ranks.isEmpty, Self.valid(spelling) else { return [] }
        return preferences.ranks[Self.token(spelling,salt:preferences.salt)] ?? []
    }
    func desiredCount(_ spelling: String) -> Int {
        guard let index = choices(spelling).first(where: { $0.strength >= 2 })?.index else { return 25 }
        return min(512, max(25, index + 1))
    }

    func withImports(_ options: [Candidate], for spelling: String, preview: String) -> [Candidate] {
        guard let imported, importEnabled else { return options }
        if let muted = preferences.mutedSpellings, !muted.isEmpty,
           muted.contains(Self.token(spelling,salt:preferences.salt)) { return options }
        return imported.merged(options,spelling:spelling,preview:preview)
    }

    /// Reorder whole Candidate values, preserving their original engineIndex.
    /// Only previously confirmed complete candidates can move to the front.
    func promote(_ options: [Candidate], for spelling: String) -> [Candidate] {
        guard let winner = choices(spelling).first(where: { $0.strength >= 2 }),
              let i = options.firstIndex(where: {
                  Self.token(spelling + "|" + $0.text, salt:preferences.salt) == winner.token
              }), i != 0 else { return options }
        var result = options
        result.insert(result.remove(at:i),at:0)
        return result
    }

    @discardableResult
    func learn(_ item: Candidate, for spelling: String, committed: String, wasFirst: Bool? = nil) -> UUID? {
        let index = item.engineIndex ?? (item.personalWord ? 0 : -1)
        guard enabled, Self.valid(spelling), (0..<512).contains(index),
              item.text == committed, Self.isShortWord(committed) else { return nil }
        let old = choices(spelling)
        // Ordinary first choices need no record until a preference exists.
        if old.isEmpty && (wasFirst ?? (index == 0)) { return nil }
        if let first = old.first, first.strength == 3, first.index == index,
           first.token == Self.token(spelling + "|" + committed, salt:preferences.salt) { return nil }
        var original:[String:[Choice]]?
        edit { state in
            guard state.learning else { return }
            original=state.ranks
            let key = Self.token(spelling,salt:state.salt)
            let token = Self.token(spelling + "|" + committed,salt:state.salt)
            let prior = state.ranks[key] ?? []
            let votes = prior.first(where: { $0.token == token })?.strength ?? 0
            let chosen = Choice(token:token,strength:min(3,votes+1),index:index)
            var next = [chosen]
            // One slip should not evict a word that already won. Two
            // consecutive confirmations of an alternative can replace it.
            if chosen.strength < 2, let winner = prior.first(where: { $0.token != token && $0.strength >= 2 }) {
                next.append(winner)
            }
            if state.ranks[key] == nil && state.ranks.count >= Self.maxSpellings {
                let weakest = state.ranks.first(where: { ($0.value.first?.strength ?? 0) < 2 })?.key
                if let expired = weakest ?? state.ranks.keys.first { state.ranks.removeValue(forKey:expired) }
            }
            state.ranks[key] = next
        }
        guard let original,!lastSaveFailed,let rev=loadedRevision else {return nil}
        let id=UUID()
        adjustment=Adjustment(ticket:id,saved:rev,time:ProcessInfo.processInfo.systemUptime,ranks:original)
        return id
    }

    /// Retraction is scoped to the original editor AND the stored revision.
    /// A concurrent update to settings, imports or another field always wins.
    func retract(_ ticket:UUID) {
        guard let last=adjustment,last.ticket==ticket else {return}
        adjustment=nil
        guard ProcessInfo.processInfo.systemUptime-last.time < 1.5 else {return}
        edit(expected:last.saved) { state in state.ranks=last.ranks }
    }

    func forget(_ spelling: String) {
        guard Self.valid(spelling) else { return }
        edit { state in
            let token = Self.token(spelling,salt:state.salt)
            state.ranks.removeValue(forKey:token)
            if state.useImported != false, let imported, !imported.lookup(spelling).isEmpty {
                var muted = state.mutedSpellings ?? []
                if muted.count >= Self.maxSpellings, let oldest = muted.first { muted.remove(oldest) }
                muted.insert(token)
                state.mutedSpellings = muted
            }
        }
    }
}
#endif
