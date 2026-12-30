#if os(macOS) || os(iOS)
import Foundation

/// Immutable full-pinyin overlay. The input method never opens Sogou files.
/// SYG1 is made by Tools/import_sogou.py. One offset lookup per binary-search
/// step, no per-keystroke file reads or decoding of unrelated words.
struct SogouLexicon {
    static let filename = "sogou-v1.lex"
    private let bytes: Data
    let groups: Int
    let count: Int
    let singles: Int
    let han: Int

    struct Entry: Equatable {
        let word: String
        let weight: Int
        var chinese: Bool { word.utf8.allSatisfy { $0 >= 128 } }
    }

    init?(url: URL) {
        guard let d = try? Data(contentsOf:url, options:.alwaysMapped),
              (28...67_108_864).contains(d.count), d.prefix(4).elementsEqual("SYG1".utf8) else { return nil }
        let head = d.withUnsafeBytes { (p: UnsafeRawBufferPointer) -> [Int] in
            (1...5).map { Int(UInt32(littleEndian:p.loadUnaligned(fromByteOffset:4*$0, as:UInt32.self))) }
        }
        guard head[0] > 0, head[0] <= head[1], head[1] <= 1_000_000,
              head[2] <= head[3], head[3] <= head[1],
              head[4] == 24 + head[0]*4, head[4] < d.count else { return nil }
        let last = d.withUnsafeBytes {
            Int(UInt32(littleEndian:$0.loadUnaligned(fromByteOffset:20+head[0]*4, as:UInt32.self)))
        }
        guard last == d.count else { return nil }
        groups = head[0]
        count = head[1]
        singles = head[2]
        han = head[3]
        bytes = d
    }

    func lookup(_ raw:String) -> [Entry] {
        var key = [UInt8]()
        var separators:UInt64 = 0
        guard (1...64).contains(raw.utf8.count), raw.last != "'" else { return [] }
        for byte in raw.utf8 {
            if byte == 39 {
                let bit = UInt64(1) << key.count
                guard !key.isEmpty, separators & bit == 0 else { return [] }
                separators |= bit
            } else if (97...122).contains(byte) { key.append(byte) }
            else { return [] }
        }
        return bytes.withUnsafeBytes { (p:UnsafeRawBufferPointer) -> [Entry] in
            func u32(_ offset:Int) -> Int {
                Int(UInt32(littleEndian:p.loadUnaligned(fromByteOffset:offset,as:UInt32.self)))
            }
            var low = 0, high = groups
            while low < high {
                let mid = (low+high)/2
                let base = u32(20+mid*4), end = u32(24+mid*4)
                guard base >= 24 + groups*4, base < end, end <= p.count else { return [] }
                var cursor = base+1+Int(p[base])
                guard cursor+2 <= end else { return [] }
                let spelling = p[(base+1)..<cursor]
                if spelling.lexicographicallyPrecedes(key) { low = mid+1; continue }
                if !key.elementsEqual(spelling) { high = mid; continue }
                let n = Int(UInt16(littleEndian:p.loadUnaligned(fromByteOffset:cursor,as:UInt16.self)))
                guard (1...512).contains(n) else { return [] }
                cursor += 2
                var items = [Entry]()
                for _ in 0..<n {
                    guard cursor+13 <= end else { return [] }
                    let frequency = u32(cursor)
                    let mask = UInt64(littleEndian:p.loadUnaligned(fromByteOffset:cursor+4, as:UInt64.self))
                    let size = Int(p[cursor+12])
                    cursor += 13
                    guard frequency > 0, size > 0, cursor+size <= end else { return [] }
                    if mask & separators == separators {
                        guard let word = String(bytes:p[cursor..<(cursor+size)],encoding:.utf8),
                              word.unicodeScalars.allSatisfy({
                                  (0x3400...0x9fff).contains($0.value) || (0x20000...0x323af).contains($0.value)
                                  || (65...90).contains($0.value) || (97...122).contains($0.value)
                              }) else { return [] }
                        items.append(Entry(word:word,weight:frequency))
                    }
                    cursor += size
                }
                return cursor == end ? items : []
            }
            return []
        }
    }

    /// Keep the baseline on ties and weak evidence. A new term need not
    /// already be present in Rime's fixed dictionary. Every imported word is
    /// an exact match, never a partial Rime selection or a literal Latin key.
    func merged(_ base:[Candidate], spelling:String, preview:String) -> [Candidate] {
        let hits = lookup(spelling)
        guard !hits.isEmpty else { return base }
        var personal = [Candidate]()
        var seen = Set<String>()
        let chinese = hits.filter(\.chinese)
        for hit in chinese + hits.filter({ !$0.chinese }) where seen.insert(hit.word).inserted {
            if hit.word == preview && base.first?.text == preview { continue }
            personal.append(Candidate(text:hit.word, consumed:spelling.utf8.count, personalWord:true))
        }
        guard !personal.isEmpty else { return base }
        let originals = base.filter { !seen.contains($0.text) || ($0.text == preview && $0.engineIndex == 0) }
        var ranked = [Candidate]()
        let best = chinese.first
        let decisive = best.map { item in
            item.word != preview && item.weight >= (item.word.count == 1 ? 5 : 3)
                && item.weight > (chinese.dropFirst().first?.weight ?? 0)
        } ?? false
        if decisive { ranked.append(personal.removeFirst()) }
        // Interleave to keep Rime's alternatives and partial conversions
        // accessible even for common syllables with many homophones.
        var rime = originals[...]
        var extra = personal[...]
        while !rime.isEmpty || !extra.isEmpty {
            let take = min(rime.count, ranked.isEmpty && (best?.weight ?? 0) >= 2 ? 1 : 2)
            ranked.append(contentsOf:rime.prefix(take))
            rime = rime.dropFirst(take)
            if let next = extra.popFirst() { ranked.append(next) }
            if extra.isEmpty { ranked.append(contentsOf:rime); break }
        }
        return ranked
    }
}
#endif
