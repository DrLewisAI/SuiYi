#if os(iOS) && SUIYI_RIME
import Foundation

/// Compare a bounded set of spelling paths against the existing decision.
/// Channel costs are in the same units as the local spelling trie. Lower is
/// better. The noisy-channel split keeps touch evidence separate
/// from the plausibility of a sentence. This never changes the raw keystrokes.
@MainActor
enum PhoneFlow {
    private enum Kind { case missing, swapped, adjacent, repeated, touch, combined }
    private struct Path {
        let code:String
        let kind:Kind
        let channel:Int
        let lexical:Int
    }
    private struct Reading {
        let path:Path
        let word:String
        let grammar:Int
        var score:Int { path.lexical + path.channel - 12*max(-48,min(50,grammar)) }
    }

    private static func lexicalCost(_ code:String)->Int {
        let daily=min(10000,Pinyin.spellingCost(code,conversational:true))
        let general=min(10000,Pinyin.spellingCost(code))
        return daily+general*24/100
    }
    private static func alignedChanges(_ raw:String,_ restored:String)->Int {
        let a=Array(raw.utf8),b=Array(restored.utf8)
        guard b.count==a.count+1 else{return 3}
        // Slide the hypothesized missing key along the path in O(n).
        var mismatches=0
        for i in a.indices where a[i] != b[i+1] {mismatches+=1}
        var best=mismatches
        for i in a.indices.dropLast() {
            if a[i] != b[i+1] {mismatches-=1}
            if a[i] != b[i] {mismatches+=1}
            best=min(best,mismatches)
        }
        return best
    }

