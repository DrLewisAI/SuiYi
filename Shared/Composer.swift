import Foundation
import Observation
import Translation

@MainActor @Observable
final class Composer {
    enum Layout { case pinyin, latin, symbols }
    struct LocalTask: Identifiable {
        let id: UUID
        let job: Job
    }
    @ObservationIgnored var expressions:ExpressionSession?
    @ObservationIgnored private var recent=RecentChoices()
    @ObservationIgnored var shelf:PersonalShelf?
    @ObservationIgnored var quickInsertion:((String)->Bool)?
    var sensitiveField=false
    var writing=WritingSettings()
    func applyWriting(_ value:WritingSettings){
        guard !isDraft,roman.isEmpty else {return}
        writing=value
        language=value.language
    }
    private func includePersonal(_ whole:Bool) {
        guard let shelf,whole,!roman.isEmpty,!isDraft,layout == .pinyin,!sensitiveField else {return}
        #if os(iOS)
        if !privateField {candidates=shelf.ranked(candidates,raw:roman)}
        #else
        candidates=shelf.ranked(candidates,raw:roman)
        #endif
        if !shelf.topics.isEmpty,let opts=expressions?.store.options,opts.domains,
           candidates.first?.personalWord != true,
           let term=WorkVocabulary.matching(roman).first(where:{shelf.topics.contains($0.group) && opts.allows($0)}),
           let i=candidates.firstIndex(where:{$0.text==term.word}),i>0 {
            #if os(iOS)
            let mayUseTopic = !privateField
            #else
            let mayUseTopic = true
            #endif
            if mayUseTopic {candidates.insert(candidates.remove(at:i),at:0)}
        }
        let clips=shelf.predictions(roman)
        let emoji=["bq","biaoqing","emoji"].contains(roman) ? Array(KeyboardLook.current.available.prefix(12)):[]
        guard !clips.isEmpty || !emoji.isEmpty else {return}
        // Never make a private item the default, even for an unknown spelling.
        if candidates.isEmpty {candidates=[Candidate(text:roman,consumed:roman.count)]}
        candidates.insert(contentsOf:clips.prefix(4).map{
            Candidate(text:"✦ "+$0.label,consumed:roman.utf8.count,quickID:$0.id)
        },at:1)
        candidates.insert(contentsOf:emoji.map{Candidate(text:$0,consumed:roman.count,emojiChoice:true)},at:1+min(4,clips.count))
    }
    func pickEmoji(_ value:String) {
        guard !busy,!sensitiveField,roman.isEmpty,LookPreferences.emoji(value) else{return}
        #if os(iOS)
        guard verifyPhoneField() else {return}
        #endif
        typeLiteral(value)
        if error==nil,!sensitiveField {KeyboardLook.current.remember(value)}
    }
    func insertQuick(_ choice:Candidate)->Bool {
        guard let id=choice.quickID,!sensitiveField,!isDraft,!busy,layout == .pinyin,
              candidates.contains(choice),let shelf,let entry=shelf.resolve(id,raw:roman) else{return false}
        #if os(iOS)
        guard verifyPhoneField(),!sensitiveField else {return false}
        #endif
        if let quickInsertion {
            guard quickInsertion(entry.value) else {return false}
        } else {insert(entry.value)}
        shelf.used(id)
        cancel()
        expressions?.boundary()
        #if os(iOS)
        breakPhoneContext()
        #endif
        setRoman("")
        return true
    }

    var usesPersonalRanking:Bool {
        guard !sensitiveField else {return false}
        #if os(iOS)
        return !privateField && (phoneLearning?.enabled ?? true)
        #else
        return typingPreferences?.enabled ?? true
        #endif
    }
    func confirmLocalText(_ word:String,code:String?,mark:String) {
        recent.finish()
        guard !isDraft,!sensitiveField,layout == .pinyin else {expressions?.boundary();return}
        #if os(iOS)
        guard !privateField else {expressions?.boundary();return}
        #endif
        expressions?.commit(word,code:code,punctuation:!mark.isEmpty,learn:usesPersonalRanking)
    }
    private var canUseRecent:Bool {
        guard usesPersonalRanking, !isDraft, layout == .pinyin, expressions?.store.options.learn != false else {return false}
        #if os(macOS)
        return expressions?.writes==true
        #else
        return true
        #endif
    }
    private func recentKey(_ raw:String)->RecentChoices.Key {
        #if os(macOS)
        let preceding=expressions?.lastWord
        #else
        let preceding=activeContext
        #endif
        return .init(raw,after:preceding?.word,prior:preceding?.prior)
    }
    func discardRecent() {
        recent=RecentChoices()
        finishRetraction()
    }
    func finishRetraction() {
        recent.finish()
        #if os(macOS) && SUIYI_RIME
        rankingTicket=nil
        #endif
    }
    func retractSelection(){
        recent.retract()
        expressions?.undo()
        #if os(macOS) && SUIYI_RIME
        if let rankingTicket {typingPreferences?.retract(rankingTicket)}
        rankingTicket=nil
        #endif
    }
    /// Called only by an actual candidate tap, number or highlighted choice.
    /// Never learn a partial selection, a generated correction or a shortcut.
    func selectCandidate(_ choice:Candidate,followedBy mark:String="") {
        guard candidates.contains(choice) else {return}
        #if os(iOS)
        guard verifyPhoneField() else {return}
        let whole=partialChoices.isEmpty
        #else
        let whole=prefixPicks.isEmpty
        #endif
        let eligible=canUseRecent && !roman.isEmpty && whole && mark.isEmpty &&
            choice.quickID==nil && !choice.emojiChoice && !choice.composedPhrase &&
            (choice.commitsWhole || choice.engineIndex != nil) && ExpressionBook.safe(choice.text,max:6)
        let previous=eligible && choice != candidates.first ? recentKey(roman):nil
        accept(choice,followedBy:mark)
        if let previous, roman.isEmpty {recent.select(choice,key:previous)}
    }
    private(set) var mode: InputMode = .chinese
    private(set) var engine: Engine = .apple
    private(set) var language: Language = .english
    var tone: Tone { Tone.preferred(for: engine) }
    private(set) var layout: Layout = .pinyin
    private(set) var roman = ""
    private(set) var reading = ""
    private(set) var hasAdditionalCandidates = false
    #if SUIYI_RIME
    #if os(macOS)
    @ObservationIgnored var typingPreferences: MacTyping?
    @ObservationIgnored private var rankingTicket:UUID?
    @ObservationIgnored private let physicalDecoder=PhoneDecoder()

    private func includeDesktopRepair(_ entry:RimeInput) {
        guard canRank, !isDraft, !sensitiveField, layout == .pinyin,
              roman.utf8.count >= 4, spellingTail==0, prefixPicks.isEmpty,
              candidates.first?.engineIndex==0, candidates.first?.commitsWhole != true,
              !Pinyin.shared.hasAbbreviation(roman) else {return}
        if !candidates.contains(where:\.personalWord),
           let spoken=physicalDecoder.spokenPhrase(roman,preview:entry.preview) {
            candidates.insert(Candidate(text:spoken,consumed:roman.count,composedPhrase:true),at:0)
            promotedPreview=spoken
            return
        }
        guard let fix=physicalDecoder.hint(roman,candidates:candidates,preview:entry.preview,reading:reading,inDraft:false),
              fix.spelling != roman else {return}
        let full=Candidate(text:fix.word,consumed:roman.utf8.count,composedPhrase:true,correctedSpelling:fix.spelling)
        let incomplete=entry.preview.utf8.contains{$0<128}
        let clipped=reading.split(separator:" ").contains{ !$0.contains(where:{"aeiouv".contains($0)}) }
        let repeated=zip(roman,roman.dropFirst()).contains{$0==$1}
        let lead=fix.confident && (fix.strongEvidence || incomplete || clipped || repeated)
        // Keep the literal choice available, including a partial candidate
        // with the same label. Only a correction consumes the entire spelling.
        if !lead && candidates.prefix(3).contains(where:{$0.text==fix.word}) {return}
        candidates.insert(full,at:lead ? 0:min(1,candidates.count))
    }

