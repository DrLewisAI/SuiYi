import Foundation

struct Candidate: Equatable, Hashable {
    let text: String
    /// Number of ASCII keystrokes consumed. A prefix choice preserves the suffix.
    let consumed: Int
    /// Non-nil for Rime candidates. Rime itself tracks partial selections.
    var engineIndex: Int? = nil
    #if os(macOS) || os(iOS)
    /// An exact match from the personal dictionary or the learning profile.
    var personalWord = false
    var workspaceWord = false
    var quickID:UUID?
    var emojiChoice=false
    var composedPhrase = false
    var correctedSpelling:String?
    var commitsWhole: Bool { personalWord || workspaceWord || composedPhrase }
    #endif
}

/// Memory-map the read-only file. Only decode the handful of buckets touched by this syllable.
struct Pinyin {
    #if os(iOS)
    static let keyboardResources: URL = {
        let bundle=Bundle.main.bundleURL
        return bundle.pathExtension == "appex" ? bundle :
            bundle.appendingPathComponent("PlugIns/SuiYiKeyboard.appex",isDirectory:true)
    }()
    static let dictionaryURL = keyboardResources.appendingPathComponent("Pinyin.bin")
    static let shared = Pinyin(url: dictionaryURL)
    #else
    static let shared = Pinyin(url: Bundle.main.url(forResource: "Pinyin", withExtension: "bin"))
    #endif
    private let data: Data
    private let count: Int
    var available: Bool { count > 0 }

