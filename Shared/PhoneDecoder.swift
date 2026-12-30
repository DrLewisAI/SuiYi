#if os(iOS) || (os(macOS) && SUIYI_RIME)
import Foundation
import CoreGraphics

/// Relative position on a QWERTY key. Distances are expressed in pitches,
/// so the same geometry works with the wider A and L hit boxes and rotation.
/// Only the current spelling retains its ambiguous key neighbours.
struct PhoneLanding: Equatable {
    let index: Int
    let alternative: UInt8
    let margin: Int

    private struct Position {
        let key: UInt8
        let x: Double
        let y: Double
    }
    private static let nearby: [UInt8:[Position]] = PhoneQWERTY.centers.mapValues { a in
        PhoneQWERTY.centers.compactMap { key,b in
            let dx=b.x-a.x, dy=b.y-a.y
            guard a != b,abs(dx)<=1,abs(dy)<=1 else {return nil}
            return Position(key:key,x:dx,y:dy)
        }.sorted { $0.key < $1.key }
    }

    static func alternatives(for key:UInt8, index:Int, dx:Double, dy:Double, wider:Bool=false) -> [Self] {
        guard dx.isFinite,dy.isFinite,(0..<64).contains(index),
              max(abs(dx),abs(dy))>(wider ? 0.19:0.26) else { return [] }
        // A centre hit costs nothing. For a near miss the competing letter
        // pays the excess squared distance from its centre. The vertical
        // pitch is normally larger than the horizontal pitch.
        let x=min(0.65,max(-0.65,dx)), y=min(0.65,max(-0.65,dy))
        return (nearby[key] ?? []).compactMap { neighbor in
            let nx=neighbor.x, ny=neighbor.y
            let distance = nx*(nx-2*x) + 1.12*ny*(ny-2*y)
            guard distance<(wider ? 0.86:0.64) else { return nil }
            return Self(index:index,alternative:neighbor.key,margin:max(15,60+Int(distance*340)))
        }
    }
}

#if SUIYI_RIME
/// Compares the literal spelling with plausible paths, never edits the raw
/// composition. Only a confirmed tap or Space can use the proposed wording.
@MainActor final class PhoneDecoder {
    private func canDisplay(_ word:String)->Bool {
        #if os(iOS)
        return PhoneGlyphs.visible(word)
        #else
        return !word.isEmpty && word.unicodeScalars.allSatisfy(LiveEnglish.isHan)
        #endif
    }
    private var contacts:[PhoneLanding]=[]
    private var reference:[PhoneLanding]=[]
    #if os(iOS)
    private var wider:[PhoneLanding]=[]
    private var zones:[PhoneLanding]=[]
    private var learned=[Int:UInt8]()
    private(set) var alternative:PhoneSpellingHint?
    private var answers=[String:String]()
    #endif
    private var recorded=""
    private lazy var resolver = RimeInput()