    // A confirmed word can complete a familiar combination such as 输入 + 法.
    // Only move an existing candidate, preserving the Rime index. An explicit
    // choice, a shortcut or a personal word always has precedence.
    private func includeDesktopSuffix() {
        guard canRank, !isDraft, !sensitiveField, layout == .pinyin,
              let previous=expressions?.lastWord, let left=previous.spelling,
              candidates.first?.engineIndex==0,candidates.first?.commitsWhole != true,
              let suffix=Pinyin.shared.contextSuffix(after:previous.word,left:left,spelling:roman),
              let i=candidates.firstIndex(where:{$0.text==suffix.text && $0.engineIndex != nil}) else {return}
        let target=suffix.lead ? 0:1
        if i>target {
            let item=candidates.remove(at:i)
            candidates.insert(item,at:target)
            if target==0 {promotedPreview=item.text}
        }
    }

    func forgetCurrentSpelling() {
        guard let rime, !roman.isEmpty, canRank else { return }
        typingPreferences?.forget(roman)
        recent.forget(roman)
        expressions?.forget(roman)
        syncRime(rime)
    }
    #endif
    @ObservationIgnored private var promotedPreview: String?
    @ObservationIgnored private var canRank = false
    @ObservationIgnored private let rime = RimeInput()
    var usesRime: Bool { rime != nil }
    var proposedChinese: String {
        if let promotedPreview { return promotedPreview }
        if let rime { return rime.preview }
        return candidates.first(where: { $0.consumed == roman.count })?.text ?? ""
    }
    private func syncRime(_ entry: RimeInput) {
        roman = entry.raw
        reading = entry.preedit.isEmpty ? entry.raw : entry.preedit
        // A partially converted prefix has its own remaining candidates. A
        // preference for the whole spelling must never reorder that suffix.
        canRank = !roman.isEmpty && reading.utf8.allSatisfy { $0 < 128 }
        promotedPreview = nil
        let latest=canRank && canUseRecent ? recent.choice(recentKey(roman)):nil
        if let index=latest?.index {entry.includeCandidates(through:index+1)}
        #if os(macOS)
        if roman.isEmpty { prefixPicks.removeAll() }
        spellingTail = canRank && prefixPicks.isEmpty ? min(spellingTail,roman.count):0
        if canRank, !sensitiveField, let preferences = typingPreferences {
            entry.includeCandidates(through:preferences.desiredCount(roman))
            let merged = preferences.withImports(entry.candidates,for:roman,preview:entry.preview)
            let ranked = preferences.promote(merged,for:roman)
            if ranked.first != entry.candidates.first { promotedPreview = ranked.first?.text }
            candidates = ranked
        } else {
            candidates = entry.candidates
        }
        #else
        let ranker=PhoneCandidateRanker(decoder:phoneDecoder,dictionary:phoneDictionary,
            learning:phoneLearning,isDraft:isDraft,isPrivate:privateField || sensitiveField)
        let key=roman.hashValue
        let ranked=ranker.rank(entry,reading:reading,whole:canRank,recent:phoneChoices[key],
            previous:activeContext.map{($0.word,$0.spelling)},declined:declinedCorrections.contains(key))
        candidates=ranked.words
        promotedPreview=ranked.preview
        phoneCorrection=ranked.correction
        if roman.isEmpty {phoneTail=0;partialChoices=[]}
        #endif
        #if os(iOS)
        let canPersonalize = !privateField && !sensitiveField
        #else
        let canPersonalize = !sensitiveField
        #endif
        if canRank,canPersonalize,let expressions {
            candidates=expressions.rank(candidates,raw:roman,learn:usesPersonalRanking,allowContext:!isDraft)
            if let first=candidates.first,first.commitsWhole {
                promotedPreview=first.text
                #if os(iOS)
                phoneCorrection=nil
                #endif
            }
        }
        includePersonal(canRank)
        #if os(macOS)
        if latest==nil {
            includeDesktopSuffix()
            includeDesktopRepair(entry)
        }
        #endif
        #if os(iOS)
        // A specific, repeated choice for this context beats a globally
        // common homophone, including one in the imported overlay. Apply
        // this after all rankers so a general preference cannot undo it.
        if canRank,!isDraft,canPersonalize,let previous=activeContext {
            let specific=usesPersonalRanking ? expressions?.specific(roman):nil
            let personal=phoneLearning?.contextualChoice(roman,after:previous.word)
            let shared=usesPersonalRanking ? expressions?.store.resolved("c/"+previous.word+"/"+roman).first:nil
            if let phrase=specific ?? personal ?? shared,PhoneGlyphs.visible(phrase) {
                if candidates.first?.text != phrase {
                    candidates.removeAll{$0.text==phrase}
                    candidates.insert(Candidate(text:phrase,consumed:roman.utf8.count,personalWord:true),at:0)
                }
            } else if let left=previous.spelling,
                      let tail=ranker.importedSuffix(roman,left:left,word:previous.word),
                      let i=candidates.firstIndex(where:{$0.text==tail}) {
                if i>0 {candidates.insert(candidates.remove(at:i),at:0)}
            } else if let left=previous.spelling,
                      let suffix=Pinyin.shared.contextSuffix(after:previous.word,left:left,spelling:roman),
                      let i=candidates.firstIndex(where:{$0.text==suffix.text}),i>(suffix.lead ? 0:1) {
                let exact=candidates.remove(at:i)
                candidates.insert(exact,at:suffix.lead ? 0:1)
            }
        }
        #endif
        if let latest,let i=candidates.firstIndex(where:{$0.text.hashValue==latest.token && $0.quickID==nil && !$0.emojiChoice && !$0.composedPhrase}) {
            let item=candidates.remove(at:i)
            candidates.insert(item,at:0)
            promotedPreview=item.text
            #if os(iOS)
            phoneCorrection=nil
            #endif
        }
        #if os(iOS)
        if let first=candidates.first,first.commitsWhole {promotedPreview=first.text;phoneCorrection=nil}
        else if promotedPreview != nil {promotedPreview=nil}
        if !isDraft,canRank,canPersonalize,latest==nil, !declinedCorrections.contains(key),
           var primary=phoneCorrection, !candidates.isEmpty,
           !candidates.contains(where:{$0.quickID != nil || $0.emojiChoice}) {
            var rival=phoneDecoder.alternative
            if usesLearnedLanding,let learning=phoneLearning,
               candidates.first?.personalWord != true, !Pinyin.hasWholeWords(roman) {
                if let other=rival,other.source==roman, learning.favors(other) {
                    rival=primary
                    primary=other
                }
                if learning.favors(primary) {
                    primary.confident=true
                    primary.strongEvidence=true
                    phoneCorrection=primary
                }
            }
            if let rival,rival.source==roman,rival.word != primary.word,!candidates.contains(where:{$0.text==rival.word}) {
                candidates.insert(Candidate(text:rival.word,consumed:roman.utf8.count,
                                  composedPhrase:true,correctedSpelling:rival.spelling),at:1)
            }
        }
        #endif
        hasAdditionalCandidates = entry.more
    }
    #else
    var usesRime: Bool { false }
    #endif