    init(url: URL?) {
        let source = url.flatMap { try? Data(contentsOf: $0, options: .alwaysMapped) } ?? Data()
        let groups = source.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) -> Int in
            guard bytes.count >= 12, bytes.prefix(4).elementsEqual("SYP1".utf8) else { return 0 }
            let n = Int(bytes.load(fromByteOffset: 4, as: UInt32.self))
            guard n <= (bytes.count - 12) / 4,
                  Int(bytes.load(fromByteOffset: 8 + n * 4, as: UInt32.self)) == bytes.count else { return 0 }
            return n
        }
        data = source
        count = groups
    }

    private struct Match {
        let text: String
        let cost: Int
    }

    private func lookup(_ key: ArraySlice<UInt8>, limit: Int = 1) -> [Match] {
        data.withUnsafeBytes { (b: UnsafeRawBufferPointer) -> [Match] in
            func offset(_ i: Int) -> Int {
                Int(b.load(fromByteOffset: 8 + i * 4, as: UInt32.self))
            }
            var lo = 0, hi = count
            while lo < hi {
                let mid = (lo + hi) / 2
                let start = offset(mid), end = offset(mid + 1)
                guard start < end, end <= b.count else { return [] }
                var pos = start + 1 + Int(b[start])
                guard pos <= end else { return [] }
                let other = b[(start + 1)..<pos]
                if other.lexicographicallyPrecedes(key) { lo = mid + 1; continue }
                if !key.elementsEqual(other) { hi = mid; continue }
                var result = [Match]()
                while pos + 3 <= end && result.count < limit {
                    let cost = Int(b.loadUnaligned(fromByteOffset: pos, as: UInt16.self))
                    let next = pos + 3 + Int(b[pos + 2])
                    guard next <= end else { break }
                    result.append(Match(text: String(decoding: b[(pos + 3)..<next], as: UTF8.self), cost: cost))
                    pos = next
                }
                return result
            }
            return []
        }
    }

    private struct Route {
        let text: String
        let cost: Int
    }

    /// Keep several paths so that an ambiguous syllable in the middle of a sentence
    /// can be corrected without typing the sentence again.
    private static func offer(_ next: Route, into routes: inout [Route], limit: Int = 5) {
        if routes.count == limit && routes.last!.cost <= next.cost { return }
        if let i = routes.firstIndex(where: { $0.text == next.text }) {
            if routes[i].cost <= next.cost { return }
            routes.remove(at: i)
        }
        routes.insert(next, at: routes.firstIndex { $0.cost > next.cost } ?? routes.endIndex)
        if routes.count > limit { routes.removeLast() }
    }

    /// A clock time after a time of day, a destination following a movement
    /// verb and a sentence-final particle have different everyday readings.
    private static func contextualCost(_ word: Match, after left: String, final: Bool) -> Int {
        guard let last = left.last else { return word.cost }
        var result = word.cost
        if word.text == "九点" && ("上午早晚天夜到在约".contains(last) || left.hasSuffix("凌晨")) {
            result -= 470
        }
        if word.text == "西安" && "去到从在回往住离".contains(last) { result -= 325 }
        if final, word.text == "吧" || word.text == "吗" || word.text == "呢" { result -= 95 }
        return result
    }

    func candidates(_ input: String) -> [Candidate] {
        let keys = Array(input.utf8)
        guard !keys.isEmpty, keys.count <= 64, available else { return [] }
        let n = keys.count
        var routes = [[Route]](repeating: [], count: n + 1)
        routes[0] = [Route(text: "", cost: 0)]
        var prefixes: [[Candidate]] = []
        var direct: [Match] = []
        for i in 0..<n where !routes[i].isEmpty {
            if keys[i] == 39 {
                if i > 0 && keys[i-1] != 39 {
                    for path in routes[i] { Self.offer(path, into: &routes[i+1]) }
                }
                continue
            }
            for end in (i + 1)...min(n, i + 44) {
                if keys[end - 1] == 39 { continue }
                let matches = lookup(keys[i..<end], limit: i == 0 ? 180 : 4)
                guard !matches.isEmpty else { continue }
                if i == 0 {
                    prefixes.append(matches.map { Candidate(text: $0.text, consumed: end) })
                    if end == n { direct = matches }
                }
                let left = routes[i]
                for path in left {
                    for word in matches.prefix(4) {
                        let cost = path.cost + Self.contextualCost(word, after: path.text, final: end == n)
                        if routes[end].count == 5 && cost >= routes[end].last!.cost { continue }
                        Self.offer(Route(text: path.text + word.text, cost: cost), into: &routes[end])
                    }
                }
            }
        }
        let exact = routes[n]
        var predictions: [Route] = []
        let shortCode = [UInt8(64)] + keys
        let shortcuts = n > 1 && n <= 16 ? lookup(shortCode[...], limit: 32) : []
        if direct.isEmpty || n <= 4 {
            for i in max(0,n-11)..<n {
                guard let left = routes[i].first else { continue }
                let key = [UInt8(126)] + keys[i...]
                for word in lookup(key[...], limit: i == 0 ? 9 : 3) {
                    let penalty = 155 + max(word.text.count - 2, 0) * 85
                    Self.offer(Route(text: left.text + word.text, cost: left.cost + word.cost + penalty),
                               into: &predictions, limit: 10)
                }
                if i > 0 && n - i > 1 && exact.isEmpty {
                    let tail = [UInt8(64)] + keys[i...]
                    for word in lookup(tail[...], limit: 3) {
                        Self.offer(Route(text: left.text + word.text, cost: left.cost + word.cost + 160),
                                   into: &predictions, limit: 10)
                    }
                }
            }
        }

        var seen = Set<String>()
        var result: [Candidate] = []
        func append(_ text: String, _ consumed: Int) {
            if !text.isEmpty && seen.insert(text).inserted {
                result.append(Candidate(text: text, consumed: consumed))
            }
        }
        func appendPrefix(_ item: Candidate) { append(item.text, item.consumed) }
        let digraph = input == "zh" || input == "ch" || input == "sh"
        if let first = exact.first {
            append(first.text, n)
        } else if digraph, let first = predictions.first {
            append(first.text, n)
        }
        if direct.isEmpty && exact.isEmpty {
            for word in shortcuts.prefix(3) { append(word.text, n) }
            for word in predictions.prefix(4) { append(word.text, n) }
        }
        if !direct.isEmpty {
            for word in direct.prefix(5) { append(word.text, n) }
        } else if let top = exact.first {
            for choice in exact.dropFirst().prefix(2) where choice.cost - top.cost <= 95 {
                append(choice.text, n)
            }
        }
        // Always make the longest selectable word prefix and a single character
        // accessible, even when the best result covers an entire sentence.
        for group in prefixes.reversed() {
            if let item = group.first { appendPrefix(item) }
        }
        if let top = exact.first {
            for choice in exact where choice.cost - top.cost < 475 { append(choice.text, n) }
        }
        for word in shortcuts.prefix(8) { append(word.text, n) }
        if direct.isEmpty || n <= 4 {
            for word in predictions.prefix(9) { append(word.text, n) }
        }
        for group in prefixes.reversed() { group.prefix(6).forEach(appendPrefix) }
        for group in prefixes.reversed() { group.dropFirst(6).forEach(appendPrefix) }
        for word in shortcuts.dropFirst(8) { append(word.text, n) }
        return result
    }
}