    func clear() {
        #if os(iOS)
        wider.removeAll(keepingCapacity:true)
        zones.removeAll(keepingCapacity:true)
        learned.removeAll(keepingCapacity:true)
        alternative=nil
        answers.removeAll(keepingCapacity:true)
        #endif
        contacts.removeAll(keepingCapacity:true)
        reference.removeAll(keepingCapacity:true)
        recorded=""
    }
    func record(_ key:String, after raw:String, dx:Double, dy:Double,unadjusted:(Double,Double)?=nil,
                zone:(Double,Double)?=nil,learnedNeighbor:UInt8?=nil) {
        guard let code=key.utf8.first,key.utf8.count==1,(97...122).contains(code) else {return}
        align(to:raw)
        recorded=raw+key
        let options=PhoneLanding.alternatives(for:code,index:raw.utf8.count,dx:dx,dy:dy)
        #if os(iOS)
        let point=unadjusted ?? (dx,dy)
        if let key=learnedNeighbor,(97...122).contains(key) {learned[raw.utf8.count]=key}
        zones.append(contentsOf:zone.map{PhoneLanding.alternatives(for:code,index:raw.utf8.count,dx:$0.0,dy:$0.1)} ?? options)
        wider.append(contentsOf:PhoneLanding.alternatives(for:code,index:raw.utf8.count,
                      dx:point.0,dy:point.1,wider:true))
        #endif
        if let origin=unadjusted {
            reference.append(contentsOf:PhoneLanding.alternatives(for:code,index:raw.utf8.count,dx:origin.0,dy:origin.1))
        } else {reference.append(contentsOf:options)}
        contacts.append(contentsOf:options)
    }
    private func align(to raw:String) {
        guard raw != recorded else { return }
        let length=zip(recorded.utf8,raw.utf8).prefix(while: { $0==$1 }).count
        contacts.removeAll { $0.index >= length }
        reference.removeAll { $0.index >= length }
        #if os(iOS)
        wider.removeAll{$0.index>=length}
        zones.removeAll{$0.index>=length}
        if !learned.isEmpty {learned=learned.filter{$0.key<length}}
        #endif
        recorded=raw
    }
    // Only an unambiguous verb + degree complement at the end of a
    // clause. A noun phrase like 写的很长的文章 keeps 的.
    private static let verbs=Set("说讲写读听唱跳跑走学练打拍穿睡做玩吃喝过聊笑哭飞改画骑开演")
    private static let intensifiers=["非常","特别","比较","这么","那么","太","很","真","挺","有点"]
    private static let states=Set(["好","好听","好看","快","慢","准","稳","早","晚","多","少","高","低",
                                  "清楚","明白","流利","认真","自然","漂亮","开心","舒服","顺利","辛苦","精彩","出色"])
    private func degreeComplement(_ text:String)->String? {
        guard let marker=text.lastIndex(of:"的"), marker>text.startIndex,
              Self.verbs.contains(text[text.index(before:marker)]) else {return nil}
        var rest=text[text.index(after:marker)...]
        if let last=rest.last,"了啊呀吧呢".contains(last) {rest=rest.dropLast()}
        guard let degree=Self.intensifiers.first(where:rest.hasPrefix),
              Self.states.contains(String(rest.dropFirst(degree.count))) else {return nil}
        return String(text[..<marker])+"得"+String(text[text.index(after:marker)...])
    }
    // Rime can join the last modal and the next verb into an unrelated
    // homophone. Only split when both phrases stand on their own and the
    // public dictionary strongly prefers an action ending in 一下.
    func spokenPhrase(_ raw:String, preview:String) -> String? {
        guard raw.utf8.count>=8,preview.count>=4, !preview.utf8.contains(where:{$0<128}) else {return nil}
        if raw.contains("de"), let corrected=degreeComplement(preview) {return corrected}
        #if os(iOS)
        if Pinyin.spellingCost(raw)<1_000_000,
           let refined=PhoneMandarin.refine(preview,spelling:raw) {return refined}
        #endif
        guard raw.utf8.count>=10, raw.hasSuffix("yixia") || raw.hasSuffix("ba") else {return nil}
        if raw.hasSuffix("ba") {
            // Only a matching dictionary verb in an invitation may use
            // the final particle. Never change a classifier or a noun.
            guard preview.hasSuffix("把"),
                  ["一起","咱们","要不","不如","还是","早点","赶紧"].contains(where:preview.contains),
                  Pinyin.shared.invitationEnding(raw,preview:preview) else {return nil}
            return String(preview.dropLast())+"吧"
        }
        guard preview.hasSuffix("一下") || preview.hasSuffix("以下") else {return nil}
        let bytes=Array(raw.utf8)
        for width in 6...min(13,bytes.count-2) {
            let boundary=bytes.count-width
            let ending=String(decoding:bytes[boundary...],as:UTF8.self)
            guard let verb=Pinyin.shared.action(ending), !preview.hasSuffix(verb) else {continue}
            let left=String(decoding:bytes[..<boundary],as:UTF8.self)
            guard let before=resolver?.resolvePreview(left),
                  before.count+verb.count==preview.count,
                  ["想","打算","可以","要不要","需要","能不能","帮我","不妨","不如"].contains(where:before.hasSuffix),
                  preview.hasPrefix(before.dropLast()) else {continue}
            return before+verb
        }
        return nil
    }