    func loadMoreCandidates() {
        #if SUIYI_RIME
        if let rime, hasAdditionalCandidates {
            rime.expand()
            syncRime(rime)
        }
        #endif
    }
    private(set) var candidates: [Candidate] = []
    private(set) var draft = ""
    private(set) var trailingCount = 0
    #if os(macOS)
    private(set) var draftAnchor: Int?
    private(set) var spellingTail = 0
    @ObservationIgnored private var prefixPicks = [Candidate]()
    @ObservationIgnored var onPointing: (() -> Void)?
    var insertion: Int { draft.count - trailingCount }
    var selectionInDraft: Range<Int> {
        let end = insertion
        let start = min(draft.count, max(0,draftAnchor ?? end))
        return min(start,end)..<max(start,end)
    }
    var selectedDraftText:String {
        let r = selectionInDraft
        return String(draft.dropFirst(r.lowerBound).prefix(r.count))
    }
    var displayedSpelling: String { reading.utf8.allSatisfy { $0 < 128 } ? roman : reading }
    var beforeCursor: String { String(draft.prefix(roman.isEmpty ? insertion : selectionInDraft.lowerBound)) }
    var afterCursor: String { String(draft.dropFirst(roman.isEmpty ? insertion : selectionInDraft.upperBound)) }

    func selectDraft(from start:Int, to end:Int) {
        guard isDraft, roman.isEmpty, !busy else { return }
        onPointing?()
        let head = max(0,min(draft.count,start))
        let focus = max(0,min(draft.count,end))
        draftAnchor = head == focus ? nil : head
        trailingCount = draft.count - focus
    }

    func movePendingSpelling(to offset:Int) {
        guard isDraft, !roman.isEmpty, !busy else { return }
        onPointing?()
        draftAnchor = nil
        trailingCount = draft.count - min(max(0,offset),draft.count)
    }

    func pointInSpelling(_ offset:Int) {
        guard !busy, !roman.isEmpty, prefixPicks.isEmpty, displayedSpelling == roman else { return }
        onPointing?()
        spellingTail = roman.count - max(0,min(roman.count,offset))
    }

    func moveCursor(_ step: Int, extending: Bool = false) {
        if !roman.isEmpty { pointInSpelling(roman.count-spellingTail+step);return }
        guard isDraft else { return }
        let r = selectionInDraft
        let goal = !extending && !r.isEmpty && abs(step) == 1
            ? (step < 0 ? r.lowerBound : r.upperBound)
            : max(0,min(draft.count,insertion+step))
        selectDraft(from:extending ? (draftAnchor ?? insertion) : goal,to:goal)
    }

    @discardableResult private func removeSelectedDraft() -> Bool {
        let r = selectionInDraft
        guard !r.isEmpty else { draftAnchor = nil; return false }
        let lo = draft.index(draft.startIndex,offsetBy:r.lowerBound)
        let hi = draft.index(lo,offsetBy:r.count)
        draft.removeSubrange(lo..<hi)
        trailingCount = max(0,draft.count-r.lowerBound)
        draftAnchor = nil
        return true
    }
    #else
    var beforeCursor: String { String(draft.dropLast(trailingCount)) }
    var afterCursor: String { String(draft.suffix(trailingCount)) }
    func moveCursor(_ step: Int) {
        guard isDraft, roman.isEmpty else { return }
        trailingCount = min(draft.count, max(0, trailingCount - step))
    }
    #endif

    func forwardDelete() {
        #if os(macOS)
        if !roman.isEmpty {
            #if SUIYI_RIME
            if let rime, spellingTail > 0, spellingTail <= roman.count {
                var next = roman
                next.remove(at:next.index(next.endIndex,offsetBy:-spellingTail))
                if rime.replaceSpelling(next) { spellingTail -= 1 }
                syncRime(rime)
            }
            #endif
            return
        }
        if isDraft, !selectionInDraft.isEmpty { cancel(); removeSelectedDraft(); return }
        #endif
        guard isDraft, trailingCount > 0 else { return }
        cancel()
        draft.remove(at: draft.index(draft.endIndex, offsetBy: -trailingCount))
        trailingCount -= 1
    }
    private(set) var results: [Suggestion] = []
    private(set) var pendingLocal: LocalTask?
    private(set) var busy = false
    private(set) var source = ""
    var error: String?
    var shift = false
    var symbolsMore = false

    #if os(macOS)
    var practiceLive: LiveEnglish?
    #else
    @ObservationIgnored var phoneDictionary: SogouLexicon? = PhoneDictionary.current
    @ObservationIgnored var thumbOffsets: ThumbOffsets?
    private(set) var useAutomaticCorrection = true
    func applyPhoneTuning(_ settings:PhoneProfileStorage.Options?) {
        useAutomaticCorrection = settings?.useAutomaticCorrection ?? true
        thumbOffsets = settings?.offsets?.valid == true ? settings?.offsets : nil
    }
    @ObservationIgnored let phoneTouches = PhoneKey.TouchMap()
    @ObservationIgnored let adaptiveTouch=AdaptiveTouch()
    var usesLearnedLanding:Bool {
        !privateField && !sensitiveField && mode == .chinese && layout == .pinyin &&
            useAutomaticCorrection && phoneLearning?.usesTouchModel == true && expressions?.store.options.learn != false
    }
    var canAdaptLanding:Bool {usesLearnedLanding && phoneLearning?.allowsTouchLearning==true}
    #if SUIYI_RIME
    @ObservationIgnored let phoneDecoder = PhoneDecoder()
    #endif
    @ObservationIgnored var adjustHostCaret: ((Int) -> Void)?
    private(set) var phoneTail = 0
    @ObservationIgnored private var lastLayerErase: TimeInterval?
    @ObservationIgnored private var declinedCorrections = Set<Int>()
    @ObservationIgnored private var lastAutomaticFix:(Int,TimeInterval)?
    var returnTitle = "换行"
    @ObservationIgnored var privateField=false
    @ObservationIgnored var verifyPhoneField: () -> Bool = { true }

    /// Prevent a rolling burst of deletes from carrying on into committed
    /// text. A fresh press after a short pause still deletes normally.
    @discardableResult func pressPhoneBackspace(at now:TimeInterval = ProcessInfo.processInfo.systemUptime) -> Bool {
        let target = phoneDeleteTarget
        guard target != .blocked else { return false }
        if target != .spelling, let previous = lastLayerErase,
           (0..<0.16).contains(now-previous) {
            lastLayerErase = now
            return false
        }
        backspace()
        if (target == .spelling && roman.isEmpty) || (target == .draft && draft.isEmpty) {
            lastLayerErase=now
        }
        return true
    }
    private(set) var phoneCorrection: PhoneSpellingHint?
    /// Never replace deliberate initials, a personal selection, a complete
    /// syllable sequence or a provisional online translation. Keep the original
    /// Rime first candidate tappable beside the visibly labelled correction.
    var phoneSpaceCorrection: PhoneSpellingHint? {
        guard mode == .chinese, layout == .pinyin, useAutomaticCorrection,
              let hint = phoneCorrection else { return nil }
        // A strong reply without a confident flag may still be the one the
        // user wants. Either it must replace an equal-length rival with a
        // clear grammar lead (>=10 in the 601 replay), or it must itself be
        // grammatically supported and at least as good as the visible first
        // candidate. This recovers strong 601 hits (通知、休息、太好了…)
        // without overriding a better-supported literal reading.
        let hintStrength = PhoneContext.strength(hint.word) ?? -999
        let rivalStrength = PhoneContext.strength(candidates.first?.text ?? "") ?? -999
        let sameLength = hint.word.count == (candidates.first?.text ?? "").count
        let strongAccepted = hint.strongEvidence && sameLength &&
            ((hintStrength >= 0 && hintStrength >= rivalStrength) ||
             hintStrength - rivalStrength >= 10)
        guard hint.confident || strongAccepted,
              phoneChoices[roman.hashValue] == nil, !declinedCorrections.contains(roman.hashValue),
              candidates.first?.personalWord != true else { return nil }
        if hint.strongEvidence { return hint }
        let pieces = reading.split(separator:" ")
        let hasInitial = pieces.contains { $0.count == 1 && !"aoe".contains($0) || ["zh","ch","sh"].contains($0) }
        let repeated = zip(roman,roman.dropFirst()).contains { $0 == $1 }
        guard hasInitial || repeated || pieces.isEmpty else { return nil }
        return hint
    }

