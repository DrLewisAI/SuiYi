import Foundation

/// A decision about one composed message. No text is retained here.
/// A candidate can be previewed on this device but never costs a cloud request.
/// A space that selects a syllable is distinct from a space that confirms a draft.
struct TranslationCadence {
    private(set) var automaticStarts = 0
    private var lastChoice:TimeInterval?
    private var continuationDelay=0

    /// Learn only the gap between selecting one word and starting the next
    /// spelling, not the time spent composing that spelling. Local to this draft.
    mutating func observed(provisional:Bool,now:TimeInterval) {
        if provisional {
            if let lastChoice {
                let gap=now-lastChoice
                if (0...1.6).contains(gap) {
                    continuationDelay=min(1450,max(continuationDelay/2,Int(gap*1000)+140))
                }
            }
            lastChoice=nil
        } else {lastChoice=now}
    }

    mutating func startedAutomatically() { automaticStarts = min(2, automaticStarts + 1) }

    enum Plan: Equatable {
        case previewOnly
        case send(after:Int)

        var delay:Int? {
            if case .send(let ms) = self { return ms }
            return nil
        }
    }

    func plan(for job:Job, provisional:Bool, deliberate:Bool, deleting:Bool) -> Plan {
        if job.engine == .apple {
            return .send(after:deliberate ? 0 : (provisional ? 600:160))
        }
        if provisional {return .previewOnly}
        if deliberate {return .send(after:0)}
        guard automaticStarts < 2 else {return .previewOnly}
        let line=job.draft.trimmingCharacters(in:.whitespacesAndNewlines)
        if deleting {return .send(after:automaticStarts>0 ? 1550:950)}
        if let c=line.last, "。！？?!…‼⁉".contains(c) {
            return .send(after:automaticStarts>0 ? 320:160)
        }
        if let c=line.last, "，,、：:；;（(【[「《".contains(c) ||
            ["但是","因为","如果","所以","想要","还是","一个","这个","那个","关于","我觉得","然后","帮我","可以"].contains(where:line.hasSuffix) {
            return .send(after:automaticStarts>0 ? 1850:1250)
        }
        // On a later edit the first automatic preview is already paid for.
        // Allow one slower refresh, after which only an explicit action can send.
        if automaticStarts>0 {return .send(after:1450)}
        if line.count<=3 {return .send(after:960)}
        return .send(after:max(540,continuationDelay))
    }
}
