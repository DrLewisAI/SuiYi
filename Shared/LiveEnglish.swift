import Foundation
import Observation
import Translation
#if os(macOS)
import Network
#endif

/// A cancellable translation of one editable sentence.
@Observable @MainActor
final class LiveEnglish {
    enum Phase { case idle, waiting, translating, ready, failed }
    private(set) var phase: Phase = .idle
    private(set) var text = ""
    private(set) var source = ""
    private(set) var error: TranslationIssue?
    private(set) var job: Job?
    private(set) var placed = false
    private(set) var retryPreview=false
    var retryOriginal:Bool {phase == .failed || (ready && error != nil)}
    var canRequestOriginal:Bool {source == "本机短句" && wordingCount==1 && job?.engine != .apple && ready && !rephrasing && !retryWording}
    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private var deadline: Task<Void, Never>?
    @ObservationIgnored var timeoutMilliseconds: Int?
    private func responseDeadline(for engine: Engine) -> Int {
        timeoutMilliseconds ?? (Int(engine.requestTimeout * 1000) + 500)
    }
    @ObservationIgnored private var revision = UUID()
    @ObservationIgnored private var tentative = false
    @ObservationIgnored private var cadence=TranslationCadence()
    @ObservationIgnored private var previewWork:Task<Void,Never>?
    @ObservationIgnored var previewDevice:(Job) async throws -> String = { try await LiveEnglish.onDevice($0,preview:true) }
    private(set) var confirmationOnly=false
    private(set) var localPreview:String?
    var previewLabel:String? {
        guard !ready else {return nil}
        if let localPreview {return "本机预览 · " + localPreview}
        if confirmationOnly {return tentative ? "空格选词，再翻译整句":"已暂停自动请求，确认后翻译"}
        return nil
    }
    #if os(macOS)
    @ObservationIgnored var warmHelium: (() -> Void)?
    // A path becoming available is not proof of model access. Only refresh
    // the existing controls. Never resend a draft from a network callback.
    @ObservationIgnored var observePath: (@escaping @MainActor (Bool) -> Void) -> () -> Void = { report in
        let monitor=NWPathMonitor()
        monitor.pathUpdateHandler = { path in
            let online=path.status == .satisfied
            Task { @MainActor in report(online) }
        }
        monitor.start(queue:DispatchQueue.main)
        return { monitor.cancel() }
    }
    @ObservationIgnored private var endObservation:(() -> Void)?
    deinit {endObservation?()}
    @ObservationIgnored private var pathID=UUID()
    private var pathAvailable:Bool?
    private func stopObserving() {
        pathID=UUID()
        endObservation?()
        endObservation=nil
        pathAvailable=nil
    }
    private func observeFailure(_ issue:TranslationIssue?) {
        stopObserving()
        guard issue == .offline || issue == .slow else {return}
        let id=pathID
        endObservation=observePath { [weak self] available in
            guard let self, self.pathID==id else {return}
            self.pathAvailable=available
        }
    }
    var retryMessage:String? {
        if wordings?.interrupted == .changedDetails {return "改写改变了关键细节 · 仍显示上版"}
        guard let issue=error ?? wordings?.interrupted, issue == .offline || issue == .slow else {return nil}
        let label:String
        if pathAvailable == false {label="网络未连接"}
        else if pathAvailable == true {label=issue == .slow ? "网络可用，刚才超时" : "网络可用，刚才连接失败"}
        else {label=issue == .slow ? "请求超时" : "连接失败"}
        return label + (retryWording ? " · 仍显示上版" : (ready ? " · 当前为本机快译" : " · 草稿已保留"))
    }
    @ObservationIgnored private var localRequestedFor:Job?
    func localOverride(for proposed:Job?)->Bool {
        proposed != nil && localRequestedFor==proposed && job?.engine == .apple
    }

    // A warmup never includes the draft. Only explicit entry to automatic
    // Helium mode or an impending Helium request may start a connection.
    func prepareAutomatic(_ engine: Engine) {
        guard engine == .helium, allowed() else { return }
        warmHelium?()
    }
    #endif
    // Short undo history for this composition only. Do not persist a transcript.
    @ObservationIgnored private var recent: [Wordings] = []
    @ObservationIgnored var present: (String) -> Bool = { _ in false }
    @ObservationIgnored var allowed: () -> Bool = { true }
    @ObservationIgnored var local: (Job) async throws -> String = { try await LiveEnglish.onDevice($0) }
    var busy: Bool { (phase == .waiting && !confirmationOnly) || phase == .translating }
    var ready: Bool { phase == .ready && !text.isEmpty }
    var needsAuthorization: Bool { error == .lockedKey }

