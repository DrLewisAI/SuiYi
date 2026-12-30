import Foundation
#if os(macOS)
import AppKit
#endif

extension LexiconImport {
    /// A deliberate, one-time preview. No background dictionary polling.
    static func replacements(_ entries:[(String,String)]) throws -> Self {
        guard !entries.isEmpty,entries.count<=50_000 else {throw Problem.empty}
        var pairs=Set<String>(),safe=[SeedWord]()
        for (trigger,phrase) in entries {
            let word=phrase.trimmingCharacters(in:.whitespaces)
            let spelling=trigger.lowercased()
            let term=SeedWord(spelling:spelling,word:word,count:1)
            guard term.valid,spelling.utf8.count>=2,pairs.insert(spelling+"|"+word).inserted else {continue}
            safe.append(term)
        }
        guard !safe.isEmpty else {throw Problem.empty}
        safe.sort{$0.spelling==$1.spelling ? $0.word<$1.word:$0.spelling<$1.spelling}
        return Self(format:"Apple 中文文字替换",records:entries.count,skipped:entries.count-safe.count,
                    merged:0,trimmed:max(0,safe.count-StarterProfile.limit),
                    words:Array(safe.prefix(StarterProfile.limit)),topics:inferredTopics(safe))
    }
    static func apple(_ data:Data)throws -> Self {
        guard data.count<=8*1024*1024,
              let rows=try PropertyListSerialization.propertyList(from:data,format:nil) as? [[String:Any]] else {throw Problem.invalid}
        return try replacements(rows.compactMap{r in
            guard let a=r["shortcut"] as? String,let b=r["phrase"] as? String else{return nil}
            return (a,b)
        })
    }
    #if os(macOS)
    @MainActor static func selectedSystemPhrases() throws ->Self {
        let pairs=NSSpellChecker.shared.userReplacementsDictionary.map {($0.key,$0.value)}
        return try replacements(pairs)
    }
    #endif
}