    private(set) var phoneNextWords: [String] = []
    @ObservationIgnored private(set) var phoneLearning: PhoneLearning?
    private struct WordContext {
        let word: String
        let spelling: String?
        let prior: String?
        let time: TimeInterval
    }
    @ObservationIgnored private var context:WordContext?
    private var activeContext:WordContext? {
        guard let context, ProcessInfo.processInfo.systemUptime - context.time < 45 else { return nil }
        return context
    }
    func usePhoneLearning(_ profile:PhoneLearning?) {
        breakPhoneContext()
        phoneChoices.removeAll()
        discardRecent()
        phoneLearning?.saveReachIfNeeded()
        phoneLearning = profile
        adaptiveTouch.reset(profile?.reach)
        applyPhoneTuning(profile?.preferences)
    }
    func breakPhoneContext() {
        expressions?.boundary()
        context = nil
        clearPhoneSuggestions()
        phoneLearning?.endContext()
    }
    private func confirmedPhoneWord(_ word:String, spelling:String?, mark:String = "") {
        lastAutomaticFix=nil
        confirmLocalText(word,code:spelling,mark:mark)
        guard !privateField, !sensitiveField, !isDraft, layout == .pinyin,PhoneProfileStorage.shortWord(word) else {
            context=nil
            phoneLearning?.endContext()
            phoneNextWords=expressions?.predictions ?? []
            return
        }
        let previous = activeContext
        phoneLearning?.record(word,spelling:spelling,previous:previous?.word,prior:previous?.prior,
                              precedingSpelling:previous?.spelling)
        guard mark.isEmpty else { breakPhoneContext(); return }
        context = WordContext(word:word,spelling:spelling,prior:previous?.word,
                              time:ProcessInfo.processInfo.systemUptime)
        suggestAfterCommit(word,spelling:spelling ?? "")
    }
    // A short-lived preference for an existing candidate in this field.
    // Never persist input, reorder translations or learn from a typo guess.
    @ObservationIgnored private var phoneChoices: [Int:PhoneCandidateRanker.Recent] = [:]
    func selectPhoneCandidate(_ choice:Candidate) {
        selectCandidate(choice)
    }
    private func rememberPhoneChoice(_ word:String, spelling:String, index:Int? = nil) {
        guard canUseRecent, phoneLearning == nil, !isDraft, (1...6).contains(word.count), spelling.utf8.count <= 24,
              word.unicodeScalars.allSatisfy({ (0x3400...0x9fff).contains($0.value) }) else { return }
        let key = spelling.hashValue
        let repeated = phoneChoices[key]?.word == word.hashValue
        if phoneChoices.count >= 48 && phoneChoices[key] == nil, let old = phoneChoices.keys.first {
            phoneChoices.removeValue(forKey:old)
        }
        phoneChoices[key] = .init(word:word.hashValue,confirmedTwice:repeated,engineIndex:index)
    }
    var chineseSymbols: Bool { layout == .symbols && priorLayout == .pinyin }

    func phonePunctuation(_ symbol: String) {
        if roman.isEmpty { type(symbol);return }
        if let fix = phoneSpaceCorrection { acceptPhoneCorrection(fix,followedBy:symbol,inferred:true);return }
        #if SUIYI_RIME
        // A prefix choice consumes only some syllables. Never silently drop
        // the requested punctuation, or guess the rest of the spelling.
        if usesRime && proposedChinese.utf8.contains(where:{ $0<128 }) &&
           candidates.first?.personalWord != true {
            error="还有拼音未选完，请先选词。"
            return
        }
        #endif
        guard let first = candidates.first else { error="请先修改拼音。";return }
        accept(first,followedBy:symbol)
        if !roman.isEmpty && error == nil { error="还有拼音未选完，请先选词。" }
    }

    private(set) var capsLocked = false
    @ObservationIgnored private var lastShiftPress: TimeInterval?

    func tapPhoneShift(at now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        guard layout == .latin else { return }
        if capsLocked {
            capsLocked = false
            shift = false
            lastShiftPress = nil
        } else if shift, let last = lastShiftPress, (0...0.36).contains(now-last) {
            capsLocked = true
            lastShiftPress = nil
        } else {
            shift.toggle()
            lastShiftPress = shift ? now : nil
        }
    }

    func acceptPhoneCorrection(_ hint: PhoneSpellingHint, followedBy mark: String = "",inferred:Bool=false) {
        let explicitRival = !inferred && !isDraft && candidates.contains{
            $0.correctedSpelling==hint.spelling && $0.text==hint.word && $0.composedPhrase
        }
        guard verifyPhoneField(), hint == phoneCorrection || explicitRival, hint.source == roman, !busy, layout == .pinyin || chineseSymbols,
              partialChoices.isEmpty else { return }
        cancel()
        guard append(hint.word + mark) else { return }
        lastAutomaticFix = inferred && !isDraft && mark.isEmpty ?
            (roman.hashValue, ProcessInfo.processInfo.systemUptime):nil
        if canAdaptLanding,let profile=phoneLearning, !inferred || hint.spelling.count==roman.count {
            adaptiveTouch.confirm(hint.spelling,using:profile,inferred:inferred,chosen:inferred ? nil:hint)
        }
        setRoman("")
        let prior=activeContext?.word
        breakPhoneContext()
        // Keep the corrected word as temporary context, but never save its
        // erroneous spelling as a preference.
        if mark.isEmpty,!privateField,!isDraft {
            if PhoneProfileStorage.shortWord(hint.word) {
                context=WordContext(word:hint.word,spelling:hint.spelling,prior:prior,
                                    time:ProcessInfo.processInfo.systemUptime)
            }
            suggestAfterCommit(hint.word,spelling:hint.spelling)
        }
    }

    private func suggestAfterCommit(_ word: String, spelling: String) {
        guard !privateField,!isDraft, layout == .pinyin, roman.isEmpty else { return }
        let local = Pinyin.shared.continuations(after:word,spelling:spelling)
        let previous = activeContext?.prior
        let personal = phoneLearning?.next(after:word,previous:previous) ?? []
        let related = Pinyin.inContext(word,after:previous)
        var next:[String] = []
        if expressions?.store.options.predict==false {phoneNextWords=[];return}
        let longer=expressions?.predictions ?? []
        let order=Array(personal.prefix(1))+Array(longer.prefix(1))+Array(related.prefix(1))
        let all=order+Array(personal.dropFirst())+Array(longer.dropFirst())+related+Pinyin.followups(word,lexicon:local)
        for item in all {
            if !next.contains(item), PhoneGlyphs.visible(item) { next.append(item) }
            if next.count == 5 { break }
        }
        phoneNextWords = next
    }
    func clearPhoneSuggestions() {
        expressions?.hide()
        if !phoneNextWords.isEmpty { phoneNextWords = [] }
    }
    func acceptNextWord(_ word: String) {
        guard verifyPhoneField(), !isDraft, roman.isEmpty, !busy, layout == .pinyin, phoneNextWords.contains(word) else { return }
        cancel()
        if append(word) { confirmedPhoneWord(word,spelling:nil) }
    }
    @ObservationIgnored private var partialChoices: [Candidate] = []
    @ObservationIgnored private var savedModes: [InputMode: PhoneComposition] = [:]
    private var cleared: PhoneComposition?
    private(set) var phonePaused = false
    var phoneLive: LiveEnglish?
    var phoneSync = false
    var phoneAccessProblem: TranslationIssue?
    @ObservationIgnored var checkPhoneProvider: ((Engine) -> TranslationIssue?)?
    @ObservationIgnored private var phoneDefault:Engine = .apple
    private(set) var pendingPhoneCommit: Job?
    @ObservationIgnored var commitPhone: ((String, Bool) -> Bool)?
    @ObservationIgnored var cancelPhone: (() -> Void)?
    #endif

