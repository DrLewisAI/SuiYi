#if os(iOS) && SUIYI_RIME
import Foundation

/// Ranks one IME reading. No editor calls, network, timers, or learning
/// writes here. A partial Rime conversion always owns its remaining choices.
@MainActor struct PhoneCandidateRanker {
    struct Recent {
        let word:Int
        let confirmedTwice:Bool
        let engineIndex:Int?
    }
    struct Result {
        let words:[Candidate]
        let correction:PhoneSpellingHint?
        let preview:String?
    }

    let decoder:PhoneDecoder
    let dictionary:SogouLexicon?
    let learning:PhoneLearning?
    let isDraft:Bool
    let isPrivate:Bool

    // Only complete entries already visible for this spelling can move.
    // Never synthesize a private name or combine across field boundaries.
    func importedSuffix(_ raw:String,left:String,word:String)->String? {
        guard !isDraft,!isPrivate,let dictionary,(2...18).contains(left.utf8.count),
              (2...16).contains(raw.utf8.count) else{return nil}
        let pairs=dictionary.lookup(left+"'"+raw).filter {
            $0.weight>=3 && $0.word.hasPrefix(word) && $0.word.count>word.count && $0.chinese
        }
        guard let best=pairs.first,best.weight>(pairs.dropFirst().first?.weight ?? 0) else{return nil}
        let suffix=String(best.word.dropFirst(word.count))
        guard PhoneProfileStorage.shortWord(suffix) else{return nil}
        return suffix
    }
    func rank(_ entry:RimeInput, reading:String, whole:Bool, recent:Recent?,
              previous:(word:String,spelling:String?)?, declined:Bool) -> Result {
        let raw=entry.raw
        let ordinary=whole && !isDraft && !isPrivate
        let local=ordinary ? recent:nil
        if let local, local.confirmedTwice, let page=local.engineIndex {
            entry.includeCandidates(through:page+1)
        }
        var words=entry.candidates
        if whole && !isPrivate, let dictionary {
            words=dictionary.merged(words,spelling:raw,preview:entry.preview)
        }
        if words.count>1 {
            words=words.enumerated().compactMap { i,item in
                i==0 || PhoneGlyphs.visible(item.text) ? item:nil
            }
        }
        guard whole else {
            decoder.clear()
            return Result(words:words,correction:nil,preview:nil)
        }
        if let local, local.confirmedTwice,
           let index=words.firstIndex(where:{$0.text.hashValue==local.word}),index>0 {
            words.insert(words.remove(at:index),at:0)
        }
        if ordinary, let learning, learning.enabled,
           let preferred=learning.preferred(raw,after:previous?.word),
           PhoneGlyphs.visible(preferred) {
            words.removeAll { $0.text==preferred }
            words.insert(.init(text:preferred,consumed:raw.utf8.count,personalWord:true),at:0)
        } else if ordinary,local==nil, !declined,!words.contains(where:\.personalWord),
                  let phrase=decoder.spokenPhrase(raw,preview:entry.preview) {
            words.removeAll{$0.text==phrase}
            words.insert(.init(text:phrase,consumed:raw.utf8.count,composedPhrase:true),at:0)
        }
        // A full lexical candidate owns the preview. A promoted prefix
        // must never masquerade as the translation of the complete input.
        let full=words.first.flatMap { $0.commitsWhole && $0.consumed==raw.utf8.count ? $0.text:nil }
        var hint=decoder.hint(raw,candidates:words,preview:entry.preview,reading:reading,inDraft:isDraft)
        if ordinary,let h=hint {
            let personal=learning?.preferred(h.spelling,after:previous?.word)
            let known=dictionary?.lookup(h.spelling).filter(\.chinese) ?? []
            let imported=known.first.flatMap{item in
                item.weight>=3 && item.weight>(known.dropFirst().first?.weight ?? 0) ? item.word:nil
            }
            if let corrected=personal ?? imported,corrected != h.word,corrected.count>=2,
               corrected.count==h.word.count,PhoneGlyphs.visible(corrected) {
                hint=PhoneSpellingHint(source:raw,spelling:h.spelling,word:corrected,
                                       confident:h.confident,strongEvidence:h.strongEvidence)
            }
        }
        return Result(words:words,correction:hint,preview:full)
    }
}
#endif