#if os(iOS) || (os(macOS) && SUIYI_RIME)
/// A correction has its own action, never an engine index. Rime and the
/// translation preview continue to see the literal keys until it is chosen.
struct PhoneSpellingHint: Equatable {
    let source: String
    let spelling: String
    let word: String
    var confident = false
    var strongEvidence = false
    var compactSpelling:String {
        guard spelling.utf8.count>13 else {return spelling}
        let edit=zip(source.utf8,spelling.utf8).prefix(while:{$0==$1}).count
        let start=min(max(edit-4,0),max(0,spelling.count-11))
        return (start>0 ? "…":"")+String(spelling.dropFirst(start).prefix(11))+(start+11<spelling.count ? "…":"")
    }
}

extension Pinyin {
    private static let segments: Data = {
        #if os(iOS)
        let url=keyboardResources.appendingPathComponent("PhoneSegments.bin")
        #else
        guard let url=Bundle.main.url(forResource:"PhoneSegments",withExtension:"bin") else {return Data()}
        #endif
        return (try? Data(contentsOf:url,options:.alwaysMapped)) ?? Data()
    }()

    // Second, much smaller prior for everyday speech. No examples from the
    // host editor are required. Missing data falls back to the base model.
    static let dialogue:Data = {
        #if os(iOS)
        let file=keyboardResources.appendingPathComponent("PhoneFlow.bin")
        return (try? Data(contentsOf:file,options:.alwaysMapped)) ?? Data()
        #else
        return Data()
        #endif
    }()

    static func spatialReading(_ raw:String, contacts:[PhoneLanding], allowingGap:Bool=false,
                               conversational:Bool=false) -> (code:String, strong:Bool)? {
        guard !contacts.isEmpty, raw.utf8.count<=64 else {return nil}
        var taps=[UInt8]()
        taps.reserveCapacity(contacts.count*3)
        for p in contacts {
            guard (0..<raw.utf8.count).contains(p.index) else {return nil}
            taps.append(UInt8(p.index))
            taps.append(p.alternative)
            taps.append(UInt8(clamping:max(1,p.margin/2)))
        }
        var path=[CChar](repeating:0,count:65)
        let result = (conversational ? dialogue:segments).withUnsafeBytes { bytes -> Int32 in
            guard let data=bytes.bindMemory(to:UInt8.self).baseAddress else {return 0}
            return allowingGap ? SYPhoneMixed(data,bytes.count,raw,taps,taps.count,&path,65)
                               : SYPhoneSpatial(data,bytes.count,raw,taps,taps.count,&path,65)
        }
        guard result>0 else{return nil}
        return (String(cString:path),result==2)
    }

    struct Neighbour {
        let code:String
        let cost:Int
        let kind:Int
    }
    static func nearestReadings(_ raw:String,conversational:Bool=false)->[Neighbour] {
        guard (5...64).contains(raw.utf8.count) else{return []}
        var output=[CChar](repeating:0,count:260)
        var scores=[Int32](repeating:0,count:4)
        let n=(conversational ? dialogue:segments).withUnsafeBytes{buf -> Int32 in
            guard let data=buf.bindMemory(to:UInt8.self).baseAddress else{return 0}
            return SYPhoneRepairs(data,buf.count,raw,&output,260,&scores,4)
        }
        return output.withUnsafeBufferPointer{p in
            (0..<Int(n)).map {i in
                Neighbour(code:String(cString:p.baseAddress!.advanced(by:i*65)),cost:Int(scores[i])>>3,kind:Int(scores[i])&7)
            }
        }
    }
    static func hasWholeWords(_ raw:String) -> Bool {
        segments.withUnsafeBytes { bytes in
            guard let data=bytes.bindMemory(to:UInt8.self).baseAddress else { return false }
            return SYPhoneWholeWords(data,bytes.count,raw) != 0
        }
    }
    static func spellingCost(_ word: String,conversational:Bool=false) -> Int {
        (conversational ? dialogue:segments).withUnsafeBytes { bytes in
            guard let data=bytes.bindMemory(to:UInt8.self).baseAddress else { return 1_000_000 }
            return Int(SYPhoneExactCost(data,bytes.count,word))
        }
    }