    private func resolved(_ spelling:String) -> String? {
        #if os(iOS)
        if let prior=answers[spelling] {return prior.isEmpty ? nil:prior}
        let text=resolver?.resolvePreview(spelling).map{spokenPhrase(spelling,preview:$0) ?? $0}
        answers[spelling]=text ?? ""
        return text
        #else
        guard let text=resolver?.resolvePreview(spelling) else {return nil}
        return spokenPhrase(spelling,preview:text) ?? text
        #endif
    }
    private func spatial(_ raw:String, excluding:[Candidate]) -> PhoneSpellingHint? {
        guard raw.utf8.count>=4 else {return nil}
        #if os(iOS)
        guard !contacts.isEmpty || !reference.isEmpty || !zones.isEmpty else {return nil}
        #else
        guard !contacts.isEmpty || !reference.isEmpty else {return nil}
        #endif
        let direct = Pinyin.shared.wordCost(raw) ?? Int.max
        guard direct>780 else {return nil}
        // On a hand switch, the prior can briefly point the wrong way.
        // Retain a second path computed from the physical landing itself.
        // A clear result on that path always wins over an older offset.
        let primary=Pinyin.spatialReading(raw,contacts:reference)
        var adjusted=primary?.strong==true || contacts==reference ? primary:Pinyin.spatialReading(raw,contacts:contacts)
        #if os(iOS)
        if primary?.strong != true && zones != contacts && zones != reference,
           let regional=Pinyin.spatialReading(raw,contacts:zones) {
            if regional.strong {
                if adjusted?.strong != true {adjusted=regional}
                else if regional.code != adjusted?.code,
                        let a=resolved(regional.code),let b=adjusted.flatMap({resolved($0.code)}),
                        let x=PhoneContext.strength(a),let y=PhoneContext.strength(b), x>=y {adjusted=regional}
            } else if let base=primary,adjusted?.code==regional.code,regional.code != base.code,
                      Pinyin.spellingCost(regional.code)+160 < Pinyin.spellingCost(base.code),
                      Pinyin.spellingCost(regional.code,conversational:true)<=Pinyin.spellingCost(base.code,conversational:true) {
                // An extra near-edge change needs agreement between the
                // general and key-specific calibration, evidence at each
                // disputed tap and a substantially better full spelling.
                let supported=zip(base.code.utf8,regional.code.utf8).enumerated().allSatisfy { i,letters in
                    letters.0==letters.1 ||
                    (contacts.contains{$0.index==i && $0.alternative==letters.1 && $0.margin<90} &&
                     reference.contains{$0.index==i && $0.alternative==letters.1 && $0.margin<155})
                }
                if supported {adjusted=(regional.code,true)}
            }
        }
        #endif
        guard let best=adjusted?.strong==true ? adjusted:primary ?? adjusted,
              let word=resolved(best.code),word.count>1,
              word != excluding.first?.text,canDisplay(word) else {return nil}
        // Where several near-edge paths are close, require more support
        // from the existing language model before accepting on Space.
        let edge=(best.code==primary?.code ? reference:contacts).contains{$0.margin<=175}
        let gain=PhoneContext.strength(word).map{$0-(PhoneContext.strength(excluding.first?.text ?? "") ?? $0)} ?? 0
        let distinct=best.strong || (gain>=14 && edge && word.count>=3)
        return .init(source:raw,spelling:best.code,word:word,
                     confident:distinct && direct>1100,strongEvidence:true)
    }

    // Adjacent swapped letters can straddle a word boundary. Consider them
    // across the whole reading as well as the single-word search.
    private func localEdit(_ raw:String, cost:Int) -> PhoneSpellingHint? {
        let bytes=Array(raw.utf8)
        var best=1_000_000, next=1_000_000, code=""
        let repeated = zip(bytes,bytes.dropFirst()).contains(where: { $0 == $1 })
        guard repeated || (cost>=1_000_000 && bytes.count>=7) else { return nil }
        for i in 1..<bytes.count {
            var alt=bytes
            if repeated {
                guard bytes[i]==bytes[i-1] && (i==1 || bytes[i-2] != bytes[i]) else {continue}
                alt.remove(at:i)
            } else {
                alt.swapAt(i-1,i)
            }
            let spelling=String(decoding:alt,as:UTF8.self)
            let score=Pinyin.spellingCost(spelling)
            if score<best {next=best;best=score;code=spelling}
            else {next=min(next,score)}
        }
        guard !code.isEmpty, best<max(920,bytes.count*186), best+340<cost, next>best+95,
              let word=resolved(code),word.count>1,
              canDisplay(word) else {return nil}
        return .init(source:raw,spelling:code,word:word,confident:true,strongEvidence:true)
    }

    private func firstSyllableCompleted(_ pieces:[Substring],spelling:String,boundary:Int)->Bool {
        guard pieces.count>=3,boundary==pieces[0].utf8.count+pieces[1].utf8.count,
              pieces[1].count==1,let initial=pieces[0].first else {return false}
        let syllable=String(spelling.prefix(boundary+1))
        return syllable.first==initial && (Pinyin.shared.wordCost(syllable) ?? Int.max)<880
    }

