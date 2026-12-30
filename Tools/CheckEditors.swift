import Foundation

// Synthetic messages only. No CLI, account, secret, model request or host window.
private final class StubEditor: LocalEnglishEditor, @unchecked Sendable {
    static let id = LocalEditorID.codex
    static let title = "Fixture"
    static let notice = "Offline"
    static let available = true
    private let lock = NSLock()
    private var didCancel = false
    private var count = 0
    var cancelled: Bool { lock.withLock { didCancel } }
    var calls: Int { lock.withLock { count } }
    var expired: Bool { false }
    func cancel() { lock.withLock { didCancel = true } }
    func edit(_ job:Job) async throws -> [Suggestion] {
        lock.withLock { count += 1 }
        if job.draft == "额度不足" {throw TranslationIssue.busy}
        if job.draft == "撤回" { try? await Task.sleep(for:.seconds(5)) }
        let answer = job.previousTranslation == nil ? "Shipping for AB-729 is $18." : "It's $18 to ship AB-729."
        return [Suggestion(text:answer,meaning:"")]
    }
}

@main @MainActor enum CheckEditors {
    static func main() async throws {
        func input(_ text:String,engine:Engine = .helium) -> Job {
            Job(mode:.translate,engine:engine,language:.english,tone:.social,draft:text)
        }
        let original=input("订单 AB-729 的运费是 18 美元。")
        let initial=StubEditor()
        let answer=try await CommunityEditor.run(initial,job:original)
        precondition(initial.calls==1 && initial.cancelled && answer.count==1)
        var again=original
        again.previousTranslation=answer[0].text
        let alternate=try await CommunityEditor.run(StubEditor(),job:again)
        precondition(alternate.first?.text != answer.first?.text)
        for (job,issue) in [(input("订单 AB-729 的运费是 19 美元。"), TranslationIssue.changedDetails),
                            (input("订单 CD-729 的运费是 18 美元。"), .changedDetails),
                            (input("额度不足"), .busy),
                            (input("raw pinyin"), .subscriptionUnavailable),
                            (input("本机",engine:.apple), .subscriptionUnavailable),
                            (input(String(repeating:"文",count:9000)), .tooLong)] {
            let stub=StubEditor()
            do { _=try await CommunityEditor.run(stub,job:job); preconditionFailure("Unexpected success") }
            catch let error as TranslationIssue {
                precondition(error==issue && stub.cancelled)
                precondition(stub.calls == (issue == .busy || issue == .changedDetails ? 1:0))
            }
        }
        let automatic=StubEditor()
        do {
            _=try await HeliumMeter.$automatic.withValue(true) {
                try await CommunityEditor.run(automatic,job:original)
            }
            preconditionFailure("Automatic submission")
        } catch TranslationIssue.subscriptionUnavailable {
            precondition(automatic.calls==0 && automatic.cancelled)
        }
        let slow=StubEditor()
        let task=Task {try await CommunityEditor.run(slow,job:input("撤回"))}
        for _ in 0..<100 where slow.calls==0 {try await Task.sleep(for:.milliseconds(10))}
        precondition(slow.calls==1)
        task.cancel()
        do { _=try await task.value; preconditionFailure("Stale result accepted") }
        catch is CancellationError { precondition(slow.cancelled) }
        print("PASS local adapter contract · initial, rewrite, details, quota, eligibility, size, confirmation, cancellation")
    }
}