    func hasAbbreviation(_ code:String) -> Bool {
        !lookup(([64]+code.utf8)[...]).isEmpty
    }
    /// Preserve an independently common character or a recognised word
    /// containing it. Don't mistake an obscure homophone for a familiar phrase.
    func supports(_ source:String, over alternative:String, pieces:[Substring]) -> Bool {
        let prefix=zip(source,alternative).prefix(while:{$0==$1}).count
        guard pieces.indices.contains(prefix) else {return false}
        let letters=Array(source)
        guard letters.count==pieces.count else {return false}
        let options=lookup(Array(pieces[prefix].utf8)[...],limit:3)
        if options.contains(where:{$0.text==String(letters[prefix]) && $0.cost<=880}) {return true}
        for i in [prefix-1,prefix] where i>=0 && i+1<pieces.count {
            let key=Array((pieces[i]+pieces[i+1]).utf8)
            if let term=lookup(key[...]).first, term.cost<=920,
               term.text==String(letters[i...i+1]) {return true}
        }
        return false
    }
    func invitationEnding(_ raw:String, preview:String) -> Bool {
        let bytes=Array(raw.utf8)
        guard bytes.count>=5 else {return false}
        for n in 5...min(15,bytes.count) {
            guard let term=lookup(bytes.suffix(n)).first, term.text.count>=3,
                  term.cost<1200, term.text.hasSuffix("吧") else {continue}
            if preview.dropLast().hasSuffix(term.text.dropLast()) {return true}
        }
        return false
    }
    func action(_ reading:String) -> String? {
        let options=lookup(Array(reading.utf8)[...],limit:2)
        guard let best=options.first, best.cost<=520, best.text.count>=3,
              best.text.hasSuffix("一下"), options.count==1 || options[1].cost-best.cost>150 else {return nil}
        return best.text
    }
    func wordCost(_ code: String) -> Int? {
        lookup(Array(code.utf8)[...]).first?.cost
    }
    func familiarPhrase(_ code:String,exact text:String)->Bool {
        guard text.count>=3,let term=lookup(Array(code.utf8)[...]).first else {return false}
        return term.cost<=800 && term.text==text
    }

    /// One compact trie serves both single words and longer phrases. Verify
    /// the result against the signed read-only dictionary before displaying it.
    private func correctionPath(_ raw:String, sentence:Bool) -> (parts:[Substring],strong:Bool)? {
        guard !Self.segments.isEmpty else { return nil }
        var path = [CChar](repeating:0,count:160)
        let result = Self.segments.withUnsafeBytes { bytes -> Int32 in
            guard let ptr = bytes.bindMemory(to:UInt8.self).baseAddress else { return 0 }
            return sentence ? SYPhoneSegments(ptr,bytes.count,raw,&path,160)
                            : SYPhoneWord(ptr,bytes.count,raw,&path,160)
        }
        guard result > 0 else { return nil }
        return (String(cString:path).split(separator:" "),result==2)
    }

    func sentenceCorrection(_ raw:String, excluding:[Candidate]) -> PhoneSpellingHint? {
        guard (7...64).contains(raw.utf8.count), available,
              raw.utf8.allSatisfy({ (97...122).contains($0) }) else { return nil }
        let keys = Array(raw.utf8)
        guard lookup(keys[...]).isEmpty, lookup(([64]+keys)[...]).isEmpty,
              let path = correctionPath(raw,sentence:true),path.parts.count >= 2 else { return nil }
        var phrase = ""
        for (position,part) in path.parts.enumerated() {
            let options = lookup(Array(part.utf8)[...],limit:4)
            let final = position == path.parts.count-1
            guard let chosen = options.min(by:{
                Self.contextualCost($0,after:phrase,final:final) < Self.contextualCost($1,after:phrase,final:final)
            }) else { return nil }
            phrase += chosen.text
        }
        guard !phrase.isEmpty, excluding.first?.text != phrase else { return nil }
        return .init(source:raw,spelling:path.parts.joined(),word:phrase,confident:path.strong)
    }

