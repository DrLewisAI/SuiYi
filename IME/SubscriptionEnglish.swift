import Foundation
import Security

/// One explicitly requested Antigravity editing task. No API key, shared
/// conversation, background prompts, automatic credit overages or retries.
final class SubscriptionEnglish: @unchecked Sendable {
    static let directory = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/SuiYiCommunity/Antigravity",isDirectory:true)
    static let model = "gemini-helium-low"
    static let editor = "suiyi-english"
    static let settings = #"{"modelProvider":"","useG1Credits":false,"agentMode":"","toolPermission":"strict","allowNonWorkspaceAccess":false,"permissions":{"deny":["command(*)","read_file(*)","write_file(*)","read_url(*)","execute_url(*)","mcp(*)"]}}"#
    static let arguments = ["--no-server","--settings",settings,"--agent",editor,
                            "--model",model,"--disable-slash-commands","--input-format","stream-json",
                            "--output-format","stream-json","--print-timeout","18s"]
    static var environment:[String:String] {
        // Do not inherit BYOK, Vertex or external credential variables.
        ProcessInfo.processInfo.environment.filter {
            ["USER","HOME","LOGNAME","LANG","LC_ALL","TMPDIR","__CF_USER_TEXT_ENCODING"].contains($0.key)
        }.merging(["PATH":"/usr/bin:/bin:/usr/sbin:/sbin"]){ _,new in new }
    }
    struct Answer {
        let items:[Suggestion]
        let launch:TimeInterval
        let ready:TimeInterval
        let sent:TimeInterval
        let returned:TimeInterval
        let cliSeconds:Double?
    }
    private static var now:TimeInterval { ProcessInfo.processInfo.systemUptime }
    private let created = now
    var expired:Bool { Self.now-created > 40 }
    private let child = Child()
    private let inbox:AsyncStream<Job>.Continuation
    private let work:Task<Answer,Error>
    private let deadline:Task<Void,Never>

    init() {
        let channel = AsyncStream<Job>.makeStream(bufferingPolicy:.bufferingOldest(1))
        inbox = channel.continuation
        let process = child
        work = Task.detached(priority:.userInitiated) {
            do {
                return try await Self.run(process, jobs:channel.stream)
            } catch {
                await process.stop()
                throw error
            }
        }
        // Expire an unsubmitted, pre-launched task without sending any text.
        deadline = Task.detached { [work,inbox] in
            do { try await Task.sleep(for:.seconds(63)) } catch {return}
            inbox.finish()
            work.cancel()
            await process.stop()
        }
    }
    deinit { cancel() }
    func cancel() {
        deadline.cancel()
        inbox.finish()
        work.cancel()
        Task { [child] in await child.stop() }
    }

    func submit(_ job:Job) async throws -> Answer {
        guard job.usesCompactEnglish, !job.draft.isEmpty,
              job.draft.unicodeScalars.contains(where:LiveEnglish.isHan) else {throw TranslationIssue.subscriptionUnavailable}
        guard job.payload.utf8.count <= 24_000 else {throw TranslationIssue.tooLong}
        try Task.checkCancellation()
        guard case .enqueued = inbox.yield(job) else {throw TranslationIssue.subscriptionUnavailable}
        inbox.finish()
        return try await withTaskCancellationHandler {
            let answer=try await work.value
            try Task.checkCancellation()
            return answer
        } onCancel: { self.cancel() }
    }