    /// Wordings belong to exactly one source, target and engine. Index zero
    /// is the first translation. A new request always appends at the end.
    struct Wordings {
        struct Entry {
            let text: String
            let source: String
        }
        let job: Job
        fileprivate var entries: [Entry]
        fileprivate var index = 0
        fileprivate var attempts = 0
        fileprivate var interrupted:TranslationIssue?
        fileprivate var current: Entry { entries[index] }
    }

    private(set) var rephrasing = false
    var retryWording:Bool {wordings?.interrupted != nil && !rephrasing}
    private(set) var rephraseNotice: String?
    private var wordings: Wordings?
    @ObservationIgnored private var navigation = 0
    var wordingCount: Int { wordings?.entries.count ?? 0 }
    // A user may deliberately return to the first version after reading
    // another one. Compare the confirmed form with a different candidate.
    var contrastEnglish:String? {
        guard let wordings,wordings.entries.count>1 else {return nil}
        return wordings.index==0 ? wordings.entries.last?.text:wordings.entries.first?.text
    }
    var wordingIndex: Int { wordings?.index ?? 0 }
    var wordingPosition: String { "\(wordingIndex + 1)/\(wordingCount)" }
    var usingAlternative: Bool { wordingIndex > 0 }
    var canRephrase: Bool {
        ready && job?.engine != .apple && error == nil && source != "英文" &&
        job?.draft.unicodeScalars.contains(where:Self.isHan) == true
    }
    var rephraseTitle: String {
        if retryWording {return "重试改写"}
        return rephrasing ? "改写中" : "换个说法"
    }
    // A fallback or a phrasebook match isn't a model style choice.
    private func fromSelectedModel(_ label:String?) -> Bool {
        guard let label, let job else {return false}
        #if os(macOS)
        if job.engine == .helium && label == Self.subscriptionLabel {return true}
        #endif
        return label == job.engine.rawValue
    }
    #if os(macOS)
    static let subscriptionLabel = "本机订阅工具"
    /// Reopen a manual preview only from the current draft's in-memory
    /// snapshot. Do not run the automatic scheduler just to show it again.
    func restoreManual(_ input:Job) -> Bool {
        guard job == nil, allowed(), let saved=recent.last(where:{$0.job==input}) else {return false}
        job=input
        deliver(saved.current.text,token:revision,label:saved.current.source,restoring:saved)
        return ready
    }
    #endif
    var canLearn:Bool {ready && !rephrasing && error == nil && fromSelectedModel(source)}
    var learningContrast:String? {
        guard let wordings else {return nil}
        let comparison=wordings.index==0 ? wordings.entries.last:wordings.entries.first
        return fromSelectedModel(comparison?.source) ? contrastEnglish:nil
    }

    func snapshot(for input:Job?) -> Wordings? {
        guard canRephrase, let wordings, wordings.job == input else { return nil }
        return wordings
    }

    func remember(_ saved:Wordings) {
        guard !saved.entries.isEmpty, saved.job.mode == .translate else { return }
        recent.removeAll(where:{ $0.job == saved.job })
        recent.append(saved)
        if recent.count > 8 { recent.removeFirst() }
    }