    func hint(_ raw:String, candidates:[Candidate], preview:String, reading:String, inDraft:Bool) -> PhoneSpellingHint? {
        #if os(iOS)
        alternative=nil
        #endif
        align(to:raw)
        guard raw.utf8.count>=4,raw.utf8.allSatisfy({(97...122).contains($0)}) else {return nil}
        let wholeWords = Pinyin.hasWholeWords(raw)
        #if os(iOS)
        // Memoize only within this one comparison. No raw spelling cache
        // survives the keystroke.
        defer {answers.removeAll(keepingCapacity:true)}
        let personal = !inDraft && candidates.first?.commitsWhole != true ?
            personalAlternative(raw,preview:preview):nil
        if wholeWords {
            if let personal {return personal}
            // A single touch very near the shared boundary may denote a
            // different complete word. Offer a choice, never auto-replace.
            if !inDraft,candidates.first?.commitsWhole != true,raw.count<=12,
               let edge=reference.min(by:{$0.margin<$1.margin}),edge.margin<=115 {
                var code=Array(raw.utf8)
                guard code.indices.contains(edge.index) else {return nil}
                code[edge.index]=edge.alternative
                let variant=String(decoding:code,as:UTF8.self)
                if Pinyin.hasWholeWords(variant),let word=resolved(variant),
                   word != preview,word.count>=2,canDisplay(word) {
                    return .init(source:raw,spelling:variant,word:word)
                }
            }
            // An existing whole-word reading with weak grammar support can
            // still be a neighbouring-key typo. Let the bounded correction
            // search compare it; strong readings keep the old early exit.
            if (PhoneContext.strength(preview) ?? 0) >= 0 {return nil}
        }
        // Interpret a final r as colloquial 儿 only if both the root
        // and its exact dictionary form exist. Initials remain available.
        if !inDraft,raw.hasSuffix("r"),!raw.hasSuffix("er"),
           candidates.first?.commitsWhole != true,
           let base=resolved(String(raw.dropLast())),base.count>=2 {
            let suffix=String(raw.dropLast())+"er"
            if let colloquial=resolved(suffix),colloquial==base+"儿",
               colloquial != preview, Pinyin.shared.wordCost(suffix) != nil {
                return .init(source:raw,spelling:suffix,word:colloquial,confident:true,strongEvidence:true)
            }
        }
        #else
        guard !wholeWords else {return nil}
        #endif
        let result=standardHint(raw,candidates:candidates,preview:preview,reading:reading,inDraft:inDraft)
        if wholeWords {
            let hwPresent=PhoneContext.strength(preview) ?? 0
            guard let result, result.confident, let strength=PhoneContext.strength(result.word) else {return nil}
            let gain=strength-hwPresent
            guard gain>=8 || (hwPresent >= -2 && gain>=3) else {return nil}
            return result
        }
        #if os(iOS)
        guard !inDraft, candidates.first?.commitsWhole != true else {return result}
        var extra:PhoneSpellingHint?
        let ranked=PhoneFlow.propose(raw,preview:preview,reading:reading,regular:result,touches:wider,
                                     alternative:&extra,resolve:resolved)
        // Compute the same physical/linguistic baseline as on a cold
        // keyboard first. A learned neighbour is only a suggestion and
        // must not demote a confident result for the very same word.
        let best=residualTap(raw,preview:preview,first:ranked)
        if let extra,extra.word != best?.word {alternative=extra}
        // When a new automatic path displaces a viable manual suggestion,
        // keep the old full reading in the spare slot. Do not add another
        // suggestion by deleting a key, displace the literal, or let this
        // path silently change the Space action.
        if let best,best.confident,alternative==nil,let previous=result,!previous.confident,
           previous.word != best.word,previous.word != preview,
           previous.spelling.utf8.count>=raw.utf8.count,raw.utf8.count>=7,
           (3...14).contains(previous.word.count),canDisplay(previous.word),
           let oldScore=PhoneContext.strength(previous.word),
           let newScore=PhoneContext.strength(best.word),oldScore>=max(-22,newScore-2) {
            alternative=PhoneSpellingHint(source:raw,spelling:previous.spelling,word:previous.word)
        }
        if let personal,best?.confident != true {
            if personal.spelling==best?.spelling {return best}
            return personal
        }
        return best
        #else
        return result
        #endif
    }

    #if os(iOS)
    /// A repeated physical slip can also spell a *different valid word*.
    /// Offer that user's likely word beside the literal one. This path alone
    /// is never enough to change the meaning on Space.
    private func personalAlternative(_ raw:String,preview:String)->PhoneSpellingHint? {
        guard learned.count==1,let (i,letter)=learned.first, i>=0,i<raw.utf8.count else{return nil}
        var bytes=Array(raw.utf8)
        bytes[i]=letter
        let code=String(decoding:bytes,as:UTF8.self)
        guard Pinyin.spellingCost(code)<1_000_000,let word=resolved(code),word != preview,
              word.count>=2,canDisplay(word) else{return nil}
        return .init(source:raw,spelling:code,word:word)
    }
    #endif