    func togglePracticeLanguage() {
        guard !busy else { return }
        if !roman.isEmpty { takeSpellingAsEnglish() }
        switchLayout(layout == .pinyin ? .latin : .pinyin)
    }

    @ObservationIgnored var insert: (String) -> Void = { _ in }
    @ObservationIgnored var erase: () -> Void = {}
    @ObservationIgnored var networkAllowed: () -> Bool = { false }
    @ObservationIgnored var remote: (Job) async throws -> [Suggestion] = { try await Cloud.translate($0) }
    @ObservationIgnored private var current = UUID()
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var timeout: Task<Void, Never>?
    @ObservationIgnored private var priorLayout: Layout = .pinyin

    var isDraft: Bool { mode != .chinese }
    var canRequest: Bool {
        !busy && roman.isEmpty && isDraft && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
    var job: Job {
        Job(mode:mode,engine:engine,language:language,tone:tone,draft:draft,writing:writing)
    }
    var action: String {
        if !roman.isEmpty { return "选词" }
        #if os(iOS)
        if directLatin || !isDraft { return returnTitle }
        #else
        if !isDraft { return "换行" }
        #endif
        #if os(macOS)
        if let live = practiceLive {
            if live.rephrasing || live.retryWording {return live.rephraseTitle}
            if live.phase == .failed {return "重试"}
            return live.busy ? "翻译中" : (live.ready ? "完成" : "翻译")
        }
        #endif
        #if os(iOS)
        if phoneLiveActive, let live = phoneLive {
            if live.rephrasing || live.retryWording {return live.rephraseTitle}
            if writing.manual && !live.ready {return live.busy ? "翻译中" : "翻译"}
            if live.busy { return pendingPhoneCommit == nil ? "译好填入" : "已排队" }
            if live.ready { return live.placed ? "完成" : "填入" }
            if live.phase == .failed { return "重试" }
        }
        #endif
        return "翻译"
    }

    func cancel() {
        #if os(iOS)
        pendingPhoneCommit = nil
        lastLayerErase = nil
        clearPhoneSuggestions()
        cleared = nil
        phonePaused = false
        #endif
        current = UUID()
        task?.cancel()
        timeout?.cancel()
        task = nil
        timeout = nil
        pendingLocal = nil
        busy = false
        results = []
        error = nil
        source = ""
    }

    func reset() {
        finishRetraction()
        expressions?.boundary()
        #if os(iOS)
        adaptiveTouch.endComposition()
        phoneTouches.cancelAll()
        breakPhoneContext()
        #endif
        #if os(macOS)
        draftAnchor = nil
        spellingTail = 0
        prefixPicks.removeAll()
        practiceLive?.stop()
        #else
        stopPhoneLive()
        if engine != phoneDefault {
            engine=phoneDefault
            phoneAccessProblem=checkPhoneProvider?(engine)
        }
        #endif
        cancel()
        draft = ""
        trailingCount = 0
        setRoman("")
        switchLayout(.pinyin)
    }

    func changeMode(_ value: InputMode) {
        guard mode != value else { return }
        expressions?.boundary()
        #if os(iOS)
        adaptiveTouch.endComposition()
        phoneTouches.cancelAll()
        #endif
        #if os(macOS)
        if practiceLive != nil, isDraft { reset() }
        #endif
        #if os(iOS)
        breakPhoneContext()
        if phoneLive != nil {
            let next = savedModes.removeValue(forKey:value)
            let carrySpelling = mode == .chinese && !roman.isEmpty && next == nil
            if !carrySpelling {
                savedModes[mode] = phoneSnapshot()
                reset()
                mode = value
                if let next { restoreComposition(next) }
            } else {
                cancel()
                mode = value
                #if SUIYI_RIME
                if let rime { syncRime(rime) }
                #endif
            }
            return
        }
        #endif
        cancel()
        #if os(iOS)
        if value == .chinese || (mode == .chinese && phoneLive == nil) { setRoman("") }
        #endif
        mode = value
    }
    var availableTones: [Tone] { [tone] }
    func setEngine(_ value: Engine) {
        #if os(iOS)
        phoneDefault=value
        if value != engine {
            stopPhoneLive()
            phoneAccessProblem=checkPhoneProvider?(value)
        }
        #endif
        cancel()
        engine = value
    }

    #if os(iOS)
    /// The chip changes only this draft. A separately saved preference
    /// still governs the next sentence and other documents.
    func choosePhoneProvider(_ value:Engine) {
        guard mode == .translate, !directLatin, value != engine, verifyPhoneField() else {return}
        phoneTouches.cancelAll()
        let undo=cleared
        phoneLive?.changePhoneProvider()
        cancelPhone?()
        cancel()
        cleared=undo
        engine=value
        phoneAccessProblem=checkPhoneProvider?(value)
        if value != .apple {refreshPhoneLive(immediate:true)}
    }
    #endif
    func setLanguage(_ value: Language) {
        cancel()
        language = value
    }

    func switchLayout(_ next: Layout) {
        #if os(iOS)
        // Switching to 123 and back is reversible, even mid-spelling.
        guard roman.isEmpty || (layout == .pinyin && next == .symbols)
            || (chineseSymbols && next == .pinyin) else { return }
        #else
        guard roman.isEmpty else { return }
        #endif
        if layout != .symbols { priorLayout = layout }
        #if os(iOS)
        if next != layout {adaptiveTouch.endComposition();phoneTouches.cancelAll()}
        #endif
        layout = next
        #if os(iOS)
        lastLayerErase = nil
        capsLocked = false
        lastShiftPress = nil
        breakPhoneContext()
        #endif
        shift = false
        symbolsMore = false
    }
    func returnToLetters() { switchLayout(priorLayout) }

    func insertPaste(_ value: String) {
        guard !busy else { return }
        expressions?.boundary()
        #if os(iOS)
        breakPhoneContext()
        #endif
        cancel()
        let clean = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        if !roman.isEmpty { error = "请先选词再粘贴。"; return }
        append(clean)
    }

    private func setRoman(_ value: String) {
        #if os(iOS)
        if value.isEmpty {adaptiveTouch.endComposition()}
        #endif
        #if SUIYI_RIME
        if let rime, value.isEmpty {
            rime.reset()
            syncRime(rime)
            return
        }
        #endif
        reading = value
        roman = value
        candidates = Pinyin.shared.candidates(value)
        includePersonal(true)
    }

    func typeLiteral(_ value: String) {
        guard !value.isEmpty, roman.isEmpty else { return }
        expressions?.boundary()
        #if os(iOS)
        breakPhoneContext()
        #endif
        cancel()
        append(value)
    }

    /// Only a deliberate switch into English may accept a pending Latin spelling.
    func takeSpellingAsEnglish() {
        guard !roman.isEmpty else { return }
        var value = roman
        #if os(macOS)
        let hasPrefix = !prefixPicks.isEmpty
        #else
        let hasPrefix = !partialChoices.isEmpty
        #endif
        // A user may already have selected the Chinese prefix, e.g. 你 + hao.
        // Convert only the unselected letters when switching to English.
        if hasPrefix {
            let prefix = String(reading.prefix { !$0.isASCII })
            let rest = reading.dropFirst(prefix.count).filter { $0.isASCII && !$0.isWhitespace }
            if !prefix.isEmpty && !rest.isEmpty { value = prefix + rest }
        }
        guard permitsInsertion(value.count) else {return}
        setRoman("")
        typeLiteral(value)
    }

    func discardPinyin() {
        cancel()
        setRoman("")
    }

    func type(_ value: String) {
        guard !busy else { return }
        if roman.isEmpty {finishRetraction()}
        expressions?.hide()
        if roman.isEmpty,let session=expressions,session.writes {session.store.activate()}
        #if os(iOS)
        if chineseSymbols && !roman.isEmpty {
            phonePunctuation(value)
            return
        }
        #endif
        cancel()
        if layout == .pinyin, value.utf8.count == 1, let byte = value.utf8.first,
           (97...122).contains(byte) || byte == 39 {
            guard roman.count < 64 else { error = "请先选词，再继续输入。"; return }
            #if SUIYI_RIME
            if let rime {
                #if os(macOS)
                if roman.isEmpty { typingPreferences?.reload() }
                #endif
                #if os(iOS)
                if phoneTail > 0 {
                    adaptiveTouch.endComposition()
                    var next = roman
                    next.insert(contentsOf:value,at:next.index(next.endIndex,offsetBy:-phoneTail))
                    replaceEditableSpelling(next, in:rime)
                } else { rime.append(value) }
                #else
                if spellingTail > 0 {
                    var next = roman
                    next.insert(contentsOf:value,at:next.index(next.endIndex,offsetBy:-spellingTail))
                    _ = rime.replaceSpelling(next)
                } else { rime.append(value) }
                #endif
                syncRime(rime)
                return
            }
            #endif
            setRoman(roman + value)
            if !Pinyin.shared.available { error = "拼音词库未能加载。" }
        } else {
            guard roman.isEmpty else { return }
            expressions?.boundary()
            #if os(iOS)
            breakPhoneContext()
            #endif
            append(shift ? value.uppercased() : value)
            #if os(iOS)
            lastShiftPress = nil
            shift = capsLocked
            #else
            shift = false
            #endif
        }
    }

    private func permitsInsertion(_ size:Int) -> Bool {
        guard isDraft else {return true}
        #if os(macOS)
        let used=draft.count-selectionInDraft.count
        #else
        let used=draft.count
        #endif
        guard size<=1000-used else { error="每次最多输入 1000 字。";return false }
        return true
    }

    @discardableResult private func append(_ value: String) -> Bool {
        #if os(iOS)
        if directLatin { insert(value); return true }
        #endif
        if isDraft {
            guard permitsInsertion(value.count) else {return false}
            #if os(macOS)
            removeSelectedDraft()
            #endif
            draft.insert(contentsOf: value, at: draft.index(draft.endIndex, offsetBy: -trailingCount))
            trailingCount=min(trailingCount,draft.count)
        } else { insert(value) }
        return true
    }

    func accept(_ choice: Candidate, followedBy mark: String = "") {
        #if os(iOS)
        guard verifyPhoneField() else {return}
        if let code=choice.correctedSpelling {
            guard candidates.contains(choice) else{return}
            acceptPhoneCorrection(.init(source:roman,spelling:code,word:choice.text),followedBy:mark)
            return
        }
        #endif
        guard !busy, !roman.isEmpty else { return }
        if choice.emojiChoice {
            guard !isDraft,!sensitiveField,mark.isEmpty,candidates.contains(choice),LookPreferences.emoji(choice.text) else {return}
            if let quickInsertion {guard quickInsertion(choice.text) else {return}}
            else {insert(choice.text)}
            cancel();setRoman("");expressions?.boundary()
            #if os(iOS)
            breakPhoneContext()
            #endif
            KeyboardLook.current.remember(choice.text)
            return
        }
        if choice.quickID != nil {
            if mark.isEmpty {_=insertQuick(choice)}
            return
        }
        if !candidates.contains(choice) && choice.text != roman {return}
        #if SUIYI_RIME
        if let rime {
            #if os(macOS)
            let held=prefixPicks
            #else
            let held=partialChoices
            if phoneSpaceCorrection != nil || (candidates.first?.composedPhrase == true && !choice.composedPhrase) {
                // A user choosing Rime over the suggested fix wins immediately,
                // even with a persistent learning profile enabled.
                if declinedCorrections.count>=64 {declinedCorrections.removeAll(keepingCapacity:true)}
                declinedCorrections.insert(roman.hashValue)
            }
            #endif
            if isDraft {
                let prefixLength=held.reduce(0) { $0+$1.text.count }
                guard permitsInsertion(prefixLength+choice.text.count+mark.count) else {return}
            }
            #if os(macOS)
            let wasFirst = candidates.first == choice
            #endif
            if choice.commitsWhole {
                guard canRank, choice.consumed == roman.utf8.count else { return }
                let spelling = roman
                #if os(macOS)
                let learn = mode == .chinese && !sensitiveField && choice.correctedSpelling == nil
                #endif
                cancel()
                guard append(choice.text + mark) else { return }
                #if os(iOS)
                if canAdaptLanding,let profile=phoneLearning {
                    adaptiveTouch.confirm(spelling,using:profile,declined:declinedCorrections.contains(spelling.hashValue))
                }
                #endif
                setRoman("")
                #if os(macOS)
                if learn {
                    rankingTicket=typingPreferences?.learn(choice,for:spelling,committed:choice.text,wasFirst:wasFirst)
                    confirmLocalText(choice.text,code:spelling,mark:mark)
                } else if choice.correctedSpelling != nil {
                    expressions?.boundary()
                }
                #elseif os(iOS)
                rememberPhoneChoice(choice.text,spelling:spelling)
                confirmedPhoneWord(choice.text,spelling:spelling,mark:mark)
                #endif
                return
            }
            if choice.engineIndex == nil {
                // The practice keyboard has a separate explicit "insert Latin" button.
                guard choice.text == roman, choice.consumed == roman.count else { return }
                cancel()
                if append(choice.text + mark) { setRoman("") }
                return
            }
            cancel()
            let spelling = roman
            let learn = canRank && mode == .chinese && !sensitiveField
            let committed = rime.choose(choice)
            #if os(iOS)
            if committed == nil && !rime.raw.isEmpty && rime.preedit != reading { partialChoices.append(choice) }
            phoneTail = 0
            #else
            if committed == nil && !rime.raw.isEmpty && rime.preedit != reading { prefixPicks.append(choice) }
            spellingTail = 0
            #endif
            syncRime(rime)
            if let committed {
                guard append(committed + mark) else {
                    let restored = rime.restore(spelling,choices:held) ?? []
                    #if os(macOS)
                    prefixPicks=restored
                    #else
                    partialChoices=restored
                    #endif
                    syncRime(rime)
                    return
                }
                #if os(macOS)
                if learn {
                    rankingTicket=typingPreferences?.learn(choice,for:spelling,committed:committed,wasFirst:wasFirst)
                    confirmLocalText(committed,code:choice.text==committed ? spelling:nil,mark:mark)
                }
                #elseif os(iOS)
                if learn,canAdaptLanding,let profile=phoneLearning,committed==choice.text {
                    adaptiveTouch.confirm(spelling,using:profile,declined:declinedCorrections.contains(spelling.hashValue))
                }else{adaptiveTouch.endComposition()}
                if learn && committed == choice.text { rememberPhoneChoice(committed,spelling:spelling,index:choice.engineIndex) }
                confirmedPhoneWord(committed,spelling:spelling,mark:mark)
                #endif
            }
            return
        }
        #endif
        guard choice.consumed > 0, choice.consumed <= roman.count else { return }
        cancel()
        if append(choice.text + mark) {
            var tail = String(roman.dropFirst(choice.consumed))
            while tail.first == "'" { tail.removeFirst() }
            setRoman(tail)
        }
    }

    func space() {
        #if os(iOS)
        if let fix = phoneSpaceCorrection { acceptPhoneCorrection(fix,inferred:true);return }
        if phoneLiveActive && layout == .pinyin && roman.isEmpty {
            if canRequest { primary() }
            return
        }
        #endif
        if let first = candidates.first { accept(first) }
        else if !roman.isEmpty { error = "没有匹配的汉字，请修改拼音。" }
        else { type(" ") }
    }

    func backspace() {
        guard !busy else { return }
        #if os(iOS)
        let target = phoneDeleteTarget
        guard target != .blocked else { return }
        if target == .host {
            if let (fingerprint,when)=lastAutomaticFix,ProcessInfo.processInfo.systemUptime-when<1.5 {
                if declinedCorrections.count>=64 {declinedCorrections.removeAll(keepingCapacity:true)}
                declinedCorrections.insert(fingerprint)
            }
            lastAutomaticFix=nil
            retractSelection()
            adaptiveTouch.cancelLast(phoneLearning)
            if activeContext != nil { phoneLearning?.undoIfImmediate() }
            breakPhoneContext()
            cancel()
            erase()
            return
        }
        #endif
        cancel()
        #if SUIYI_RIME
        if !roman.isEmpty, let rime {
            #if os(iOS)
            if phoneTail > 0 {
                adaptiveTouch.endComposition()
                if phoneTail >= editablePhoneCount {
                    // At the locked boundary, undo only the last choice.
                    guard !partialChoices.isEmpty else { return }
                    replaceEditableSpelling(roman, in:rime, undoPrefix:true)
                } else {
                    var next = roman
                    next.remove(at:next.index(next.endIndex,offsetBy:-phoneTail-1))
                    replaceEditableSpelling(next, in:rime)
                }
            } else {
                let previousCount=roman.utf8.count
                rime.backspace()
                if canAdaptLanding, rime.raw.count+1==previousCount {adaptiveTouch.erased(index:previousCount-1)}
                else {adaptiveTouch.endComposition()}
                if rime.raw == roman && rime.preedit != reading && !partialChoices.isEmpty { partialChoices.removeLast() }
            }
            #else
            if spellingTail > 0 {
                guard spellingTail < roman.count else { return }
                var next = roman
                next.remove(at:next.index(next.endIndex,offsetBy:-spellingTail-1))
                _ = rime.replaceSpelling(next)
            } else {
                rime.backspace()
                if rime.raw == roman && rime.preedit != reading && !prefixPicks.isEmpty { prefixPicks.removeLast() }
            }
            #endif
            syncRime(rime)
            return
        }
        #endif
        if !roman.isEmpty { setRoman(String(roman.dropLast())) }
        else if isDraft {
            #if os(macOS)
            if removeSelectedDraft() { return }
            #endif
            if draft.count > trailingCount {
                draft.remove(at: draft.index(draft.endIndex, offsetBy: -1 - trailingCount))
            }
        } else { erase() }
    }

    #if os(macOS)
    func acceptPracticePreview() {
        guard mode == .translate, roman.isEmpty, let live=practiceLive, live.ready,
              !live.rephrasing, let current=liveJob,
              live.job==current || live.localOverride(for:current) else {return}
        insert(live.text)
        reset()
        changeMode(.chinese)
    }
    #endif

    func primary() {
        if !roman.isEmpty { space(); return }
        #if os(iOS)
        if directLatin { insert("\n");return }
        #endif
        #if os(macOS)
        if mode == .translate, let live = practiceLive {
            guard !live.rephrasing, !live.retryPreview else {return}
            if live.retryWording, live.job == liveJob {changeWording(live);return}
            if live.phase == .failed {
                refreshPractice(force:true,localOnly:live.job?.engine == .apple)
                return
            }
            if live.ready, live.job==liveJob || live.localOverride(for:liveJob) { acceptPracticePreview() }
            else if !live.busy { refreshPractice(force: true) }
            return
        }
        #endif
        #if os(iOS)
        if phoneLiveActive {
            if phonePaused { resumePhonePreview(); return }
            guard let job = phoneJob else { return }
            if let live=phoneLive,live.job==job {
                if live.rephrasing || live.retryPreview {return}
                if live.retryWording {changeWording(live);return}
            }
            if writing.manual && (phoneLive?.job != job || phoneLive?.ready != true) {
                if phoneLive?.busy != true {refreshPhoneLive(force:true)}
                return
            }
            if phoneLive?.ready == true && phoneLive?.job == job { acceptPhoneLive() }
            else if phoneLive?.phase == .failed { refreshPhoneLive(force: true) }
            else {
                pendingPhoneCommit = job
                refreshPhoneLive(immediate:true)
                settlePhoneCommit()
            }
            return
        }
        #endif
        if isDraft { request() } else { insert("\n") }
    }

    #if os(iOS)
    func settlePhoneCommit() {
        guard let requested = pendingPhoneCommit else { return }
        guard requested == phoneJob, phoneLive?.phase != .failed else { pendingPhoneCommit = nil; return }
        guard let live = phoneLive, live.ready, live.job == requested else { return }
        pendingPhoneCommit = nil
        acceptPhoneLive()
    }
    #endif

    /// Explicit translation requests. Live translation runs separately.
    func request(localOnly: Bool = false) {
        guard canRequest else { return }
        #if os(macOS)
        if mode == .translate, practiceLive != nil {
            refreshPractice(force: true, localOnly: localOnly)
            return
        }
        #endif
        cancel()
        let requestProvider = remote
        let snapshot = localOnly
            ? Job(mode: .translate, engine: .apple, language: language, tone: .natural, draft: draft)
            : job
        let id = current
        if snapshot.engine == .apple {
            if let options = Phrasebook.match(snapshot) {
                results = options
                source = "内置短句"
                return
            }
            if snapshot.tone == .social { error = TranslationIssue.localTone.rawValue; return }
        } else if !networkAllowed() {
            error = TranslationIssue.denied.rawValue
            return
        }
        busy = true
        source = snapshot.engine == .apple ? "Apple 翻译" : snapshot.engine.rawValue
        timeout = Task { [weak self] in
            let seconds = snapshot.engine == .apple ? 32 : 16
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled, self?.current == id else { return }
            self?.cancel()
            self?.error = TranslationIssue.slow.rawValue
        }
        task = Task { [weak self] in
            guard let self, !Task.isCancelled else { return }
            do {
                if snapshot.engine != .apple {
                    let suggestions = try await requestProvider(snapshot)
                    finish(id, .success(suggestions))
                    return
                }
                #if targetEnvironment(simulator)
                throw TranslationIssue.simulator
                #else
                let status = await LanguageAvailability().status(from: Language.source, to: snapshot.language.locale)
                guard current == id, !Task.isCancelled else { return }
                switch status {
                case .supported: throw TranslationIssue.needsPack
                case .installed: break
                default: throw TranslationIssue.notSupported
                }
                if #available(iOS 26, macOS 26, *) {
                    let session = TranslationSession(installedSource: Language.source, target: snapshot.language.locale)
                    await translateLocal(session, task: .init(id: id, job: snapshot))
                } else {
                    pendingLocal = LocalTask(id: id, job: snapshot)
                }
                #endif
            } catch { finish(id, .failure(error as? TranslationIssue ?? .service)) }
        }
    }