    /// All potentially blocking launch and pipe operations are off the IME thread.
    private actor Child {
        private let process = Process()
        private let input = Pipe()
        private var finished = false
        private var stopped = false
        private func verify(_ url:URL) throws {
            var code:SecStaticCode?
            var requirement:SecRequirement?
            let rule = #"anchor apple generic and identifier "cli" and certificate leaf[subject.OU] = "EQHXZ8M8AV""#
            guard SecStaticCodeCreateWithPath(url as CFURL,[],&code)==errSecSuccess,let code,
                  SecRequirementCreateWithString(rule as CFString,[],&requirement)==errSecSuccess,let requirement,
                  SecStaticCodeCheckValidity(code,[],requirement)==errSecSuccess else {
                throw TranslationIssue.subscriptionUnavailable
            }
        }
        func start() throws -> FileHandle {
            let executable = directory.appendingPathComponent("bin/agy")
            let cwd = directory.appendingPathComponent("session",isDirectory:true)
            let profile = cwd.appendingPathComponent(".agents/agents/\(editor).md")
            try verify(executable)
            guard !stopped, !Task.isCancelled, FileManager.default.isReadableFile(atPath:profile.path) else {
                throw TranslationIssue.subscriptionUnavailable
            }
            let output = Pipe()
            process.executableURL = executable
            process.arguments = arguments
            process.environment = environment
            process.currentDirectoryURL = cwd
            process.standardInput = input
            process.standardOutput = output
            process.standardError = FileHandle.nullDevice
            guard fcntl(input.fileHandleForWriting.fileDescriptor,F_SETNOSIGPIPE,1) != -1 else {
                throw TranslationIssue.subscriptionUnavailable
            }
            try process.run()
            return output.fileHandleForReading
        }
        func send(_ job:Job) throws {
            guard !stopped, !Task.isCancelled, process.isRunning else {throw CancellationError()}
            let request:[String:Any] = ["event":"user","message":["content":job.transportInstruction+"\n"+job.payload]]
            var data = try JSONSerialization.data(withJSONObject:request)
            data.append(10)
            try input.fileHandleForWriting.write(contentsOf:data)
            try input.fileHandleForWriting.close()
        }
        func complete() {
            finished=true
            // The result is final. Do not block the editor on CLI housekeeping.
            let process = process
            Task { try? await Task.sleep(for:.seconds(4)); if process.isRunning {process.terminate()} }
        }
        func stop() {
            guard !stopped, !finished else {return}
            stopped=true
            try? input.fileHandleForWriting.close()
            if process.isRunning {process.terminate()}
        }
    }

    private static func run(_ child:Child,jobs:AsyncStream<Job>) async throws -> Answer {
        let launch=now
        let output=try await child.start()
        defer { try? output.close() }
        var ready:TimeInterval=0, sent:TimeInterval=0, received=0
        var active:Job?
        for try await line in output.bytes.lines {
            try Task.checkCancellation()
            received += line.utf8.count
            guard received <= 512_000,
                  let object=try JSONSerialization.jsonObject(with:Data(line.utf8)) as? [String:Any] else {
                throw TranslationIssue.badResponse
            }
            switch object["event"] as? String {
            case "init":
                guard active == nil, let info=object["init"] as? [String:Any],
                      info["model"] as? String == model, info["agent"] as? String == editor,
                      info["permission_mode"] as? String == "strict" else { throw TranslationIssue.subscriptionUnavailable }
                ready=now
                var iterator=jobs.makeAsyncIterator()
                guard let job=await iterator.next() else {throw CancellationError()}
                try Task.checkCancellation()
                active=job
                sent=now
                try await child.send(job)
            case "step_update":
                guard let step=object["step_update"] as? [String:Any],
                      let type=step["step_type"] as? String, ["user_input","agent_response"].contains(type) else {
                    throw TranslationIssue.subscriptionUnavailable
                }
            case "result":
                guard let job=active,let result=object["result"] as? [String:Any],
                      result["status"] as? String == "SUCCESS",result["num_turns"] as? Int == 1,
                      let raw=result["response"] as? String else {throw TranslationIssue.subscriptionUnavailable}
                await child.complete()
                let items=try parse(raw,for:job)
                return Answer(items:items,launch:launch,ready:ready,sent:sent,returned:now,
                              cliSeconds:result["duration_seconds"] as? Double)
            default: throw TranslationIssue.subscriptionUnavailable
            }
        }
        throw TranslationIssue.subscriptionUnavailable
    }
    static func parse(_ raw:String,for job:Job) throws -> [Suggestion] {
        var reply=raw.trimmingCharacters(in:.whitespacesAndNewlines)
        if (reply.hasPrefix("```json\n") || reply.hasPrefix("```\n")),
           reply.hasSuffix("\n```"), let lf=reply.firstIndex(of:"\n") {
            reply=String(reply[reply.index(after:lf)...].dropLast(4))
        }
        return try Cloud.parse(Data(reply.utf8),for:job)
    }
}
