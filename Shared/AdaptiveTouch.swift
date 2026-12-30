#if os(iOS)
import Foundation

/// Bounded local statistics only. There is no sequence, time, document
/// identifier or example text in this profile. Existing six-zone data loads
/// without any migration. Finer estimates start empty.
struct ReachProfile:Codable,Equatable,Sendable {
    struct Region:Codable,Equatable,Sendable {
        var x=0.0, y=0.0, count=0
        mutating func push(_ dx:Double,_ dy:Double) {
            count=min(64,count+1)
            let w=1.0/Double(count)
            x += w*(max(-0.44,min(0.44,dx))-x)
            y += w*(max(-0.42,min(0.42,dy))-y)
        }
        var valid:Bool {(0...64).contains(count) && abs(x)<=0.45 && abs(y)<=0.45}
    }
    var cells=Array(repeating:Region(),count:6)
    struct Keys:Codable,Equatable,Sendable {
        var centers=Array(repeating:Region(),count:26)
        // One count per direction on each physical key. This is a
        // replacement *of* one tap, not a pair of consecutive letters.
        private var edges=Data(repeating:0,count:26*9)
        var valid:Bool {
            centers.count==26 && centers.allSatisfy(\.valid) &&
            edges.count==26*9 && edges.allSatisfy{$0<=8}
        }
        private func edge(_ from:UInt8,_ to:UInt8)->Int? {
            guard let a=PhoneQWERTY.centers[from],let b=PhoneQWERTY.centers[to],
                  from != to,abs(a.x-b.x)<=1,abs(a.y-b.y)<=1 else {return nil}
            return Int(from-97)*9 + (a.x==b.x ? 1:(b.x>a.x ? 2:0)) + 3*Int(1+b.y-a.y)
        }
        func support(_ from:UInt8,_ to:UInt8)->Int {
            guard let ix=edge(from,to) else {return 0}
            return Int(edges[ix])
        }
        mutating func vote(_ from:UInt8,_ to:UInt8,corrected:Bool) {
            guard let ix=edge(from,to) else {return}
            edges[ix]=UInt8(max(0,min(8,Int(edges[ix])+(corrected ? 1:-1))))
        }
    }
    var keys:Keys?
    struct Correction:Codable,Equatable,Sendable {
        let source,choice:UInt64
        let votes,day:Int
    }
    var corrections:[Correction]?
    var valid:Bool {
        guard cells.count==6 && cells.allSatisfy(\.valid) && keys?.valid != false else{return false}
        guard let corrections else{return true}
        return corrections.count<=8 && corrections.allSatisfy{(1...5).contains($0.votes) && (0...1_000_000).contains($0.day)}
    }
    var count:Int {cells.reduce(0){$0+$1.count}}
}