    func translateLocal(_ session: TranslationSession, task local: LocalTask) async {
        guard current == local.id else { return }
        do {
            let output = try await session.translate(local.job.draft)
            let line = output.targetText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { throw TranslationIssue.localError }
            finish(local.id, .success([.init(text: line, meaning: "")]))
        } catch { finish(local.id, .failure(.localError)) }
    }

    private func finish(_ id: UUID, _ outcome: Result<[Suggestion], TranslationIssue>) {
        guard current == id, busy else { return }
        timeout?.cancel()
        timeout = nil
        task = nil
        pendingLocal = nil
        busy = false
        switch outcome {
        case .success(let suggestions):
            results = suggestions
        case .failure(let issue): error = issue.rawValue
        }
    }

    func choose(_ suggestion: Suggestion) {
        guard !busy, results.contains(suggestion) else { return }
        reset()
        insert(suggestion.text)
    }
}
#if os(iOS)
/// Kept in memory only. Never put an editor's text in a preference, file,
/// activity log or keyboard-wide clipboard.
struct PhoneComposition {
    let mode: InputMode
    let layout: Composer.Layout
    let text: String
    let tail: Int
    let spelling: String
    let pinyinTail: Int
    let partial: [Candidate]
    let language: Language
    var provider:Engine? = nil
    var previousLayout:Composer.Layout = .pinyin
    var capsLocked = false
    var wordings: LiveEnglish.Wordings? = nil
}