    #if os(iOS)
    /// A previous repair can leave one missed letter behind. Revisit only
    /// unchanged keys with physical evidence and score the *whole* phrase.
    /// Never try to explain deleted keys using an unaligned touch index.
    private func residualTap(_ raw:String,preview:String,first:PhoneSpellingHint?) -> PhoneSpellingHint? {
        guard (6...63).contains(raw.utf8.count),!wider.isEmpty, !Pinyin.shared.hasAbbreviation(raw) else {return first}
        let auto=first.flatMap{$0.confident && $0.strongEvidence ? $0:nil}
        let word=auto?.word ?? preview,code=auto?.spelling ?? raw
        guard raw.utf8.count==code.utf8.count,word.count>=3 else {return first}
        let original=Array(raw.utf8),base=Array(code.utf8)
        // Only consider the question particle at an actual N/M border.
        // Preserve 哪 and location expressions such as 去那 and 在那.
        if code.hasSuffix("na"),word.hasSuffix("那"),
           wider.contains(where:{$0.index==base.count-2 && $0.alternative==109 && $0.margin<=235}),
           PhoneMandarin.isQuestionStem(word.dropLast()) {
            let spelling=String(code.dropLast(2))+"ma"
            if let result=resolved(spelling),result==word.dropLast()+"吗" {
                return .init(source:raw,spelling:spelling,word:result,confident:true,strongEvidence:true)
            }
        }
        let candidates=wider.filter{
            $0.margin<=180 && base.indices.contains($0.index) && base[$0.index]==original[$0.index]
        }
        guard !candidates.isEmpty,let context=PhoneContext.strength(word) else {return first}
        let general=min(10000,Pinyin.spellingCost(code))
        let everyday=min(10000,Pinyin.spellingCost(code,conversational:true))
        var paths=[(String,Int)]()
        // Bound both lexical work during a burst and Rime calls.
        for edge in candidates.sorted(by:{$0.margin<$1.margin}).prefix(5) {
            var bytes=base
            bytes[edge.index]=edge.alternative
            let candidate=String(decoding:bytes,as:UTF8.self)
            let commonGain=everyday-Pinyin.spellingCost(candidate,conversational:true)
            guard commonGain>=125 else {continue}
            let fullGain=general-Pinyin.spellingCost(candidate)
            guard fullGain>=(auto==nil ? 0:-80) else {continue}
            paths.append((candidate,commonGain+fullGain/4-edge.margin))
        }
        var best:(score:Int,code:String,line:String)?
        var second=Int.min
        for (candidate,bonus) in paths.sorted(by:{$0.1>$1.1}).prefix(2) {
            guard let line=resolved(candidate),line != word,line.count>=3,
                  abs(line.count-word.count)<=1,canDisplay(line),
                  !PhoneMandarin.protectsTime(word,over:line),
                  let language=PhoneContext.strength(line),language>=context+8 else {continue}
            let score=bonus+12*(language-context)
            if score>(best?.score ?? Int.min) {
                second=best?.score ?? Int.min
                best=(score,candidate,line)
            } else {second=max(second,score)}
        }
        guard let best, best.score>215 && best.score-75>second else {return first}
        return .init(source:raw,spelling:best.code,word:best.line,confident:true,strongEvidence:true)
    }
    #endif

    private func standardHint(_ raw:String,candidates:[Candidate],preview:String,reading:String,inDraft:Bool)->PhoneSpellingHint? {
        // In a translation draft show a spatial recovery as an explicit
        // alternate only. It must not replace the pending spelling, become
        // the network preview or change the Space action.
        if inDraft,candidates.first?.commitsWhole != true,
           let hint=spatial(raw,excluding:candidates) {
            return PhoneSpellingHint(source:raw,spelling:hint.spelling,word:hint.word)
        }
        let single=oneSlip(raw,candidates:candidates,preview:preview,reading:reading,inDraft:inDraft)
        guard !inDraft,candidates.first?.commitsWhole != true else {return single}
        // One incomplete syllable can already be a successful Rime completion.
        // If expanding that initial yields the existing, better-supported
        // sentence, don't replace it with a different guess on Space.
        if let single,single.confident,single.spelling.utf8.count>=raw.utf8.count,
           preview.count>=3,preview==candidates.first?.text,preview != single.word,
           reading.split(separator:" ").filter({!$0.contains(where:{"aeiouv".contains($0)})}).count==1,
           let present=PhoneContext.strength(preview),let suggested=PhoneContext.strength(single.word),
           present>suggested {
            let paths=Pinyin.nearestReadings(raw)
            if let best=paths.first,paths.contains(where:{
                $0.kind==1 && $0.cost<=best.cost+257 && resolved($0.code)==preview
            }) {
                return PhoneSpellingHint(source:raw,spelling:single.spelling,word:single.word)
            }
        }
        // Colloquial contrasts such as 搜到了 / 收到了 are both intentional
        // inputs. Run this check even for the fast lexical path. A recovered
        // final or retroflex should stay tappable rather than silently win.
        if let single,single.confident, single.spelling.utf8.count==raw.utf8.count+1,
           Self.isContrast(raw,single.spelling),!preview.utf8.contains(where:{$0<128}) {
            let syllables=reading.split(separator:" ")
            let lexical=Pinyin.shared.familiarPhrase(single.spelling,exact:single.word)
            if syllables.count==preview.count && syllables.joined()==raw &&
                syllables.allSatisfy({$0.contains(where:{"aeiouv".contains($0)})}) &&
                !(lexical && (PhoneContext.strength(preview) ?? 0)<0) {
                return PhoneSpellingHint(source:raw,spelling:single.spelling,word:single.word)
            }
        }
        #if os(iOS)
        // A spatial repair can explain the touches but still produce a
        // broken sentence. Let it compete with the joint explanation.
        if (8...63).contains(raw.utf8.count),
           (reference.contains{$0.margin<=175} || contacts.contains{$0.margin<=175}),
           !Pinyin.shared.hasAbbreviation(raw),
           Pinyin.spellingCost(raw)>raw.utf8.count*116,
           single?.confident != true || (single?.spelling.count==raw.count &&
              (single.flatMap{PhoneContext.strength($0.word)} ?? 0)<0) {
            let original=Pinyin.spatialReading(raw,contacts:reference,allowingGap:true)
            let adjusted=original?.strong==true || reference==contacts ? original:
                Pinyin.spatialReading(raw,contacts:contacts,allowingGap:true)
            if let best=adjusted?.strong==true ? adjusted:original ?? adjusted,
               let word=resolved(best.code),word.count>=3,word != candidates.first?.text,canDisplay(word) {
                let physical=best.code==original?.code ? reference:contacts
                let near=physical.contains{$0.margin<=170}
                let other=single?.word ?? preview
                let improvement=(PhoneContext.strength(word) ?? -60) - (PhoneContext.strength(other) ?? -12)
                let clearer=improvement>=16 || (best.strong && improvement>=5)
                let confident=near && raw.count>=10 && (clearer || (single==nil && best.strong))
                if confident || single==nil {
                    return .init(source:raw,spelling:best.code,word:word,
                                 confident:confident,strongEvidence:confident)
                }
            }
        }
        #endif
        return single
    }