/// Per-composer, short-lived bias estimate. Switch quickly on a sustained
/// shift and blend out the older user's baseline instead of requiring a
/// left/right keyboard toggle. A single uncertain tap never moves a key.
@MainActor final class AdaptiveTouch {
    private struct Side {
        var avg=CGPoint.zero
        var n=0
        mutating func push(_ dx:Double,_ dy:Double) {
            n=min(12,n+1)
            let w=1/Double(n)
            avg.x += (dx-avg.x)*w
            avg.y += (dy-avg.y)*w
        }
    }
    private struct Landing {
        let key:UInt8
        let prefix:Int
        let dx,dy:Double
        var redirected=false
        var supported:UInt8?
    }
    private struct Replacement {
        let raw:Landing
        let correct:UInt8
        let position:Int
    }
    private var sides=[Side(),Side()]
    private var until:Double=0
    // Evidence that the user *manually* retyped an adjacent letter.
    // Only in RAM, only for a repeated boundary slip after the same
    // prefix. The process-randomized token is discarded on session reset.
    private var retries=[Int:Int]()
    private var pending:(press:Landing,index:Int,time:Double)?
    private var fixes=[Replacement]()
    private var taps=[Int:Landing]()
    private var blocked=Set<Int>()
    private var baseline=ReachProfile()
    private var undo:(sides:[Side],profile:ReachProfile,retries:[Int:Int],time:Double)?
    private(set) var redirected=false
    // Retain the six-zone estimate as an independent hypothesis when
    // a newer per-key estimate disagrees. It has no lifetime beyond the tap.
    private(set) var zoneEstimate:(Double,Double)?
    private(set) var learnedNeighbor:UInt8?
    func reset(_ profile:ReachProfile?) {
        if let profile,profile.valid {baseline=profile} else {baseline=ReachProfile()}
        sides=[Side(),Side()]
        retries.removeAll()
        until=0
        undo=nil
        endComposition()
    }
    func endComposition(){
        pending=nil;fixes.removeAll(keepingCapacity:true)
        taps.removeAll(keepingCapacity:true)
        blocked.removeAll(keepingCapacity:true)
        redirected=false
        zoneEstimate=nil
        learnedNeighbor=nil
    }
    func leaveDocument() {
        endComposition()
        retries.removeAll(keepingCapacity:true)
        undo=nil
    }
    private func zone(_ key:UInt8)->Int {
        guard let p=PhoneQWERTY.centers[key] else{return 0}
        return (p.x<5 ? 0:3)+Int(p.y)
    }
    private func pair(_ a:Landing,_ b:UInt8)->Int {
        var tag=Hasher()
        tag.combine(a.prefix);tag.combine(a.key);tag.combine(b)
        return tag.finalize()
    }
    private func nearest(_ key:UInt8,dx:Double,dy:Double)->UInt8? {
        guard abs(dx)>0.35 || abs(dy)>0.36 else{return nil}
        return PhoneLanding.alternatives(for:key,index:0,dx:dx,dy:dy)
            .min(by:{$0.margin<$1.margin}).flatMap{$0.margin<=155 ? $0.alternative:nil}
    }
    func erased(index:Int,now:Double=ProcessInfo.processInfo.systemUptime) {
        defer {
            taps=taps.filter{$0.key<index}
            fixes.removeAll{$0.position>=index}
        }
        pending=nil
        guard let old=taps[index] else{return}
        if old.redirected {
            if let to=nearest(old.key,dx:old.dx,dy:old.dy) {retries.removeValue(forKey:pair(old,to))}
            blocked.insert(index)
        }else{
            pending=(old,index,now)
        }
    }
    func tap(_ key:UInt8,index:Int,prefix:Int,dx:Double,dy:Double,manual:ThumbOffsets?,
             now:Double=ProcessInfo.processInfo.systemUptime)->(letter:UInt8,x:Double,y:Double) {
        redirected=false
        zoneEstimate=nil
        learnedNeighbor=nil
        guard dx.isFinite,dy.isFinite,(0..<64).contains(index),let center=PhoneQWERTY.centers[key] else {return(key,0,0)}
        if now>until {
            sides=[Side(),Side()]
            retries.removeAll()
            pending=nil
            fixes.removeAll(keepingCapacity:true)
            taps.removeAll(keepingCapacity:true)
            undo=nil
        }
        until=now+22
        let region=zone(key),side=sides[region/3],learned=baseline.cells[region]
        var raw=Landing(key:key,prefix:prefix,dx:dx,dy:dy)
        if let p=pending, p.index==index,p.press.prefix==prefix, (0...1.25).contains(now-p.time),
           p.press.key != key,nearest(p.press.key,dx:p.press.dx,dy:p.press.dy)==key {
            fixes.append(Replacement(raw:p.press,correct:key,position:index))
        }
        pending=nil
        // A repeated delete + precise replacement may override only a small
        // boundary sliver. A contrary re-edit cancels it immediately.
        if !blocked.contains(index),let other=nearest(key,dx:dx,dy:dy),
           retries[pair(raw,other),default:0]>=2,let dest=PhoneQWERTY.centers[other],
           max(abs(dx),abs(dy))>=0.415,
           abs(center.x+dx-dest.x)<=0.62,abs(center.y+dy-dest.y)<=0.62 {
            raw.redirected=true
            taps[index]=raw
            redirected=true
            return(other,0,0)
        }
        taps[index]=raw
        // A hit close to the key center needs no neighbour interpretation.
        // Still use it as evidence once the user confirms the word.
        guard max(abs(dx),abs(dy))>0.17 else {return(key,dx,dy)}
        var mx=0.0,my=0.0
        if let manual {
            let corrected=manual.corrected(String(UnicodeScalar(key)),dx:dx,dy:dy)
            mx=dx-corrected.0;my=dy-corrected.1
        }
        let fine=baseline.keys?.centers[Int(key-97)]
        func shift(_ reference:Double,_ slow:Double,_ fast:Double,_ local:Double,_ limit:Double)->(Double,Double) {
            let historic=learned.count>=12 ? slow:0
            let prior=reference != 0 ? reference:historic
            let weight=side.n<5 ? 0:min(0.84,Double(side.n)/14)
            var offset=prior*(1-weight)+fast*weight
            func clipped(_ x:Double)->Double {min(limit,max(-limit,abs(x)<0.038 ? 0:x))}
            let common=clipped(offset)
            // Shrink noisy single-letter estimates back toward the six
            // zones. A recent grip change outranks an older hand position.
            if let fine,fine.count>=6 {
                let influence=min(0.78,Double(fine.count-5)/24)
                let conflict=side.n>=6 && abs(fast)>0.085 && local*fast<0
                if !conflict {
                    let centered=local-(learned.count>=12 ? slow:0)
                    offset+=max(-0.16,min(0.16,centered))*influence
                }
            }
            return (clipped(offset),common)
        }
        let sx=shift(mx,learned.x,side.avg.x,fine?.x ?? 0,0.195)
        let sy=shift(my,learned.y,side.avg.y,fine?.y ?? 0,0.155)
        var x=dx-sx.0, y=dy-sy.0
        if !blocked.contains(index),let keys=baseline.keys,
           let candidate=PhoneLanding.alternatives(for:key,index:index,dx:dx,dy:dy).min(by:{$0.margin<$1.margin}),
           candidate.margin<=205,let next=PhoneQWERTY.centers[candidate.alternative] {
            let votes=keys.support(key,candidate.alternative)
            if votes>=3 {
                // A durable correction is a soft hint, not permission to
                // remap the letter. Only the narrow session rule above can
                // redirect an identical, repeated prefix.
                let boost=min(0.21,0.09+Double(votes-3)*0.03)
                x+=(next.x-center.x)*boost
                y+=(next.y-center.y)*boost
                learnedNeighbor=candidate.alternative
                taps[index]?.supported=candidate.alternative
            }
        }
        if x != dx-sx.1 || y != dy-sy.1 {zoneEstimate=(dx-sx.1,dy-sy.1)}
        return(key,x,y)
    }