struct PhoneSession {
    let current: PhoneComposition?
    let others: [InputMode: PhoneComposition]
}

extension Composer {
    var directLatin: Bool {
        (layout == .latin || (layout == .symbols && priorLayout == .latin)) &&
        draft.isEmpty && roman.isEmpty && !busy && results.isEmpty
    }

    enum PhoneDeleteTarget { case spelling, draft, host, blocked }
    var phoneDeleteTarget: PhoneDeleteTarget {
        if busy || !results.isEmpty { return .blocked }
        if !roman.isEmpty { return .spelling }
        if isDraft && !draft.isEmpty { return .draft }
        if canUndoClear { return .blocked }
        if !isDraft || directLatin || (phoneLive != nil && phoneLive?.placed != true) { return .host }
        return .blocked
    }

    private var selectedPhonePrefix: String {
        guard !partialChoices.isEmpty else { return "" }
        return String(reading.prefix { !$0.isASCII })
    }

    var editablePhoneCount: Int {
        guard !partialChoices.isEmpty else { return roman.count }
        let tail = reading.dropFirst(selectedPhonePrefix.count).filter { $0.isASCII && !$0.isWhitespace }
        return roman.hasSuffix(tail) ? tail.count : 0
    }
    var phoneReading: String {
        guard phoneTail > 0 else { return reading }
        let suffix = roman.suffix(editablePhoneCount)
        return selectedPhonePrefix + suffix.dropLast(phoneTail) + "│" + suffix.suffix(phoneTail)
    }

