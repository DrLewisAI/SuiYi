#if os(iOS)
import Foundation
import CryptoKit
import Security

/// Separate from the provider credentials and from the read-only Sogou file.
/// Only the keyboard writes the live profile. The app manages pause/reset.
struct PhoneProfileStorage: Sendable {
    static let personal = PhoneProfileStorage(service:"org.suiyi.community.local-pinyin.v1")
    let service: String
    struct Options: Codable, Equatable, Sendable {
        var generation = UUID()
        var enabled = true
        // Optional to keep preferences written by every previous release.
        var offsets: ThumbOffsets?
        var useAutomaticCorrection: Bool?
        var adaptiveTouch:Bool?
        var reachID:UUID?
    }

    private func query(_ name:String) -> [String:Any] {
        [kSecClass as String:kSecClassGenericPassword, kSecAttrService as String:service,
         kSecAttrAccount as String:name, kSecAttrSynchronizable as String:false]
    }
    private func read(_ name:String) -> (OSStatus,Data?) {
        var q = query(name)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var item:CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &item)
        return (status,item as? Data)
    }
    private func put(_ data:Data, name:String, createOnly:Bool = false) -> Bool {
        let q = query(name)
        let values:[String:Any] = [
            kSecValueData as String:data,
            kSecAttrAccessible as String:kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]
        if !createOnly {
            let status = SecItemUpdate(q as CFDictionary,values as CFDictionary)
            if status != errSecItemNotFound { return status == errSecSuccess }
        }
        return SecItemAdd(q.merging(values) { $1 } as CFDictionary,nil) == errSecSuccess
    }
    func options() -> Options? {
        let (code,bytes) = read("control")
        if code == errSecItemNotFound {
            let fresh = Options()
            if let data = try? JSONEncoder().encode(fresh), put(data,name:"control",createOnly:true) { return fresh }
            if let now = read("control").1 { return try? JSONDecoder().decode(Options.self,from:now) }
            return nil
        }
        guard code == errSecSuccess, let bytes else { return nil }
        return try? JSONDecoder().decode(Options.self,from:bytes)
    }
    func setTouchOffsets(_ offsets: ThumbOffsets?) -> Bool {
        guard offsets?.valid != false, var current=options() else {return false}
        current.offsets=offsets
        current.reachID=UUID()
        guard let data=try? JSONEncoder().encode(current),put(data,name:"control") else {return false}
        SecItemDelete(query(reachName) as CFDictionary)
        return true
    }
    private struct ReachData:Codable {
        let id:UUID
        let generation:UUID
        let data:ReachProfile
    }
    private var reachName:String {"touch-zones-v1"}
    func setAdaptiveTouch(_ value:Bool)->Bool {
        guard var current=options() else {return false}
        current.adaptiveTouch=value
        if !value {current.reachID=UUID()}
        guard let data=try? JSONEncoder().encode(current),put(data,name:"control") else{return false}
        if !value {SecItemDelete(query(reachName) as CFDictionary)}
        return true
    }
    func loadReach(_ options:Options)->ReachProfile? {
        guard options.enabled, options.adaptiveTouch != false,
              let blob=read(reachName).1,
              let saved=try? JSONDecoder().decode(ReachData.self,from:blob),
              saved.id==(options.reachID ?? options.generation),saved.generation==options.generation,
              saved.data.valid else {return nil}
        return saved.data
    }
    func saveReach(_ data:ReachProfile,settings:Options){
        guard data.valid,let live=options(),live.enabled,live.adaptiveTouch != false,
              live.generation==settings.generation,live.reachID==settings.reachID else{return}
        let value=ReachData(id:settings.reachID ?? settings.generation,generation:settings.generation,data:data)
        if let bytes=try? JSONEncoder().encode(value) { _=put(bytes,name:reachName) }
    }
    func setAutomaticCorrection(_ enabled:Bool) -> Bool {
        guard var current=options() else {return false}
        current.useAutomaticCorrection=enabled
        guard let data=try? JSONEncoder().encode(current) else {return false}
        return put(data,name:"control")
    }
    func setEnabled(_ enabled:Bool) -> Bool {
        guard var settings = options() else { return false }
        settings.enabled = enabled
        guard let data = try? JSONEncoder().encode(settings) else { return false }
        return put(data,name:"control")
    }
    func eraseLearning() -> Bool {
        guard var settings = options() else { return false }
        settings.generation = UUID()
        guard let bytes = try? JSONEncoder().encode(settings), put(bytes,name:"control") else { return false }
        SecItemDelete(query(reachName) as CFDictionary)
        var ok = true
        for i in 0..<Self.shards {
            let status = SecItemDelete(query("bucket-\(i)") as CFDictionary)
            if status != errSecSuccess && status != errSecItemNotFound { ok = false }
        }
        return ok
    }
    static let shards = 16
    static let perShard = 24
    struct Row: Codable, Sendable, Equatable {
        let key: UInt64
        let tag: UInt64
        var score: Int
        var last: Int
        var word: String?
        func strength(_ day:Int) -> Int { max(0,score - max(0,day-last)/30) }
    }
    struct Bucket: Codable {
        let generation: UUID
        let items: [Row]
    }
    func load(_ settings:Options) -> [Int:[Row]]? {
        var q = query("control")
        q.removeValue(forKey:kSecAttrAccount as String)
        q[kSecReturnAttributes as String] = true
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitAll
        var result:CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary,&result) == errSecSuccess,
              let entries = result as? [[String:Any]] else { return nil }
        var buckets:[Int:[Row]] = [:]
        for item in entries {
            guard let name = item[kSecAttrAccount as String] as? String, name.hasPrefix("bucket-"),
                  let index = Int(name.dropFirst(7)), (0..<Self.shards).contains(index),
                  let bytes = item[kSecValueData as String] as? Data, bytes.count < 4000,
                  let value = try? PropertyListDecoder().decode(Bucket.self,from:bytes),
                  value.generation == settings.generation, value.items.count <= Self.perShard else { continue }
            buckets[index] = value.items.filter {
                (1...10).contains($0.score) && (0...1_000_000).contains($0.last)
                && ($0.word.map(Self.shortWord) ?? true)
            }
        }
        return buckets
    }
    func save(_ buckets:[Int:[Row]], settings:Options) -> Bool {
        // An outstanding background write must never revive a cleared profile.
        guard settings.enabled, let current=options(), current.enabled, current.generation == settings.generation else { return false }
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        var ok = true
        for (index,rows) in buckets {
            let item = Bucket(generation:settings.generation,items:rows)
            guard let data = try? encoder.encode(item), data.count < 4000,
                  put(data,name:"bucket-\(index)") else { ok = false;continue }
        }
        return ok
    }
    static func shortWord(_ s:String) -> Bool {
        (1...6).contains(s.count) && s.unicodeScalars.allSatisfy {
            (0x3400...0x9fff).contains($0.value) || (0x20000...0x323af).contains($0.value)
        }
    }
    func removeTestProfile() {
        guard service.hasPrefix("suiyi-test-") else { return }
        _ = eraseLearning()
        SecItemDelete(query("control") as CFDictionary)
    }
}