    private static func comparisonKey(_ string:String) -> String {
        string.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    /// For short messages one response can include a fallback. Prefer a
    /// genuinely different turn of phrase when the first repeats a clause.
    static func freshWording(_ suggestions:[Suggestion], excluding previous:[String]) -> String? {
        let seen = Set(previous.map(comparisonKey))
        let lines = suggestions.map {
            $0.text.components(separatedBy:.newlines).joined(separator:" ")
                .trimmingCharacters(in:.whitespacesAndNewlines)
        }.filter {
            let key = comparisonKey($0)
            return !key.isEmpty && !seen.contains(key)
        }
        guard let first = lines.first, lines.count > 1 else { return lines.first }
        func trigrams(_ line:String) -> Set<String> {
            let words = line.lowercased().split { !$0.isLetter && !$0.isNumber }
            guard words.count >= 3 else { return [] }
            return Set((0...(words.count-3)).map { words[$0...($0+2)].joined(separator:" ") })
        }
        let prior = previous.map(trigrams)
        func repeated(_ line:String) -> Int {
            let phrases = trigrams(line)
            return prior.map { $0.intersection(phrases).count }.max() ?? 0
        }
        let overlap = repeated(first)
        if overlap >= 2, let different = lines.dropFirst().first(where:{ repeated($0) < overlap }) {
            return different
        }
        return first
    }

    /// Paging does not call the provider. Updating an existing marked range
    /// must succeed before its visible version number is changed.
    @discardableResult
    func selectWording(at index:Int) -> Bool {
        guard canRephrase, let options = wordings, options.entries.indices.contains(index),
              index != options.index, allowed() else { return false }
        let next = options.entries[index]
        let token = revision
        let updated = present(next.text)
        guard revision == token else { return false }
        if placed && !updated {
            rephraseNotice = "光标有变动，未覆盖当前译文。"
            return false
        }
        navigation &+= 1
        #if os(macOS)
        stopObserving()
        #endif
        wordings?.interrupted=nil
        wordings?.index = index
        rephraseNotice = nil
        text = next.text
        source = next.source
        placed = updated
        return true
    }

    func requestWording(label:String? = nil, provider: @escaping (Job) async throws -> [Suggestion]) {
        guard canRephrase, !rephrasing, let base = job, let options = wordings,
              options.job == base, allowed() else { return }
        let token = revision
        let previousNavigation = navigation
        #if os(macOS)
        stopObserving()
        #endif
        wordings?.interrupted=nil
        var query = base
        query.previousTranslation = text
        query.rewriteIndex = options.attempts
        // Send a bounded set of other versions of this sentence only. The
        // full list stays available locally, including versions not sent.
        var budget = 2200
        let indices = [0] + Array(options.entries.indices.reversed().prefix(7))
        for i in indices where i != options.index {
            let value = options.entries[i].text
            guard !query.earlierWordings.contains(value), value.count <= budget else { continue }
            query.earlierWordings.append(value)
            budget -= value.count
        }
        rephraseNotice = nil
        rephrasing = true
        let limit = responseDeadline(for:base.engine)
        deadline = Task { @MainActor [weak self] in
            do { try await Task.sleep(for:.milliseconds(limit)) } catch { return }
            guard let self, self.revision == token, self.rephrasing else { return }
            self.work?.cancel()
            self.wordingFailed(.slow, navigation:previousNavigation)
        }
        work = Task { @MainActor [weak self] in
            guard let self, !Task.isCancelled, self.revision == token else { return }
            do {
                let results = try await provider(query)
                guard !Task.isCancelled, self.revision == token, self.job == base else { return }
                self.deadline?.cancel()
                self.rephrasing = false
                guard self.allowed() else { return }
                self.wordings?.attempts += 1
                guard let line = Self.freshWording(results,excluding:options.entries.map(\.text)) else {
                    self.rephraseNotice = "和已有版本太相似，未添加。可再换一次。"
                    return
                }
                self.wordings?.entries.append(.init(text:line,source:label ?? base.engine.rawValue))
                // A person browsing old versions while waiting owns the selection.
                if self.navigation == previousNavigation {
                    self.selectWording(at:self.wordingCount-1)
                }
            } catch {
                guard !Task.isCancelled, self.revision == token else { return }
                self.deadline?.cancel()
                self.wordingFailed(error as? TranslationIssue ?? .service, navigation:previousNavigation)
            }
        }
    }

    private func wordingFailed(_ issue:TranslationIssue,navigation old:Int) {
        rephrasing=false
        guard navigation==old else {return}
        if issue == .offline || issue == .slow || issue == .changedDetails {
            wordings?.interrupted=issue
            #if os(macOS)
            observeFailure(issue)
            #endif
        }
        rephraseNotice=issue == .changedDetails ? "改写改变了关键细节，已保留上一版。" : issue.rawValue
    }

    #if os(iOS)
    func clearRephraseNotice() { rephraseNotice = nil }

    /// Keep a completed history only inside this edit, keyed by Job (including
    /// engine). Invalidate the request before touching the next provider.
    func changePhoneProvider() {
        if let wordings {remember(wordings)}
        cancelWork()
    }
    func displayAgain() {
        guard ready, allowed() else { return }
        placed = present(text)
    }
    #endif

    func stop() {
        cadence = TranslationCadence()
        recent.removeAll()
        cancelWork()
    }

    private func clearLocalPreview() {
        previewWork?.cancel()
        previewWork=nil
        confirmationOnly=false
        localPreview=nil
    }

    // A hint on our own panel only. Never mark, commit, learn or revise
    // a document with a provisional translation. Don't request downloads.
    private func preparePreview(_ input:Job, token:UUID, delay:Int) {
        guard input.engine == .helium, !input.isSensitiveStyle,
              input.draft.count>=3, input.draft.count<=180 else {return}
        previewWork=Task { @MainActor [weak self] in
            do {
                try await Task.sleep(for:.milliseconds(delay))
                guard let self, self.revision==token, self.allowed(),self.phase == .waiting else{return}
                let line=try await self.previewDevice(input)
                try Task.checkCancellation()
                guard self.revision==token, self.allowed(), self.phase == .waiting || self.phase == .translating,
                      !line.isEmpty, EnglishDetails(input.draft).matches(line) else{return}
                self.localPreview=line
            } catch { /* Missing language packs leave a normal selection hint. */ }
        }
    }

    private func cancelWork() {
        clearLocalPreview()
        wordings = nil
        navigation = 0
        rephrasing = false
        rephraseNotice = nil
        deadline?.cancel()
        deadline = nil
        work?.cancel()
        work = nil
        revision = UUID()
        text = ""
        source = ""
        error = nil
        job = nil
        phase = .idle
        placed = false
        tentative = false
        retryPreview=false
        #if os(macOS)
        stopObserving()
        localRequestedFor=nil
        #endif
    }

    func refresh(_ proposed: Job?, provisional: Bool, force: Bool = false, immediate: Bool = false,
                 completeReading: Bool = false, localFor:Job? = nil, label:String? = nil,
                 provider: @escaping (Job) async throws -> [Suggestion]) {
        guard let proposed, proposed.mode == .translate,
              !proposed.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            if job != nil || !text.isEmpty { stop(); _ = present("") }
            return
        }
        if proposed == job, phase == .translating || rephrasing {return}
        if !force, proposed == job {
            // The first keystroke of the next syllable can leave liveJob
            // unchanged. Revoke the prefix timer even on that transition.
            guard phase == .waiting, tentative != provisional || (immediate && !provisional) else {return}
        }
        if proposed == job, retryPreview, busy {return}
        if proposed.engine != .apple {
            cadence.observed(provisional:provisional,now:ProcessInfo.processInfo.systemUptime)
        }
        let previewRetry = force && proposed == job && (retryOriginal || retryPreview || canRequestOriginal)
        let oldDraft=job?.draft
        let deleting = !tentative && (oldDraft?.count ?? 0) > proposed.draft.count
        let reusedLocal = proposed == job ? localPreview:nil
        if let current = wordings, current.job != proposed { remember(current) }
        let oldText = text
        let wasPlaced = placed
        cancelWork()
        retryPreview=previewRetry
        #if os(macOS)
        localRequestedFor=localFor
        #endif
        text = oldText
        placed = wasPlaced
        job = proposed
        tentative = provisional
        let token = revision
        let input = proposed.draft
        if !force, let saved = recent.last(where: { $0.job == proposed }) {
            deliver(saved.current.text, token:token, label:saved.current.source, restoring:saved)
            return
        }
        // Only complete, exact, unambiguous messages. Never substitute a
        // phrase inside a sentence or use a fuzzy match for private text.
        if !force, !proposed.writing.style.professional, let phrase = Phrasebook.instant(proposed) {
            deliver(phrase,token:token,label:"本机短句")
            return
        }
        if !input.unicodeScalars.contains(where: Self.isHan) && proposed.language == .english {
            // Names, URLs and English content already in the target language.
            deliver(input, token: token, label: "英文")
            return
        }
        phase = .waiting
        let deliberate=force || immediate
        let plan=cadence.plan(for:proposed,provisional:provisional,deliberate:deliberate,deleting:deleting)
        #if os(macOS)
        if proposed.engine == .helium, allowed(), plan.delay != 0 {warmHelium?()}
        #endif
        localPreview = reusedLocal
        guard let delay=plan.delay else {
            confirmationOnly=true
            if localPreview==nil {
                preparePreview(proposed,token:token,delay:provisional && !completeReading ? 500:330)
            }
            return
        }
        if !deliberate, delay>=480, localPreview==nil {
            preparePreview(proposed,token:token,delay:300)
        }
        let budget = responseDeadline(for:proposed.engine) + delay
        deadline = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .milliseconds(budget)) } catch { return }
            guard let self, self.revision == token, self.busy else { return }
            self.fail(.slow, token: token)
        }
        work = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(delay)) } catch { return }
            guard let self, self.revision == token else { return }
            guard self.allowed() else { self.stop(); return }
            self.phase = .translating
            if proposed.engine != .apple && !deliberate {self.cadence.startedAutomatically()}
            do {
                if proposed.engine == .apple {
                    let value = try await self.local(proposed)
                    self.deliver(value, token: token, label: "本机")
                } else {
                    let items = try await HeliumMeter.$automatic.withValue(!deliberate) {
                        try await provider(proposed)
                    }
                    guard let value = items.first?.text, !value.isEmpty else { throw TranslationIssue.badResponse }
                    self.deliver(value, token: token, label: label ?? proposed.engine.rawValue)
                }
            } catch {
                guard self.revision == token, !Task.isCancelled else { return }
                guard self.allowed() else { self.stop(); return }
                let issue = error as? TranslationIssue ?? .service
                #if os(macOS)
                // The practice app and input method have distinct Keychain
                // authorizations. Never present an Apple fallback as a Gemini comparison.
                if proposed.engine == .deepSeek, issue != .changedDetails, let value = try? await self.local(proposed) {
                    self.deliver(value, token: token, label: "本机快译", issue: issue)
                    return
                }
                #endif
                self.fail(issue, token: token)
            }
        }
    }

    private func fail(_ issue: TranslationIssue, token: UUID) {
        guard revision == token else { return }
        deadline?.cancel()
        deadline = nil
        revision = UUID()
        work?.cancel()
        work = nil
        clearLocalPreview()
        error = issue
        text = ""
        placed = false
        phase = .failed
        retryPreview=false
        #if os(macOS)
        observeFailure(issue)
        #endif
        _ = present("")
    }

    private func deliver(_ value: String, token: UUID, label: String, issue: TranslationIssue? = nil, restoring: Wordings? = nil) {
        guard !Task.isCancelled, revision == token else { return }
        guard allowed() else { stop(); return }
        clearLocalPreview()
        deadline?.cancel()
        deadline = nil
        let singleLine = value.components(separatedBy: .newlines).joined(separator: " ")
        guard !singleLine.isEmpty else { fail(.badResponse, token: token); return }
        if let job, issue == nil && label != "英文" {
            recent.removeAll(where: { $0.job == job })
            wordings = restoring ?? Wordings(job:job,entries:[.init(text:singleLine,source:label)])
        }
        text = singleLine
        source = label
        error = issue
        if let interrupted=wordings?.interrupted {rephraseNotice=interrupted.rawValue}
        retryPreview=false
        #if os(macOS)
        observeFailure(issue ?? wordings?.interrupted)
        #endif
        phase = .ready
        let ok = present(singleLine)
        if revision == token { placed = ok }
    }

    nonisolated static func isHan(_ ch: Unicode.Scalar) -> Bool {
        (0x3400...0x9fff).contains(ch.value) || (0x20000...0x323af).contains(ch.value)
    }

    private static func onDevice(_ job: Job,preview:Bool=false) async throws -> String {
        let local = Job(mode: .translate, engine: .apple, language: job.language, tone: .natural,
                        draft: job.draft)
        if let hit = Phrasebook.match(local)?.first?.text { return hit }
        #if targetEnvironment(simulator)
        throw TranslationIssue.simulator
        #else
        guard #available(iOS 26, macOS 26, *) else { throw TranslationIssue.needsPack }
        if #available(iOS 26.4, macOS 26.4, *),preview {
            let packs=LanguageAvailability(preferredStrategy:.lowLatency)
            guard await packs.status(from:Language.source,to:job.language.locale) == .installed else {
                throw TranslationIssue.needsPack
            }
            try Task.checkCancellation()
            let session=TranslationSession(installedSource:Language.source,target:job.language.locale,preferredStrategy:.lowLatency)
            let text=try await session.translate(job.draft).targetText
            guard !text.isEmpty else {throw TranslationIssue.localError}
            return text
        }
        let status = await LanguageAvailability().status(from: Language.source, to: job.language.locale)
        guard status == .installed else { throw TranslationIssue.needsPack }
        try Task.checkCancellation()
        let session = TranslationSession(installedSource: Language.source, target: job.language.locale)
        let result = try await session.translate(job.draft)
        guard !result.targetText.isEmpty else { throw TranslationIssue.localError }
        return result.targetText
        #endif
    }
}