    #if SUIYI_RIME
    /// Replaying Rime after a middle edit can reorder candidates. Match the
    /// chosen text again, not its old index. Never commit during this replay.
    private func replaceEditableSpelling(_ next:String, in rime:RimeInput, undoPrefix:Bool = false) {
        let before = roman
        let held = partialChoices
        let expected = undoPrefix ? Array(held.dropLast()) : held
        if let applied = rime.restore(next,choices:expected) {
            partialChoices = applied
        } else if let restored = rime.restore(before,choices:held) {
            partialChoices = restored
        } else {
            _ = rime.replaceSpelling(before)
            partialChoices.removeAll()
        }
    }
    #endif

    func placePhoneCaret(tail:Int) {
        guard !roman.isEmpty, !busy else { return }
        pendingPhoneCommit = nil
        phoneTail = min(editablePhoneCount,max(0,tail))
    }

    func placeDraftCaret(at index:Int) {
        guard isDraft,roman.isEmpty,!busy,results.isEmpty else {return}
        pendingPhoneCommit=nil
        trailingCount=draft.count - min(draft.count,max(0,index))
    }

    func slidePhoneCaret(_ delta:Int) {
        guard delta != 0, !busy else { return }
        pendingPhoneCommit = nil
        lastLayerErase = nil
        clearPhoneSuggestions()
        if !roman.isEmpty {
            placePhoneCaret(tail:phoneTail-min(64,max(-64,delta)))
        } else if phoneDeleteTarget == .host {
            breakPhoneContext()
            adjustHostCaret?(delta)
        } else if !draft.isEmpty { moveCursor(delta) }
    }

    private func phoneSnapshot() -> PhoneComposition? {
        guard !roman.isEmpty || !draft.isEmpty else { return nil }
        return PhoneComposition(mode:mode,layout:layout,text:draft,tail:trailingCount,
                                spelling:roman,pinyinTail:phoneTail,partial:partialChoices,
                                language:language,provider:isDraft ? engine:nil,previousLayout:priorLayout,capsLocked:capsLocked,
                                wordings:roman.isEmpty ? phoneLive?.snapshot(for:phoneJob) : nil)
    }

    private func restoreComposition(_ saved:PhoneComposition) {
        mode = saved.mode
        if let chosen=saved.provider, chosen != engine {
            engine=chosen
            phoneAccessProblem=checkPhoneProvider?(chosen)
        }
        draft = saved.text
        language = saved.language
        trailingCount = min(draft.count,saved.tail)
        switchLayout(saved.layout)
        priorLayout=saved.previousLayout
        capsLocked=saved.capsLocked && saved.layout == .latin
        shift=capsLocked
        if let history = saved.wordings, history.job == liveJob {
            phoneLive?.remember(history)
        }
        #if SUIYI_RIME
        if !saved.spelling.isEmpty, let rime {
            partialChoices=rime.restore(saved.spelling,choices:saved.partial) ?? []
            syncRime(rime)
            phoneTail = min(editablePhoneCount,saved.pinyinTail)
        }
        #endif
    }

    var canUndoClear: Bool { cleared?.mode == mode && draft.isEmpty && roman.isEmpty }
    func clearPhoneDraft() {
        let last = phoneSnapshot()
        reset()
        cleared = last
    }
    func undoPhoneClear() {
        guard canUndoClear, let last = cleared else { return }
        cleared = nil
        restoreComposition(last)
    }

    func leavePhoneDocument() -> PhoneSession? {
        adaptiveTouch.leaveDocument()
        lastAutomaticFix=nil
        phoneChoices.removeAll()
        discardRecent()
        declinedCorrections.removeAll()
        let current = phoneSnapshot()
        let previous = savedModes
        savedModes.removeAll()
        reset()
        mode = .chinese
        phoneSync = false
        return current == nil && previous.isEmpty ? nil : PhoneSession(current:current, others:previous)
    }

    func returnToPhoneDocument(_ session:PhoneSession) {
        guard roman.isEmpty, draft.isEmpty else { return }
        savedModes = session.others
        if let saved = session.current {
            restoreComposition(saved)
            // A focus transition must not send a new request or insert an
            // old English preview. Typing or explicitly tapping resumes it.
            phonePaused = mode == .translate
        }
    }

    func cancelPendingPhoneCommit() { pendingPhoneCommit = nil }

    func pauseAfterCaretChange() {
        pendingPhoneCommit = nil
        phoneSync = false
        stopPhoneLive()
        phonePaused = true
    }

    func resumePhonePreview() {
        phonePaused = false
        refreshPhoneLive()
    }
}
#endif

#if os(macOS)
/// A paused draft is owned by one editing session, never written to disk.
struct MacDraftSnapshot {
    let text: String
    let tail: Int
    let anchor: Int?
    let roman: String
    let spellingTail: Int
    let prefix: [Candidate]
    let language: Language
    let layout: Composer.Layout
}

extension Composer {
    func snapshotDraft() -> MacDraftSnapshot? {
        guard isDraft, !draft.isEmpty || !roman.isEmpty else { return nil }
        return MacDraftSnapshot(text:draft,tail:trailingCount,anchor:draftAnchor,roman:roman,
                                spellingTail:spellingTail,prefix:prefixPicks,language:language,layout:layout)
    }

    func restoreDraft(_ saved: MacDraftSnapshot) {
        guard isDraft, draft.isEmpty, roman.isEmpty else { return }
        draft = saved.text
        trailingCount = min(draft.count,saved.tail)
        draftAnchor = saved.anchor
        language = saved.language
        switchLayout(saved.layout)
        #if SUIYI_RIME
        if !saved.roman.isEmpty, let rime {
            prefixPicks=rime.restore(saved.roman,choices:saved.prefix) ?? []
            syncRime(rime)
            spellingTail = min(roman.count,saved.spellingTail)
        }
        #endif
    }
}
#endif