    func correction(_ source:String, excluding:[Candidate]) -> PhoneSpellingHint? {
        guard available, (4...24).contains(source.utf8.count),
              source.utf8.allSatisfy({ (97...122).contains($0) }) else { return nil }
        let keys=Array(source.utf8)
        let exact = lookup(keys[...]).first
        guard (exact?.cost ?? .max)>880, lookup(([64]+keys)[...]).isEmpty,
              (lookup(([126]+keys)[...]).first?.cost ?? .max)>800,
              let path = correctionPath(source,sentence:false),
              let code=path.parts.first,
              let hit=lookup(Array(code.utf8)[...]).first, hit.text.count >= 2,
              hit.cost+160 < (exact?.cost ?? Int.max), hit.text != excluding.first?.text else { return nil }
        let strong = exact == nil && path.strong
        if !strong && excluding.prefix(3).contains(where:{ $0.text == hit.text }) { return nil }
        return PhoneSpellingHint(source:source,spelling:String(code),word:hit.text,confident:strong)
    }

    /// The preceding confirmation can disambiguate another full reading,
    /// e.g. 输入 + fa. Return only a suffix whose own pronunciation is
    /// exact. The caller may move an existing engine candidate, never turn
    /// a partial reading or arbitrary string into a complete commit.
    func contextSuffix(after word:String, left:String, spelling:String) -> (text:String, lead:Bool)? {
        guard available, (1...5).contains(word.count),
              (2...15).contains(left.utf8.count),(2...9).contains(spelling.utf8.count),
              (left+spelling).utf8.allSatisfy({(97...122).contains($0)}) else {return nil}
        let combined=lookup(Array((left+spelling).utf8)[...],limit:5).filter {
            $0.cost<=880 && $0.text.count>word.count && $0.text.hasPrefix(word)
        }
        guard let best=combined.first else {return nil}
        let suffix=String(best.text.dropFirst(word.count))
        let alone=lookup(Array(spelling.utf8)[...],limit:80)
        guard alone.contains(where:{$0.text==suffix}) else {return nil}
        let separate=(wordCost(left) ?? 460)+(alone.first?.cost ?? 400)
        let distinct=combined.count==1 || combined[1].cost-best.cost>65
        return (suffix, distinct && best.cost+135 < separate && best.cost<=795)
    }

    /// Short conversational continuations complement the lexicon's literal
    /// prefixes. The keys are fixed word classes, never a history of the host.
    private static let links: [String:[String]] = {
        let families: [([String],[String])] = [
            (["我","你","他","她"], ["们","觉得","在","想","也"]),
            (["我们","你们","他们","大家"], ["一起","今天","明天","可以","都"]),
            (["今天","明天","后天","周六","周日"], ["早上","下午","晚上","见","有空吗"]),
            (["早上","上午","中午","下午","晚上"], ["好","见","几点","有空吗","一起"]),
            (["今晚","明晚","周末","下班"], ["有空吗","一起","见","去哪","吃什么"]),
            (["一会儿","一会","等会","待会","回头","晚点"], ["见","再说","联系","给你","聊"]),
            (["你好","您好"], ["吗","呀","请问","啊"]),
            (["谢谢","感谢"], ["你","大家","您","支持","啦"]),
            (["辛苦","麻烦"], ["了","你了","大家了","啦"]),
            (["工作","考试","面试","比赛","出差"], ["顺利","怎么样","时间","安排","结束了"]),
            (["有没有","没有","有"], ["问题","时间","关系","空","办法"]),
            (["有空","可以","方便"], ["吗","了","的话","再说"]),
            (["吃饭","回家"], ["了","了吗","吧","吗","再说"]),
            (["到了"], ["吗","没","就好","再说"]),
            (["几点","什么时候"], ["开始","到","出发","见面","下班"]),
            (["等"], ["一下","一会儿","我","你"]),
            (["看","试","问","想"], ["一下","过了","了","过吗"]),
            (["先","一起"], ["去","吃饭","回家","看看","聊聊"]),
            (["想去"], ["哪里","看看","吃饭","吗"]),
            (["好"], ["的","呀","谢谢","了","吧"]),
            (["好的"], ["谢谢","呀","没问题"]),
            (["收到"], ["了","谢谢","啦"]),
            (["在"], ["路上","家","吗","开会","忙"]),
            (["正在"], ["开会","忙","路上","处理"]),
            (["怎么"], ["了","回事","办","样"]),
            (["为什么"], ["呢","会","要","不"]),
            (["吃","喝"], ["吧","什么","点","了吗"]),
            (["手机","电脑"], ["上","里","键盘","输入法"]),
            (["输入"], ["法","框","文字"]),
            (["拼音"], ["输入法","键盘","怎么写"]),
        ]
        var result:[String:[String]] = [:]
        for (keys,values) in families { for key in keys { result[key] = values } }
        return result
    }()