@MainActor final class PhoneLearning {
    typealias Store = PhoneProfileStorage
    private static let writer = DispatchQueue(label:"org.suiyi.community.word-ranks",qos:.utility)
    private let store:Store?
    private let readOnly:Bool
    private var settings: Store.Options
    private var buckets:[Int:[Store.Row]]
    private var lastEdit: (at:TimeInterval, before:[Int:[Store.Row]])?
    private let today: () -> Int
    private(set) var writable = true
    private(set) var reach=ReachProfile()
    private var pendingReach=0
    var usesTouchModel:Bool {enabled && settings.adaptiveTouch != false && writable}
    var allowsTouchLearning:Bool {usesTouchModel && !readOnly}
    func keepReach(_ update:ReachProfile,force:Bool=false) {
        guard allowsTouchLearning,update.valid else{return}
        reach=update
        pendingReach+=1
        guard let store,pendingReach>=4 || force else {return}
        pendingReach=0
        let snapshot=settings
        Self.writer.async {store.saveReach(update,settings:snapshot)}
    }
    func saveReachIfNeeded(){
        if pendingReach>0 {keepReach(reach,force:true)}
    }
    var enabled:Bool { settings.enabled }
    var preferences:Store.Options { settings }
    var count:Int { buckets.values.reduce(0) { $0 + $1.filter { $0.word != nil && $0.strength(today())>=2 }.count } }
    init(store:Store? = nil, readOnly:Bool = false, day:@escaping () -> Int = { Int(Date().timeIntervalSince1970/86400) }) {
        self.store = store
        self.readOnly = readOnly
        today = day
        settings = Store.Options()
        buckets = [:]
        reload()
    }
    func reload() {
        guard let store else { return }
        // Only at keyboard activation, never on each letter.
        saveReachIfNeeded()
        let state = Self.writer.sync { () -> (Store.Options,[Int:[Store.Row]],ReachProfile)? in
            guard let options = store.options(), let records = store.load(options) else { return nil }
            return (options,records,store.loadReach(options) ?? ReachProfile())
        }
        lastEdit = nil
        guard let state else {
            writable = false
            settings.enabled = false
            buckets = [:]
            return
        }
        writable = true
        (settings,buckets,reach) = state
    }
    func flush() { saveReachIfNeeded();Self.writer.sync {} }
    func endContext() { lastEdit = nil }
    private func id(_ value:String) -> UInt64 {
        let token = SHA256.hash(data:Data((settings.generation.uuidString+"|"+value).utf8))
        return token.prefix(8).reduce(0) { ($0 << 8) | UInt64($1) }
    }
    private func shard(_ key:UInt64) -> Int { Int(key % UInt64(Store.shards)) }
    // This private vote only reranks a correction we can independently
    // generate for the current spelling. It can never emit text on its own.
    func recordRepair(_ item:PhoneSpellingHint,in profile:inout ReachProfile) {
        guard allowsTouchLearning,item.source != item.spelling,
              (4...32).contains(item.source.utf8.count),
              (2...10).contains(item.word.count),ExpressionBook.safe(item.word) else{return}
        let source=id("repair/"+item.source),choice=id("option/"+item.spelling+"/"+item.word)
        var list=profile.corrections ?? []
        let day=today()
        list.removeAll {day-$0.day>21 || $0.day>day+1}
        let previous=list.first{$0.source==source && $0.choice==choice}?.votes ?? 0
        list.removeAll{$0.source==source}
        list.insert(.init(source:source,choice:choice,votes:min(5,previous+1),day:day),at:0)
        profile.corrections=Array(list.prefix(8))
    }
    func forgetRepair(_ raw:String,in profile:inout ReachProfile) {
        guard profile.corrections != nil else {return}
        let key=id("repair/"+raw)
        profile.corrections?.removeAll{$0.source==key}
    }
    func favors(_ item:PhoneSpellingHint)->Bool {
        guard usesTouchModel,let list=reach.corrections,!list.isEmpty else{return false}
        let source=id("repair/"+item.source)
        guard let row=list.first(where:{$0.source==source}),row.votes>=2,
              (0...21).contains(today()-row.day) else{return false}
        return row.choice==id("option/"+item.spelling+"/"+item.word)
    }
    private func ranked(_ query:String) -> [String] {
        guard enabled else { return [] }
        let key = id(query), day = today()
        // Newer items come first when scores tie.
        return (buckets[shard(key)] ?? []).filter { $0.key == key && $0.strength(day) >= 2 && $0.word != nil }
            .sorted { $0.strength(day) > $1.strength(day) }.compactMap(\.word)
    }
    func contextualChoice(_ raw:String,after word:String) -> String? {
        guard enabled else {return nil}
        return ranked("c|\(word)|\(raw)").first
    }
    func preferred(_ raw:String, after previous:String?) -> String? {
        guard enabled else { return nil }
        if let previous, let specific = ranked("c|\(previous)|\(raw)").first { return specific }
        return ranked("p|"+raw).first ?? ranked("join|"+raw).first
    }
    func next(after word:String, previous:String?) -> [String] {
        guard enabled else { return [] }
        let specific = previous.map { ranked("pair|\($0)|\(word)") } ?? []
        return specific + ranked("next|"+word)
    }