extension Composer {
    func canChangeWording(_ live:LiveEnglish) -> Bool {
        guard roman.isEmpty, live.canRephrase, !busy, results.isEmpty else { return false }
        #if os(iOS)
        return live === phoneLive && live.job == phoneJob && pendingPhoneCommit == nil
        #else
        return live.job == liveJob
        #endif
    }

    @discardableResult func browseWording(_ live:LiveEnglish, by step:Int) -> Bool {
        guard canChangeWording(live), step == 1 || step == -1 else { return false }
        return live.selectWording(at:live.wordingIndex+step)
    }

    func changeWording(_ live: LiveEnglish) {
        guard canChangeWording(live) else { return }
        live.requestWording { [weak self, weak live] query in
            guard let self, let live, self.canChangeWording(live), self.networkAllowed() else {
                throw TranslationIssue.denied
            }
            #if os(iOS)
            if let issue = self.phoneAccessProblem { throw issue }
            #endif
            try Task.checkCancellation()
            let reply = try await self.remote(query)
            try Task.checkCancellation()
            guard self.canChangeWording(live) else { throw TranslationIssue.badResponse }
            return reply
        }
    }


    #if os(macOS)
    // Wait the full interval on abbreviations, partial selections, non-Han
    // input, edited readings and imported words. Ask Rime for its whole
    // preview rather than guessing how many keys a candidate consumes.
    var hasCompleteHeliumReading: Bool {
        #if SUIYI_RIME
        guard mode == .translate, engine == .helium, language == .english,
              usesRime, roman.utf8.count >= 7, spellingTail == 0,
              let first = candidates.first, first.engineIndex != nil, !first.personalWord,
              first.text.count >= 3, first.text == proposedChinese,
              first.text.unicodeScalars.allSatisfy(LiveEnglish.isHan) else { return false }
        let syllables = reading.split(separator:" ")
        return syllables.count == first.text.count && syllables.joined() == roman &&
            syllables.allSatisfy { piece in piece.contains(where: { "aeiouv".contains($0) }) }
        #else
        return false
        #endif
    }