    private static func isContrast(_ raw:String,_ adjusted:String)->Bool {
        let offset=zip(raw.utf8,adjusted.utf8).prefix(while:{$0==$1}).count
        guard offset>0, adjusted.utf8.count==raw.utf8.count+1,
              raw.utf8.dropFirst(offset).elementsEqual(adjusted.utf8.dropFirst(offset+1)) else {return false}
        let inserted=adjusted.utf8.dropFirst(offset).first
        let prior=raw.utf8.prefix(offset).last
        return (inserted==103 && prior==110) || (inserted==104 && [99,115,122].contains(prior ?? 0))
    }

    private func oneSlip(_ raw:String,candidates:[Candidate],preview:String,reading:String,inDraft:Bool)->PhoneSpellingHint? {
        let first=originalHint(raw,candidates:candidates,preview:preview,reading:reading,inDraft:inDraft)
        guard !inDraft,raw.utf8.count>=6,candidates.first?.commitsWhole != true,
              !Pinyin.shared.hasAbbreviation(raw),
              (Pinyin.shared.wordCost(raw) ?? Int.max)>880 else {return first}
        let repeated=zip(raw.utf8,raw.utf8.dropFirst()).contains(where:{$0==$1})
        if let first,first.confident && first.strongEvidence && (first.spelling.count>=raw.count || repeated) {return first}
        let cost=Pinyin.spellingCost(raw)
        guard cost>max(800,raw.utf8.count*67) else {return first}
        let paths=Pinyin.nearestReadings(raw)
        guard let best=paths.first,best.cost < raw.utf8.count*204+250 else {return first}
        let broken=preview.utf8.contains(where:{$0<128})
        let old=PhoneContext.strength(preview)
        let parts=reading.split(separator:" ")
        let pronounced = !broken && parts.count==preview.count && parts.joined()==raw &&
            parts.allSatisfy{$0.contains(where:{"aeiouv".contains($0)})}
        var leader:(code:String,word:String,kind:Int,cost:Int,score:Int,evidence:Int)?
        var runnerUp=Int.max
        let initial=first?.spelling
        for path in paths where path.cost<=best.cost+235 {
            // A backspace, not an inferred omission, is the user's decision.
            // Do not use an invented deletion to displace a valid reading.
            if path.kind==4 {continue}
            guard let word=initial==path.code ? first?.word:resolved(path.code),
                  word.count>=2,canDisplay(word) else {continue}
            if !broken && word==candidates.first?.text {
                if path.kind==2 {return first}
                continue
            }
            let difference=old.map{(PhoneContext.strength(word) ?? $0)-$0} ?? 0
            // Compare the repaired alternatives even when Rime has an
            // untranslated ASCII tail and no complete baseline score.
            let evidence=old==nil ? PhoneContext.strength(word) ?? 0 : difference
            let weighted=path.cost-14*max(-24,min(24,evidence))
            if weighted < (leader?.score ?? Int.max) {
                runnerUp=leader?.score ?? runnerUp
                leader=(path.code,word,path.kind,path.cost,weighted,difference)
            }else{runnerUp=min(runnerUp,weighted)}
        }
        guard let chosen=leader else {return first}
        let advantage=cost-chosen.cost
        let margin=runnerUp==Int.max ? 500:runnerUp-chosen.score
        let word=chosen.word
        let lengthChange=abs(preview.count-word.count)
        let left=zip(preview,word).prefix(while:{$0==$1}).count
        let right=zip(preview.reversed(),word.reversed()).prefix(while:{$0==$1}).count
        let changed=max(preview.count,word.count)-left-right
        let aligned=broken || (word.count>=3 && lengthChange<=1 && changed<=max(3,preview.count/2))
        let ev=chosen.evidence
        let likelyGap=chosen.kind==1 && advantage>135 && margin>=65
        let brokenReading=broken && cost>=1_000_000 && margin>120 && chosen.kind != 3
        let grammatical=ev>=13 && margin>75 && advantage>20 || ev>=9 && likelyGap && advantage>225
        let distinctFinal=pronounced && chosen.kind==1 && Self.isContrast(raw,chosen.code)
        let intentionalKey=pronounced && chosen.kind==3 && (ev<24 || margin<180 || advantage<180)
        let restored=chosen.kind==1 && word.count>=3 && !pronounced && cost>=1_000_000 &&
            (broken || ev>=5 || (ev>0 && parts.count != preview.count)) &&
            (margin>=125 || (margin>=60 && ev>=8)) &&
            (first==nil || first?.confident==false || (first?.spelling.count ?? 0)<raw.count)
        let repair=aligned && !distinctFinal && !intentionalKey && (restored || brokenReading || (grammatical && word.count>=3))
        // Protect a complete word at the disputed position. An alternative
        // changing a sentence's meaning needs corroborating phrase evidence.
        if repair && (!pronounced || ev>=13 || !Pinyin.shared.supports(preview,over:word,pieces:parts)) {
            return PhoneSpellingHint(source:raw,spelling:chosen.code,word:word,confident:true,strongEvidence:true)
        }
        if first==nil && (aligned || (!pronounced && likelyGap)) && advantage>50 && (ev>=5 || !pronounced) {
            return PhoneSpellingHint(source:raw,spelling:chosen.code,word:word)
        }
        return first
    }

