import Foundation

/// A build uses one explicitly registered editor. These identifiers never
/// authorize a request, select an account, or resolve an executable on PATH.
enum LocalEditorID: String { case antigravity, codex, claudeCode }

protocol LocalEnglishEditor: AnyObject, Sendable {
    static var id: LocalEditorID { get }
    static var title: String { get }
    static var notice: String { get }
    static var available: Bool { get }
    init() // May prepare a client, never send a prompt here.
    var expired: Bool { get }
    func edit(_ job: Job) async throws -> [Suggestion]
    func cancel()  // Thread-safe and idempotent, also used after completion.
}

@MainActor
enum CommunityEditor {
    // Compile-time registration only. Do not resolve shell commands from
    // preferences, clipboard text, dictionaries, URLs or downloaded scripts.
    static let client: any LocalEnglishEditor.Type = SubscriptionEnglish.self
    static var available: Bool { client.available }
    static var source: String { LiveEnglish.subscriptionLabel }

    static func run(_ editor: any LocalEnglishEditor, job: Job) async throws -> [Suggestion] {
        defer { editor.cancel() }
        guard job.usesCompactEnglish, !HeliumMeter.automatic,
              job.draft.unicodeScalars.contains(where:LiveEnglish.isHan), !editor.expired
        else { throw TranslationIssue.subscriptionUnavailable }
        guard job.payload.utf8.count <= 24_000 else { throw TranslationIssue.tooLong }
        try Task.checkCancellation()
        let results = try await withTaskCancellationHandler {
            try await editor.edit(job)
        } onCancel: { editor.cancel() }
        try Task.checkCancellation()
        // Run the same output checks even if an adapter already decoded the text.
        let texts = results.map(\.text)
        guard (1...(job.canIncludeFallback ? 2 : 1)).contains(texts.count),
              texts.allSatisfy({$0.utf8.count <= 24_000}) else { throw TranslationIssue.badResponse }
        return try Cloud.parse(JSONEncoder().encode(texts),for:job)
    }
}

extension SubscriptionEnglish: LocalEnglishEditor {
    static let id = LocalEditorID.antigravity
    static let title = "Helium 订阅"
    static let notice = "Antigravity 会保留会话"
    static var available: Bool {
        // A presence check must not launch the CLI or inspect its credentials.
        let fs = FileManager.default
        return fs.isExecutableFile(atPath:directory.appendingPathComponent("bin/agy").path)
            && fs.isReadableFile(atPath:directory.appendingPathComponent("session/.agents/agents/suiyi-english.md").path)
    }

    func edit(_ job:Job) async throws -> [Suggestion] {
        try await submit(job).items
    }
}
