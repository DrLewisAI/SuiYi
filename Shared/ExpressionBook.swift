import Foundation
import CryptoKit

/// Small weighted suffix model. The contexts are digests, never editor
/// text. First sightings only have a tag. Only the user's repeated, short
/// Han completions can be restored. Each device owns exactly one replica.
struct ExpressionBook:Codable,Equatable {
    struct Row:Codable,Equatable {
        let tag:UInt64
        var hits:Int
        var day:Int
        var value:String?
        func weight(_ now:Int)->Int {max(0,hits-max(0,now-day)/30)}
    }
    var origin:String
    var epoch:UInt64=0
    var revision:UInt64=0
    var rows:[UInt64:[Row]]=[:]
    var english=EnglishTaste()
    var count:Int {rows.values.reduce(0){$0+$1.filter{$0.value != nil}.count}}
    static let cap=1536
    static func day()->Int {Int(Date().timeIntervalSince1970/86400)}
    static func token(_ s:String)->UInt64 {
        let hash=SHA256.hash(data:Data(("voice-v1/"+s).utf8))
        return hash.withUnsafeBytes{$0.loadUnaligned(as:UInt64.self).littleEndian}
    }
    private static let sensitive=["密码","口令","密钥","验证码","卡号","身份证","病历号","住院号","患者姓名","手机号","家庭住址","银行卡","收件地址","支付码","助记词"]
    static func safe(_ w:String,max:Int=12)->Bool {
        guard !w.isEmpty, w.utf8.count<=max*4, w.count<=max,
              w.unicodeScalars.allSatisfy({(0x3400...0x9fff).contains($0.value)||(0x20000...0x323af).contains($0.value)}) else {return false}
        return !sensitive.contains(where:w.contains)
    }
    var valid:Bool {
        rows.count<=Self.cap && epoch<1_000_000_000_000 && revision<10_000_000_000 &&
        english.valid && rows.values.allSatisfy {list in
            list.count<=4 && list.allSatisfy {row in
                (1...24).contains(row.hits) && (0...1_000_000).contains(row.day) &&
                (row.value.map {row.hits>=2 && Self.safe($0) && Self.token("w/"+$0)==row.tag} ?? true)
            }
        }
    }
    private mutating func add(_ context:String,_ text:String,day:Int,minimum:Int=2) {
        let key=Self.token(context),tag=Self.token("w/"+text)
        var list=(rows[key] ?? []).filter{$0.weight(day)>0}
        let n=min(24,(list.first(where:{$0.tag==tag})?.weight(day) ?? 0)+1)
        list.removeAll{$0.tag==tag}
        if n>=2 && !context.hasPrefix("s/") {
            for i in list.indices where list[i].hits>2 {list[i].hits-=1}
        }
        list.insert(Row(tag:tag,hits:n,day:day,value:n>=minimum ? text:nil),at:0)
        if list.count>4 {
            let score=list.map{$0.weight(day)}.min() ?? 0
            if let j=list.lastIndex(where:{$0.weight(day)==score}) {list.remove(at:j)}
        }
        rows[key]=list
    }
    mutating func observe(_ word:String,code:String?,last:String?,before:String?,lastCode:String?,fragments:[String]=[],day:Int=Self.day()) {
        guard Self.safe(word,max:18) else {return}
        if word.count<=6, let code, !code.isEmpty,code.count<=32,
           code.utf8.allSatisfy({ (97...122).contains($0) || $0==39 }) {
            add("p/"+code,word,day:day)
            if let last {
                add("c/"+last+"/"+code,word,day:day)
                if let before {
                    // Disambiguate a repeated pair even if the last word by
                    // itself is very common. Only the key's digest is kept.
                    add("q/"+before+"/"+last+"/"+code,word,day:day)
                }
                if let prior=lastCode, prior.count+code.count<=32,last != word,
                   (3...8).contains(last.count+word.count),Self.safe(last+word) {
                    add("p/"+prior+code,last+word,day:day,minimum:3)
                }
            }
        }
        if let last,word != last,word.count<=12 {
            add("n/"+last,word,day:day,minimum:word.count<=6 ? 2:3)
            if let before {
                add("b/"+before+"/"+last,word,day:day,minimum:word.count<=6 ? 2:3)
                // One context per starting point, kept separate from the
                // next word so that a longer completion cannot evict it.
                var rest=word
                let trail=fragments.isEmpty ? [before,last] : fragments
                for (piece,anchor) in zip(trail.reversed(),trail.reversed().dropFirst()) {
                    rest=piece+rest
                    guard Self.safe(rest) else {break}
                    if rest.count>=3 && anchor != rest {
                        add("s/"+anchor,rest,day:day,minimum:3)
                    }
                }
            }
        }
        // Also learn suffixes of a *single* continuous-pinyin commit. No
        // complete long sentence is retained. The first 2–6 characters are
        // used to look up a remaining fragment of up to 12 characters.
        if word.count>=5 {
            for n in 2...min(6,word.count-2) {
                let tail=String(word.dropFirst(n))
                if Self.safe(tail) {add("n/"+word.prefix(n),tail,day:day,minimum:3)}
            }
        }
        if rows.count>Self.cap {
            var bands=Array(repeating:[UInt64](),count:25)
            for (k,list) in rows {
                let weight=list.reduce(0) { max($0,$1.weight(day)) }
                bands[weight].append(k)
            }
            for k in bands.joined().prefix(96) {rows.removeValue(forKey:k)}
        }
        revision+=1
    }