    func confirm(_ selected:String,using profile:PhoneLearning,inferred:Bool=false,
                 chosen:PhoneSpellingHint?=nil,declined:Bool=false,
                 now:Double=ProcessInfo.processInfo.systemUptime) {
        defer {endComposition()}
        let keys=Array(selected.utf8)
        guard profile.allowsTouchLearning,(1...64).contains(keys.count),
              keys.allSatisfy({(97...122).contains($0)}),
              !taps.isEmpty || chosen != nil || declined else{return}
        undo=(sides,baseline,retries,now)
        if let chosen,!inferred {
            profile.recordRepair(chosen,in:&baseline)
        } else if declined && !inferred {
            profile.forgetRepair(selected,in:&baseline)
        }
        // A gap or transposition cannot supply reliable key-to-touch
        // alignment. Keep only the deliberate selection in such cases.
        if let chosen, chosen.source.count != selected.count ||
            zip(chosen.source.utf8,selected.utf8).filter({$0 != $1}).count>1 {
            profile.keepReach(baseline)
            return
        }
        guard taps.keys.allSatisfy({$0<keys.count}) else{return}
        var local=baseline.keys ?? ReachProfile.Keys()
        for fix in fixes where keys.indices.contains(fix.position) && keys[fix.position]==fix.correct {
            let id=pair(fix.raw,fix.correct)
            if retries.count>=64 && retries[id]==nil {retries.removeAll(keepingCapacity:true)}
            retries[id]=min(3,retries[id,default:0]+1)
            if let a=PhoneQWERTY.centers[fix.raw.key],let b=PhoneQWERTY.centers[fix.correct] {
                let region=zone(fix.correct)
                baseline.cells[region].push(a.x+fix.raw.dx-b.x,a.y+fix.raw.dy-b.y)
                local.vote(fix.raw.key,fix.correct,corrected:true)
            }
        }
        for i in keys.indices {
            guard let tap=taps[i],!tap.redirected,let from=PhoneQWERTY.centers[tap.key],
                  let target=PhoneQWERTY.centers[keys[i]] else{continue}
            // Do not teach our guesses back to ourselves. An inferred
            // letter, in particular a swapped pair, has no trusted label.
            if inferred && tap.key != keys[i] {continue}
            let dx=from.x+tap.dx-target.x,dy=from.y+tap.dy-target.y
            guard abs(dx)<=0.7,abs(dy)<=0.7 else {continue}
            let region=zone(keys[i])
            sides[region/3].push(dx,dy)
            baseline.cells[region].push(dx,dy)
            local.centers[Int(keys[i]-97)].push(dx,dy)
            if !inferred, tap.key != keys[i] {
                local.vote(tap.key,keys[i],corrected:true)
            } else if !inferred, let adjacent=tap.supported ?? nearest(tap.key,dx:tap.dx,dy:tap.dy) {
                local.vote(tap.key,adjacent,corrected:false)
            }
        }
        baseline.keys=local
        profile.keepReach(baseline)
    }
    func cancelLast(_ learning:PhoneLearning?,now:Double=ProcessInfo.processInfo.systemUptime){
        defer {undo=nil}
        guard let old=undo,now-old.time<1.5 else{return}
        sides=old.sides;baseline=old.profile;retries=old.retries
        learning?.keepReach(baseline,force:true)
    }
}
#endif