    func refreshPractice(force: Bool = false, localOnly: Bool = false, authorize: Bool = false, immediate: Bool = false) {
        guard let live = practiceLive else { return }
        if !force && !authorize && !localOnly && live.localOverride(for:liveJob) {return}
        if writing.manual && !force && !localOnly && !authorize {
            if live.job != liveJob {live.stop()}
            return
        }
        guard mode == .translate, var input = liveJob, !busy, results.isEmpty else {
            live.stop()
            return
        }
        if localOnly {
            input = Job(mode: .translate, engine: .apple, language: input.language,
                        tone: .natural, draft: input.draft)
        }
        let provider: (Job) async throws -> [Suggestion]
        if authorize { provider = { try await Cloud.translate($0, interactive: true) } }
        else { provider = remote }
        live.refresh(input, provisional: !roman.isEmpty, force: force, immediate: immediate,
                     completeReading: hasCompleteHeliumReading, localFor:localOnly ? liveJob:nil, provider: provider)
    }

    #endif

    // Never transmit raw pending pinyin. Only use an all-Chinese Rime commit
    // preview when a candidate is available. Single initials are still ambiguous.
    var liveJob: Job? {
        guard mode == .translate else { return nil }
        var text = beforeCursor
        if roman.count >= 2, !candidates.isEmpty {
            #if SUIYI_RIME
            #if os(macOS) || os(iOS)
            // Private imported phrases enter an online request only when
            // the user deliberately confirms one, never while still typing.
            let guess = candidates.first?.personalWord == true ? "" : proposedChinese
            #else
            let guess = proposedChinese
            #endif
            #else
            let guess = candidates.first(where: { $0.consumed == roman.count })?.text ?? ""
            #endif
            if !guess.isEmpty && !guess.unicodeScalars.contains(where: { $0.isASCII && CharacterSet.letters.contains($0) }) {
                text += guess
            }
        }
        text += afterCursor
        guard !text.isEmpty else { return nil }
        return Job(mode: .translate, engine: engine, language: language, tone: tone, draft: text, writing:writing)
    }
}
