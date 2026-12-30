#if os(iOS) && SUIYI_RIME
import Foundation

/// A missed h can leave a valid s-, c- or z- syllable. Keep the literal
/// reading unless both spelling indexes independently prefer one insertion
/// and the full phrase is a better match in the community language model.
@MainActor
enum SpellingAgreement {
    static func supportsMissingH(_ raw:String, replacement:String, original:String, proposed:String) -> Bool {
        guard original.count >= 5, proposed.count == original.count,
              zip(original,proposed).filter({$0 != $1}).count == 1,
              replacement.utf8.count == raw.utf8.count + 1 else { return false }
        let a=Array(raw.utf8), b=Array(replacement.utf8)
        let gap=zip(a,b).prefix(while:{$0==$1}).count
        guard gap>0, gap<a.count, b[gap]==104, [115,99,122].contains(a[gap-1]),
              a[gap...].elementsEqual(b[(gap+1)...]) else {return false}
        for conversational in [false,true] {
            guard let best=Pinyin.nearestReadings(raw,conversational:conversational).first,
                  best.kind==1, best.code==replacement else {return false}
            let before=Pinyin.spellingCost(raw,conversational:conversational)
            let after=Pinyin.spellingCost(replacement,conversational:conversational)
            guard before<1_000_000, before-after>=750 else {return false}
        }
        return true
    }
}
#endif