    /// Use the two most recent confirmed fragments. Never request host
    /// document context. A single, longer conversion may contain both.
    static func inContext(_ word:String, after previous:String?) -> [String] {
        let tail = (previous ?? "") + word
        func ends(_ values:String...) -> Bool { values.contains(where:tail.hasSuffix) }
        if ends("几点","什么时候") {
            if tail.contains("开会") || tail.contains("会议") { return ["开始","结束","方便"] }
            if tail.contains("吃饭") || tail.contains("晚饭") { return ["吃","去","见"] }
            if tail.contains("回来") || tail.contains("到家") { return ["到","回来","能到"] }
            if tail.contains("出发") || tail.contains("火车") { return ["出发","到站","集合"] }
        }
        if ends("一起") {
            if tail.contains("晚上") || tail.contains("中午") { return ["吃饭","去","看电影"] }
            if tail.contains("周末") || tail.contains("明天") { return ["出去","去","玩"] }
        }
        if ends("晚上","中午","早上","下午","上午") &&
            ["今天","明天","后天","周末","星期","周五","周六","周日"].contains(where:tail.contains) {
            if ends("晚上","中午") { return ["一起","几点","有空吗","吃什么"] }
            return ["几点","有空吗","见"]
        }
        if ends("我在","正在") { return ["路上","开会","忙"] }
        if ends("我想","你想","还想") { return ["去","问一下","知道","吃"] }
        if ends("到家","到了家") { return ["了","了吗","给我发个消息"] }
        if ends("帮我","麻烦你") { return ["看一下","确认一下","发一下"] }
        if ends("去吃","想吃") { return ["什么","火锅","饭"] }
        if ends("想喝","去喝") { return ["咖啡","点什么","茶"] }
        if ends("正在开会","我在开会") { return ["晚点回你","等一下"] }
        return []
    }

    static func followups(_ word:String, lexicon:[String] = []) -> [String] {
        let spoken = links[word] ?? []
        var result: [String] = []
        var ordered = Array(spoken.prefix(2))
        ordered.append(contentsOf:lexicon.prefix(2))
        ordered.append(contentsOf:spoken.dropFirst(2))
        ordered.append(contentsOf:lexicon.dropFirst(2))
        for item in ordered {
            if !result.contains(item) && !word.hasSuffix(item) { result.append(item) }
            if result.count == 5 { break }
        }
        return result
    }

    /// Only complete the word just confirmed by this keyboard. No surrounding
    /// text, contact list, external model or persistent typed history is used.
    func continuations(after word: String, spelling: String) -> [String] {
        guard available, (1...5).contains(word.count), (1...11).contains(spelling.utf8.count),
              spelling.utf8.allSatisfy({ (97...122).contains($0) }) else { return [] }
        var words: [String] = []
        for match in lookup(([126] + Array(spelling.utf8))[...],limit:10) where match.text.hasPrefix(word) {
            let tail = String(match.text.dropFirst(word.count))
            if (1...4).contains(tail.count), !words.contains(tail) { words.append(tail) }
            if words.count == 5 { break }
        }
        return words
    }
}
#endif