    private func originalHint(_ raw:String,candidates:[Candidate],preview:String,reading:String,inDraft:Bool)->PhoneSpellingHint? {
        let book=Pinyin.shared
        let protected = inDraft || candidates.first?.personalWord==true
        let literal=Pinyin.spellingCost(raw)
        let incomplete = preview.utf8.contains { $0 < 128 }
        // Rime may display the same partial Han prefix as the corrected
        // whole word ("开会" + raw "i"). They have different commit behavior.
        let visible = incomplete ? [] : candidates
        var simpleEdit:PhoneSpellingHint?
        let pieces=reading.split(separator:" ")
        let initials=pieces.filter { !$0.contains(where: { "aeiouv".contains($0) }) }.count
        let hasInitial = initials>0
        let fullyRead = !incomplete && !hasInitial && pieces.count == preview.count
        // In unseparated pinyin, -n/n- and -ng/g- often span two real
        // syllables. A doubled vowel (xiaa, haoo) cannot use that rule.
        let cleanJoin = !incomplete && zip(pieces,pieces.dropFirst()).contains {
            guard $0.last==$1.first else {return false}
            if ["zh","ch","sh"].contains($0) {return $1.count>1}
            return fullyRead && ($0.last=="n" || $0.last=="g")
        }
        if !protected && !book.hasAbbreviation(raw) {
            if let match=spatial(raw,excluding:visible) { return match }
            if !cleanJoin {
                simpleEdit=localEdit(raw,cost:literal)
                // Rime has native support for a number of transposed finals.
                // Do not "fix" an already repaired result a second time.
                if let simpleEdit, simpleEdit.word == visible.first?.text { return nil }
            }
            // A doubled letter can also be the result of a swapped pair
            // or a neighbouring key. Compare the complete readings below
            // before discarding a keystroke.
        }
        var result:PhoneSpellingHint?
        if !protected && raw.utf8.count>=7 {
            result=book.sentenceCorrection(raw,excluding:visible)
        }
        let single = book.correction(raw,excluding:visible)
        guard let hint=(raw.utf8.count<10 ? single ?? result : result ?? single) else {
            if let simpleEdit, simpleEdit.spelling.utf8.count<raw.utf8.count ||
                Pinyin.spellingCost(simpleEdit.spelling) < raw.count*120 {return simpleEdit}
            return nil
        }
        let cost=Pinyin.spellingCost(hint.spelling)
        if let simpleEdit, Pinyin.spellingCost(simpleEdit.spelling) <= cost+(hint.confident ? 80:160) {
            return simpleEdit
        }
        let gain=literal-cost
        if cleanJoin && raw.count>hint.spelling.count {return nil}
        // Avoid filling the second slot with an implausible repair on an
        // already coherent sentence. Keep the literal Rime alternatives.
        if fullyRead && raw.utf8.count>=11 &&
            (literal<raw.utf8.count*92 || (gain<490 && !hint.confident)) { return nil }
        var word=resolved(hint.spelling) ?? hint.word
        // If a sentence path explicitly ends in the particle 吧, retain that
        // particle when the grammar model gives the verb 把 in final position.
        if word.count>=4, word.hasSuffix("把"), hint.word.hasSuffix("吧"),
           !word.hasSuffix("一把") { word=String(word.dropLast())+"吧" }
        guard word != visible.first?.text, canDisplay(word) else { return nil }
        let unlikely = literal>=1_000_000 || (gain>480 && literal>raw.utf8.count*113)
        let unambiguous = incomplete && gain>380 && cost<raw.utf8.count*170
        let missing = hint.spelling.utf8.count == raw.utf8.count+1 &&
            word.count>=3 && gain>520 && cost*3<literal*2
        let veryLikely = unlikely && (book.wordCost(raw) ?? Int.max)>1100 &&
            (hint.confident || missing || unambiguous || (raw.utf8.count<=9 && cost<790 && literal>=1_000_000))
        // Never silently drop a single initial that could denote a whole
        // character, or change two distant words to explain one short slip.
        let leadingInitial = pieces.first.map { !$0.contains(where:{ "aeiouv".contains($0) }) } ?? false
        let dropsInitial = hasInitial && !incomplete && raw.count>hint.spelling.count &&
            word.count<preview.count && (leadingInitial || raw.count>=9)
        let spread = !incomplete && preview.count>=6 && preview.count==word.count &&
            zip(preview,word).filter { $0 != $1 }.count>=4
        // A correction late in a sentence should not rewrite a previously
        // well-formed prefix. Allow the immediately preceding homophone to
        // change with context, but don't silently change several earlier words.
        var changedPrefix=false
        if !incomplete && initials==1 && word.count>=4 && word.count+1==preview.count &&
            hint.spelling.count>=raw.count {
            let boundary=zip(raw.utf8,hint.spelling.utf8).prefix(while:{$0==$1}).count
            var shared=boundary
            var matched=0
            for piece in pieces {
                if shared<piece.utf8.count {break}
                shared-=piece.utf8.count
                matched+=1
            }
            let same=zip(preview,word).prefix(while:{$0==$1}).count
            // mi + g, sha + g etc. can be the damaged syllable itself,
            // not a separate earlier word. Only relax the boundary for a
            // single, exact missing n with an unchanged following tail.
            if shared==0, matched>0, matched<pieces.count, pieces[matched]=="g",
               raw.count+1==hint.spelling.count, hint.spelling.dropFirst(boundary).first=="n",
               raw.dropFirst(boundary)==hint.spelling.dropFirst(boundary+1),
               word.suffix(2)==preview.suffix(2) {matched-=1}
            changedPrefix = same+1<matched
            // A bad syllable can also make Rime reinterpret the entire
            // prefix. Check the earlier *complete* syllables in isolation.
            // A matching independent reading is evidence that the repair
            // actually restores those earlier words, without any host reads.
            if changedPrefix, veryLikely, word.suffix(2)==preview.suffix(2) {
                let stable=pieces.prefix(matched-1)
                if stable.count==1 && leadingInitial && hint.spelling.count==raw.count+1 &&
                    firstSyllableCompleted(pieces, spelling:hint.spelling, boundary:boundary) {
                    changedPrefix=false
                } else if stable.allSatisfy({$0.contains(where:{"aeiouv".contains($0)})}),
                          let expected=resolver?.resolvePreview(stable.joined()),
                          expected.count==stable.count,word.hasPrefix(expected) {
                    changedPrefix=false
                }
            }
        }
        let ambiguousJoin = cleanJoin && !fullyRead
        // A cheaper expression is not evidence that an intact sentence
        // was mistyped. Without an ambiguous touch or an actual duplicate,
        // do not silently replace a fully pronounced multi-word reading.
        // Require at least a full dictionary word of evidence (880 plus
        // the 35-point boundary). Small unigram cost differences do not count.
        let completeSentence = fullyRead && pieces.count>=4 && gain<915 &&
            pieces.joined()==raw && word.count>=preview.count &&
            book.supports(preview,over:word,pieces:pieces)
        let prefer = !completeSentence && !dropsInitial && !spread && !changedPrefix &&
            !ambiguousJoin && (hint.confident || veryLikely)
        return .init(source:raw,spelling:hint.spelling,word:word,
                     confident:prefer,strongEvidence:veryLikely)
    }
}
#endif

