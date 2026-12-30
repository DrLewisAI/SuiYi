import Foundation

/// Short-lived, editor-local overrides for deliberate alternate picks.
/// A token can only move a candidate the engine has already produced.
/// Never store raw keys or words, or push these overrides to the other device.
struct RecentChoices {
    struct Key: Hashable {
        let spelling:Int
        let after:Int?
        let prior:Int?
        init(_ code:String,after:String?,prior:String?) {
            spelling=code.hashValue
            self.after=after?.hashValue
            self.prior=prior?.hashValue
        }
    }
    struct Pick {
        let token:Int
        let index:Int?
        let time:TimeInterval
    }
    private var values=[Key:Pick]()
    private var undo:(Key,Pick?,TimeInterval)?
    static let lifetime:TimeInterval=120
    func choice(_ key:Key,at time:TimeInterval=ProcessInfo.processInfo.systemUptime)->Pick? {
        guard let hit=values[key],(0..<Self.lifetime).contains(time-hit.time) else {return nil}
        return hit
    }
    mutating func select(_ item:Candidate,key:Key,at time:TimeInterval=ProcessInfo.processInfo.systemUptime) {
        let previous=choice(key,at:time)
        if values.count>=48,values[key]==nil,let oldest=values.min(by:{$0.value.time<$1.value.time})?.key {
            values.removeValue(forKey:oldest)
        }
        values[key]=Pick(token:item.text.hashValue,index:item.engineIndex,time:time)
        undo=(key,previous,time)
    }
    mutating func finish() {undo=nil}
    mutating func retract(at time:TimeInterval=ProcessInfo.processInfo.systemUptime) {
        if let (key,previous,then)=undo,(0..<1.5).contains(time-then) {values[key]=previous}
        undo=nil
    }
    mutating func forget(_ code:String) {
        let token=code.hashValue
        values=values.filter{$0.key.spelling != token}
        undo=nil
    }
}

/// One per editor. Never reread editor text; keep only accepted short
/// fragments for a few seconds and discard on focus/mode/caret changes.
@MainActor final class ExpressionSession {
    let store:PatternStore
    let writes:Bool
    private struct Piece {
        let text:String
        let code:String?
        let time:TimeInterval
    }
    private var tail:[Piece]=[]
    private var lastUndo:UUID?
    private var blocked=Set<Int>()
    private var now:()->TimeInterval
    private(set) var predictions=[String]()
    init(_ store:PatternStore,writes:Bool=true,
         now:@escaping()->TimeInterval={ProcessInfo.processInfo.systemUptime}) {
        self.store=store
        self.writes=writes
        self.now=now
    }
    private func expire(){
        if let t=tail.last, now()-t.time>40 {boundary()}
    }
    func boundary() {
        tail.removeAll(keepingCapacity:true)
        predictions=[]
        if let lastUndo {store.forgetUndo(lastUndo);self.lastUndo=nil}
    }
    func hide() {predictions=[]}
    var lastWord:(word:String,spelling:String?,prior:String?)? {
        expire()
        guard let last=tail.last else {return nil}
        return (last.text,last.code,tail.dropLast().last?.text)
    }
    func specific(_ raw:String)->String? {
        guard !blocked.contains(raw.hashValue),let last=lastWord,let prior=last.prior else {return nil}
        return store.resolved("q/"+prior+"/"+last.word+"/"+raw).first
    }
    func forget(_ raw:String) {blocked.insert(raw.hashValue);boundary()}
    func undo(){
        if let lastUndo {store.undoChinese(lastUndo)}
        boundary()
    }
    func commit(_ word:String,code:String?,punctuation:Bool,learn:Bool) {
        expire()
        guard ExpressionBook.safe(word,max:18) else {boundary();return}
        let previous=tail.last, prior=tail.dropLast().last
        if learn && writes && store.options.learn {
            lastUndo=store.chinese(word,code:code,last:previous?.text,before:prior?.text,
                lastCode:previous?.code,fragments:tail.map(\.text))
        }
        guard !punctuation else {boundary();return}
        if tail.count>=6 {tail.removeFirst()}
        tail.append(Piece(text:word,code:code,time:now()))
        predictions=generate(current:word,previous:previous?.text,learn:learn)
    }
    private func generate(current:String, previous:String?,learn:Bool)->[String] {
        guard store.options.predict else {return []}
        var lines=[String]()
        func add(_ words:[String]) {
            for word in words where word != current && word.count<=14 && !lines.contains(word) {
                if lines.count==5 {break}
                lines.append(word)
            }
        }
        if learn {
            let pair=previous.map{store.resolved("b/"+$0+"/"+current)} ?? []
            let direct=store.resolved("n/"+current)
            let spans=store.resolved("s/"+current)
            // Extend the likely next word only along an actually repeated
            // continuation, rather than splicing unrelated predictions.
            if let first=pair.first ?? direct.first,
               let best=spans.first(where:{$0.hasPrefix(first)}) {
                let compatible=spans.filter{$0.hasPrefix(best)}
                add([compatible.max(by:{$0.count<$1.count}) ?? best])
            }
            add(pair)
            add(direct)
            add(spans)
        }
        if store.options.domains {
            let blocked=store.options.disabledGroups
            func allowed(_ suffix:String)->Bool {
                if blocked.isEmpty {return true}
                let combined=(previous ?? "")+current+suffix
                return !WorkVocabulary.terms.contains{blocked.contains($0.group) && combined.contains($0.word)}
            }
            if let previous, let extended=WorkVocabulary.replies[previous+current] {add(extended.filter(allowed))}
            add(WorkVocabulary.predicted(current).filter(allowed))
        }
        return lines
    }
    func rank(_ input:[Candidate],raw:String,learn:Bool,allowContext:Bool)->[Candidate] {
        guard !raw.isEmpty, !blocked.contains(raw.hashValue) else {return input}
        expire()
        let vocabulary=store.options.domains ? WorkVocabulary.matching(raw).filter(store.options.allows):[]
        var learned:String?
        if learn && allowContext && store.options.learn {
            if let last=tail.last {learned=specific(raw) ?? store.resolved("c/"+last.text+"/"+raw).first}
            if learned==nil {learned=store.resolved("p/"+raw).first}
        }
        guard !vocabulary.isEmpty || learned != nil else {return input}
        var out=input
        let protected=input.first?.personalWord==true
        for term in vocabulary.reversed() {
            if out.first?.text==term.word {continue}
            // The imported dictionary often already contains a specialist
            // term with one occurrence. Keep its whole-word identity AND
            // promote it instead of abandoning the boost after deduplication.
            let existing=out.first{$0.text==term.word && $0.personalWord && $0.consumed==raw.utf8.count}
            let first = !protected && (term.word.count>=4 || term.word.utf8.allSatisfy{$0<128}
                || (existing != nil && term.word.count>=3))
            let location=first ? 0:1
            out.removeAll{$0.text==term.word}
            var choice=existing ?? Candidate(text:term.word,consumed:raw.utf8.count)
            choice.workspaceWord=true
            out.insert(choice,at:min(location,out.count))
        }
        if let learned,ExpressionBook.safe(learned,max:8),out.first?.text != learned {
            out.removeAll{$0.text==learned}
            out.insert(.init(text:learned,consumed:raw.utf8.count,personalWord:true),at:0)
        }
        return out
    }
    func acceptEnglish(_ job:Job?,text:String,original:String?) {
        guard writes, let job else {return}
        store.confirmedEnglish(job,selected:text,original:original)
    }
}