    func ranked(_ context:String,with peer:Self?,day:Int=Self.day())->[String] {
        let key=Self.token(context)
        let here=rows[key] ?? [],other=(peer?.epoch==epoch ? peer?.rows[key]:nil) ?? []
        var scores=[String:Int]()
        for (offset,row) in (here+other).enumerated() {
            guard let word=row.value, row.weight(day)>=2 else {continue}
            let boost=offset<here.count ? 2:0
            scores[word,default:0]+=row.weight(day)*16+boost+max(0,7-offset)
        }
        return scores.keys.sorted { a,b in
            if scores[a]==scores[b] {return a<b}
            return scores[a]! > scores[b]!
        }
    }
    mutating func reset(beyond other:UInt64) {
        self=Self(origin:origin,epoch:max(epoch,other)+1,revision:1)
    }
}

struct EnglishTaste:Codable,Equatable {
    // Preferences are bounded counters over a fixed set of style traits.
    // No English wording, translation, embedding or prompt is stored.
    struct Bucket:Codable,Equatable {
        var total=0
        var votes=[Int](repeating:0,count:5)
        var valid:Bool { (0...100000).contains(total) && votes.count==5 && votes.allSatisfy{absSafe($0)} }
        private func absSafe(_ value:Int)->Bool {(-18...18).contains(value)}
        mutating func cast(_ preference:Int) {
            total=min(100000,total+1)
            // Keep the five slots for older phones. Length, slang, stops and
            // emphasis belong to the source sentence, never to a person.
            guard preference != 0 else { return }
            votes[0]=max(-18,min(18,votes[0]+preference))
        }
        func hint(plus other:Self?,work:Bool)->String {
            guard total+(other?.total ?? 0)>=3 else {return ""}
            let score=votes[0]+(other?.votes[0] ?? 0)
            let tie="Only between equally idiomatic choices with the same tone and emphasis, slightly favor "
            if score>=6 {return tie+"natural contractions."}
            if work && score <= -6 {return tie+"full forms."}
            return ""
        }
    }
    var work=Bucket(),casual=Bucket()
    var valid:Bool {work.valid && casual.valid}
    private static func form(_ line:String)->Int {
        let lower=line.lowercased().replacingOccurrences(of:"’",with:"'")
        let words=lower.split(whereSeparator:{!$0.isLetter && $0 != "'"}).map(String.init)
        func contraction(_ word:String)->Bool {
            ["n't","'m","'re","'ll","'ve","'d"].contains(where:word.hasSuffix) ||
                ["it's","that's","there's","here's","what's","he's","she's","let's","how's","who's"].contains(word)
        }
        let contracted=words.contains(where:contraction)
        let expanded=[" i am "," we are "," it is "," they are "," i will "," did not "," do not "," does not "," i have "," i would "," that is "," we will "," you are "," could not "," would not "," should not "," have not "," cannot "," will not "]
            .contains(where:(" "+words.joined(separator:" ")+" ").contains)
        return contracted == expanded ? 0 : (contracted ? 1 : -1)
    }
    mutating func accept(_ text:String,original:String?,professional:Bool) {
        // A single accepted suggestion is not evidence for its style.
        let difference=original.map {Self.form(text)-Self.form($0)} ?? 0
        let vote=abs(difference)==2 ? difference : 0
        if professional {work.cast(vote)} else {casual.cast(vote)}
    }
    func instruction(work isWork:Bool,peer:Self?)->String {
        isWork ? work.hint(plus:peer?.work,work:true):casual.hint(plus:peer?.casual,work:false)
    }
}