    private func write(_ modified:Set<Int>) {
        guard let store, !modified.isEmpty else { return }
        let changes = Dictionary(uniqueKeysWithValues: modified.map { ($0,buckets[$0] ?? []) })
        let config = settings
        Self.writer.async {
            _ = store.save(changes,settings:config)
        }
    }

    /// First confirmation stores only identifiers. On repetition keep just
    /// the isolated Han word needed to offer it, never a sentence or host text.
    func record(_ word:String, spelling:String?, previous:String?, prior:String?,
                precedingSpelling:String?, joinAllowed:Bool = true) {
        guard enabled, !readOnly, Store.shortWord(word) else { lastEdit=nil; return }
        let day = today()
        let before = buckets
        var modified = Set<Int>()
        func add(_ query:String, _ choice:String, threshold:Int = 2) {
            let key = id(query), value = id("w|"+choice), index = shard(key)
            var rows = (buckets[index] ?? []).filter { $0.strength(day)>0 }
            let n = rows.first(where: { $0.key==key && $0.tag==value })?.strength(day) ?? 0
            rows.removeAll { $0.key==key && $0.tag==value }
            // A single slip cannot outrank a repeated preference. Sustained
            // changes of habit let a different choice catch up.
            if n > 0 {
                for i in rows.indices where rows[i].key==key && rows[i].score>2 { rows[i].score-=1 }
            }
            rows.insert(.init(key:key,tag:value,score:min(10,n+1),last:day,word:n+1>=threshold ? choice:nil),at:0)
            if rows.count > Store.perShard {
                let lowest = rows.map { $0.strength(day) }.min()!
                if let i = rows.lastIndex(where:{ $0.strength(day)==lowest }) { rows.remove(at:i) }
            }
            buckets[index] = rows
            modified.insert(index)
        }
        if let spelling, (1...32).contains(spelling.utf8.count) {
            add("p|"+spelling,word)
            if let previous { add("c|\(previous)|\(spelling)",word) }
            if joinAllowed, let previous, let left = precedingSpelling,
               previous != word, left.count+spelling.count <= 30,
               previous.count + word.count >= 3, Store.shortWord(previous+word) {
                add("join|"+left+spelling,previous+word,threshold:3)
            }
        }
        if let previous, previous != word {
            add("next|"+previous,word)
            if let prior { add("pair|\(prior)|\(previous)",word) }
        }
        lastEdit = (ProcessInfo.processInfo.systemUptime,before)
        write(modified)
    }

    func undoIfImmediate() {
        defer { lastEdit = nil }
        guard let edit = lastEdit, ProcessInfo.processInfo.systemUptime-edit.at < 1.5 else { return }
        let changed = Set(buckets.keys).union(edit.before.keys).filter { buckets[$0] != edit.before[$0] }
        buckets = edit.before
        write(changed)
    }
}
#endif