#if os(iOS)
extension Composer {
    func typePhoneLetter(_ letter:String, dx:Double, dy:Double) {
        #if SUIYI_RIME
        if !busy,!sensitiveField,!privateField,layout == .pinyin,phoneTail==0,roman.utf8.count<64 {
            if usesLearnedLanding,let c=letter.utf8.first,letter.utf8.count==1,(97...122).contains(c) {
                let point=adaptiveTouch.tap(c,index:roman.utf8.count,prefix:roman.hashValue,dx:dx,dy:dy,manual:thumbOffsets)
                let actual=String(UnicodeScalar(point.letter))
                let base=thumbOffsets?.corrected(letter,dx:dx,dy:dy) ?? (dx,dy)
                phoneDecoder.record(actual,after:roman,dx:point.x,dy:point.y,
                    unadjusted:point.letter==c ? base:nil,zone:adaptiveTouch.zoneEstimate,
                    learnedNeighbor:adaptiveTouch.learnedNeighbor)
                type(actual)
                return
            }
            let relative=thumbOffsets?.corrected(letter,dx:dx,dy:dy) ?? (dx,dy)
            phoneDecoder.record(letter,after:roman,dx:relative.0,dy:relative.1)
        }
        #endif
        type(letter)
    }
}
#endif
#endif