    static func propose(_ raw:String, preview:String, reading:String,
                        regular:PhoneSpellingHint?, touches:[PhoneLanding],
                        alternative:inout PhoneSpellingHint?,
                        resolve:(String)->String?)->PhoneSpellingHint? {
        guard (5...63).contains(raw.utf8.count), !Pinyin.dialogue.isEmpty,
              !Pinyin.shared.hasAbbreviation(raw), (Pinyin.shared.wordCost(raw) ?? 10000)>880 else {return regular}
        let accepted=regular.flatMap{$0.confident ? $0:nil}
        let automatic=accepted != nil
        let original=accepted?.word ?? preview
        let originalCode=accepted?.spelling ?? raw
        let present=PhoneContext.strength(original) ?? -99
        let parts=reading.split(separator:" ")
        let complete = !preview.utf8.contains(where:{$0<128}) && parts.count==preview.count &&
            parts.joined()==raw && parts.allSatisfy{$0.contains(where:{"aeiouv".contains($0)})}
        // A good complete phrase, including an already resolved tap, wins.
        let originalCost=lexicalCost(originalCode)
        var paths=[String:Path]()
        func add(_ code:String,_ kind:Kind,_ channel:Int) {
            guard code != raw, (paths[code]?.channel ?? Int.max)>channel else {return}
            paths[code]=Path(code:code,kind:kind,channel:channel,lexical:paths[code]?.lexical ?? lexicalCost(code))
        }
        let doubled=zip(raw.utf8,raw.utf8.dropFirst()).contains{$0==$1}
        var combinedCode:String?
        var corroborated:String?
        var strongGap=false
        for daily in [false,true] {
            for p in Pinyin.nearestReadings(raw,conversational:daily) {
                switch p.kind {
                case 1: add(p.code,.missing,220)
                case 2: add(p.code,.swapped,155)
                case 3: add(p.code,.adjacent,310)
                case 4 where doubled:
                    let offset=zip(raw.utf8,p.code.utf8).prefix(while:{$0==$1}).count
                    if offset>0 && raw.utf8.prefix(offset).last==raw.utf8.dropFirst(offset).first {
                        add(p.code,.repeated,210)
                    }
                default:break
                }
            }
            if !touches.isEmpty {
                if let hit=Pinyin.spatialReading(raw,contacts:touches,conversational:daily) {
                    let n=zip(raw.utf8,hit.code.utf8).filter{$0 != $1}.count
                    add(hit.code,.touch,n*115+(hit.strong ? 0:50))
                }
                if !complete && raw.count>=8,
                   let combined=Pinyin.spatialReading(raw,contacts:touches,allowingGap:true,conversational:daily) {
                    if combinedCode==combined.code {corroborated=combined.code}
                    combinedCode=combined.code
                    strongGap = strongGap || combined.strong
                    let n=alignedChanges(raw,combined.code)
                    add(combined.code,.combined,n*115+230+(combined.strong ? 0:55))
                }
            }
        }
        guard !paths.isEmpty else {return regular}
        let originalPenalty=automatic ? paths[originalCode]?.channel ?? 210:0
        let originalScore=originalCost+originalPenalty-12*max(-48,min(50,present))
        let ranked=paths.values.sorted {
            let u=$0.lexical+$0.channel, v=$1.lexical+$1.channel
            return u==v ? $0.code<$1.code : u<v
        }
        var choices=[Reading]()
        for path in ranked.prefix(5) {
            guard path.lexical+path.channel < originalScore+520 else{break}
            guard let text=path.code==originalCode ? original:resolve(path.code),
                  text.count>=2, PhoneGlyphs.visible(text) else {continue}
            let grammar=PhoneContext.strength(text) ?? -99
            choices.append(.init(path:path,word:text,grammar:grammar))
        }
        guard var winner=choices.min(by:{$0.score<$1.score}) else {return regular}
        var grammarTie=false
        if !(complete && automatic), let alt=choices.filter({ $0.word != winner.word && $0.grammar >= winner.grammar+5 && $0.score - winner.score <= 30 }).max(by:{$0.grammar<$1.grammar}) {
            grammarTie=true
            winner=alt
        }
        // Preserve a close, different whole-word interpretation in the
        // existing strip. It is never used for Space or a network preview.
        if let regular, raw.count>=7, let primary=choices.first(where:{$0.path.code==regular.spelling}),
           primary.grammar<=4, let runner=choices.filter({
               $0.word != preview && $0.word != regular.word && $0.score<=primary.score+190 &&
               $0.grammar >= -18 && $0.word.count<=14
           }).min(by:{$0.score<$1.score}) {
            alternative=PhoneSpellingHint(source:raw,spelling:runner.path.code,word:runner.word)
        }
        guard winner.word != original else {return regular}
        let gain=originalScore-winner.score
        let margin=choices.lazy.filter{$0.word != winner.word}.map(\.score).min().map{$0-winner.score} ?? 800
        let grammarGain=winner.grammar-present
        let tinyAdjacent=complete && !automatic && winner.path.kind == .adjacent && margin>=300 && grammarGain>=2 && gain>0 && present>=2
        guard (gain>=160 && margin>=75) || tinyAdjacent || grammarTie else {return regular}
        // The 601 same-key-position replay against Apple Pinyin showed that
        // these context-selected corrections were withheld by the earlier
        // gates while all 10 recovered cases had no regression. Keep the
        // added conditions narrow; widen only with replay evidence.
        let closeAdjacent=winner.word.count==original.count && zip(winner.word,original).filter{$0 != $1}.count<=1
        var lead:Bool
        let k=winner.path.kind
        if complete && !automatic && PhoneMandarin.protectsTime(preview,over:winner.word) {
            lead=false
        } else if k == .missing && complete && !automatic && extendsNasal(raw,winner.path.code,parts) {
            // 下/先, 先/想, 新/星: don't extend an intact syllable just
            // because a longer dictionary word also exists.
            lead=false
        } else if (complete || automatic) && winner.word.count>original.count && original.count>=2 {
            lead=false
        } else if automatic {
            switch k {
            case .touch: lead=grammarGain>=4 && gain>190 && margin>105 && present<1
            case .combined: lead=grammarGain>=7 && present<0 && gain>275
            case .missing,.swapped: lead = !complete && grammarGain>=7 && margin>130
            case .adjacent: lead=closeAdjacent && grammarGain>=5 && gain>=180 && margin>=100
            default:lead=false
            }
        } else if !complete {
            let obviousDuplicate=k == .repeated && doubled && margin>=140 &&
                Pinyin.spellingCost(winner.path.code)<=880 && parts.contains(where:{$0=="zh" || $0=="ch" || $0=="sh"})
            let brokenMixed=k == .combined && winner.path.code==corroborated && strongGap &&
                winner.word.count>=4 && touches.contains(where:{$0.margin<115}) &&
                parts.filter({!$0.contains(where:{"aeiouv".contains($0)})}).count>=3 &&
                Pinyin.spellingCost(raw)>=1_000_000 && gain>=500
            lead = obviousDuplicate || brokenMixed || (present == -99 ? ((k != .adjacent && margin>=105) || gain>400) :
                ((grammarGain>=3 && margin>=110 && gain>=180) || (gain>=1000 && margin>=110 && grammarGain>=1)))
        } else {
            switch k {
            case .touch: lead=grammarGain>=8 && gain>220 && present<=0
            case .missing: lead=winner.word.count>=3 &&
                ((grammarGain>=12 && gain>240 && present<0) || (present < -10 && grammarGain>5 && gain>465) ||
                 (grammarGain>=3 && winner.grammar>=0 && gain>1000 && margin>=150 &&
                  SpellingAgreement.supportsMissingH(raw,replacement:winner.path.code,original:original,proposed:winner.word)))
            case .swapped:
                // Two reversed final letters can expand one syllable into
                // two weak words. Require strong lexical AND phrase support.
                lead=winner.word.count+1==preview.count && grammarGain>=5 &&
                    gain>=325 && margin>=145 && Pinyin.spellingCost(winner.path.code)<=740
            case .adjacent: lead=(grammarGain>=15 && gain>305 && present < -8) || (grammarGain>=11 && gain>400) || (margin>=150 && (grammarGain>=10 || gain>=450)) || tinyAdjacent || grammarTie
            default:lead=false
            }
        }
        if grammarTie && grammarGain>=5 {lead=true}
        guard lead || (regular==nil && (!complete || grammarGain>6)) else {return regular}
        return .init(source:raw,spelling:winner.path.code,word:winner.word,confident:lead,strongEvidence:lead)
    }
    private static func extendsNasal(_ raw:String,_ longer:String,_ parts:[Substring])->Bool {
        let i=zip(raw.utf8,longer.utf8).prefix(while:{$0==$1}).count
        let inserted=longer.utf8.dropFirst(i).first
        if inserted==103 && raw.utf8.prefix(i).last==110 {return true}
        guard inserted==110 else {return false}
        var boundary=0
        for p in parts {
            boundary+=p.utf8.count
            if boundary==i {return true}
            if boundary>i {break}
        }
        return false
    }
}
#endif
