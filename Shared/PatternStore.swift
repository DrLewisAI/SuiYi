import Foundation
import CryptoKit

struct PatternOptions: Codable,Equatable {
    var learn=true
    var predict=true
    var english=true
    var exchange=false
    var domains=true
    var writing:WritingSettings?
    var disabledGroups=Set<String>()
    static let initial=UUID(uuidString:"00000000-0000-0000-0000-000000000000")!
    var reset=Self.initial
    static func get() throws->Self {
        #if os(macOS)
        let path=WordVault.directory.appendingPathComponent("options.json")
        let bytes=FileManager.default.fileExists(atPath:path.path) ? try WordVault.bounded(path,limit:8192):nil
        #else
        let bytes=try WordVault.readItem("options")
        #endif
        if let bytes {return try JSONDecoder().decode(Self.self,from:bytes)}
        return Self()
    }
    func save() throws {
        let data=try JSONEncoder().encode(self)
        #if os(macOS)
        try WordVault.prepareDirectory()
        try WordVault.put(data,at:WordVault.directory.appendingPathComponent("options.json"))
        #else
        try WordVault.storeItem(data,key:"options")
        #endif
    }
    func allows(_ t:WorkVocabulary.Term)->Bool {domains && !disabledGroups.contains(t.group)}
}

struct PatternSummary:Codable {
    var personal=0
    var imported=0
    var samples=0
    var linked=false
    var received:Double?
    var ready=false
    var notice:String?
    static func load()->Self {
        #if os(macOS)
        let bytes=try? WordVault.bounded(WordVault.directory.appendingPathComponent("summary.json"),limit:8192)
        #else
        let bytes=try? WordVault.readItem("summary")
        #endif
        guard let bytes else {return Self()}
        return (try? JSONDecoder().decode(Self.self,from:bytes)) ?? Self()
    }
    func save() throws {
        let bytes=try JSONEncoder().encode(self)
        #if os(macOS)
        try WordVault.put(bytes,at:WordVault.directory.appendingPathComponent("summary.json"))
        #else
        try WordVault.storeItem(bytes,key:"summary")
        #endif
    }
}

/// One writer for each device. Input events never wait for serialization,
/// device discovery, model requests or a disk write.
@MainActor final class PatternStore {
    static let shared=PatternStore(persistent:true)
    private static let io=DispatchQueue(label:"org.suiyi.community.patterns.files",qos:.utility)
    private(set) var local:ExpressionBook
    private(set) var other:ExpressionBook?
    private(set) var options=PatternOptions()
    private(set) var ready:Bool
    private var keys:WordVault.Keys?
    private let persistent:Bool
    private var lastRead:TimeInterval = -60
    private var lastRemote:Double?
    private var working=false
    private var needReload=false
    private var writer=false
    private var dirty=false
    private var needsExchange=false
    private var storedReset=PatternOptions.initial
    private var undo:(ExpressionBook,Double,UUID)?
    var peer:ExpressionBook? {options.exchange ? other:nil}
    init(persistent:Bool=false,origin:String=WordVault.origin) {
        self.persistent=persistent
        ready = !persistent
        local=ExpressionBook(origin:origin)
    }
    // Practice windows are read only. They may apply the user's glossary
    // switches but never open the writer's container or clear a replica.
    func refreshPracticeSettings() {
        guard !ready || !persistent else {return}
        if let value=try? PatternOptions.get() {options=value}
    }
    func replaceOptions(_ value:PatternOptions) {
        options=value
        if value.reset != storedReset {
            storedReset=value.reset
            clear()
        }
    }
    func clear() {
        local.reset(beyond:other?.epoch ?? 0)
        other=nil
        lastRemote=nil
        undo=nil
        schedule()
    }
    /// Snapshots from the partner are never added back to our own counts.
    /// New generations supersede older data even after a delayed reconnection.
    @discardableResult func receive(_ book:ExpressionBook) -> Bool {
        guard options.exchange,book.valid,book.origin != local.origin,book.epoch>=local.epoch else {return false}
        if let other,book.epoch==other.epoch,book.revision<=other.revision {return false}
        if book.epoch>local.epoch {
            local=ExpressionBook(origin:local.origin,epoch:book.epoch)
            undo=nil
        }
        other=book
        return true
    }
    func resolved(_ key:String)->[String] {
        guard ready, options.learn else {return []}
        return local.ranked(key,with:peer)
    }
    func chinese(_ word:String,code:String?,last:String?,before:String?,lastCode:String?,fragments:[String])->UUID? {
        guard ready,options.learn,ExpressionBook.safe(word,max:18) else {return nil}
        let id=UUID()
        undo=(local,ProcessInfo.processInfo.systemUptime,id)
        local.observe(word,code:code,last:last,before:before,lastCode:lastCode,fragments:fragments)
        schedule()
        return id
    }
    func undoChinese(_ id:UUID) {
        guard undo?.2==id else {return}
        defer {undo=nil}
        guard let undo,ProcessInfo.processInfo.systemUptime-undo.1<1.5,
              undo.0.epoch==local.epoch,undo.0.revision+1==local.revision else {return}
        let revision=local.revision+1
        local=undo.0; local.revision=revision
        schedule()
    }
    func forgetUndo(_ id:UUID){if undo?.2==id {undo=nil}}
    var writing:WritingSettings {options.writing ?? WritingSettings()}
    func prepare(_ job:Job)->Job {
        // Composer froze the selected writing settings when it formed the job.
        // Reading them again here could route a reply to a different register.
        var actual=job
        actual.personalGuidance=instruction(for:job)
        return actual
    }
    func confirmedEnglish(_ job:Job,selected:String,original:String?) {
        guard ready,options.english,job.mode == .translate,job.language == .english,job.engine != .apple,
              job.draft.unicodeScalars.contains(where:LiveEnglish.isHan),
              job.allowsEnglishTaste,selected.utf8.count<=3000,
              selected.utf8.contains(where:{(65...90).contains($0)||(97...122).contains($0)}),
              !selected.contains("@"),!selected.contains("://") else {return}
        local.english.accept(selected,original:original,professional:job.usesWorkTone)
        local.revision+=1
        undo=nil
        schedule()
    }
    func instruction(for job:Job)->String {
        guard job.language == .english,job.engine != .apple,!job.isSensitiveStyle else {return ""}
        var result=[String]()
        let work=job.usesWorkTone
        if options.domains {
            // Generic retail vocabulary can turn a joke about shipping into
            // a support ticket. Keep specialist names and technical terms.
            let glossary=WorkVocabulary.glossary(job.draft).filter { term in
                options.allows(term) && (work || !["跨境客服","外贸与物流"].contains(term.group) || term.word.count>2)
            }
            if !glossary.isEmpty {
                result.append("Use these established English terms when relevant, preserving names, qualifiers and meaning: " +
                     glossary.map{$0.word+" → "+$0.english}.joined(separator:", ")+".")
            }
        }
        if ready,options.english,job.allowsEnglishTaste {
            let hint=local.english.instruction(work:work,peer:peer?.english)
            if !hint.isEmpty {result.append(hint)}
        }
        return result.isEmpty ? "":result.joined(separator:"\n")+"\n"
    }

    // Keep a bounded local copy of the peer's last good snapshot as well
    // as our own, to survive evictions of the temporary transfer directory.
    private struct Saved:Codable {
        var local:Data
        var peer:Data?
        var reset:UUID
        var received:Double?
    }
    private struct Loaded {
        let keys:WordVault.Keys
        let settings:PatternOptions
        let book:ExpressionBook?
        let other:ExpressionBook?
        let reset:UUID?
        let received:Double?
        let incoming:ExpressionBook?
    }
    private nonisolated static func load(first:Bool) throws->Loaded {
        try WordVault.prepareDirectory()
        let identity=try WordVault.identity()
        let key=try WordVault.Keys(secret:identity,peerBytes:WordVault.peerKey())
        #if os(macOS)
        try WordVault.publish(identity.publicKey.rawRepresentation)
        #endif
        let prefs=try PatternOptions.get()
        let base=WordVault.directory
        var own:ExpressionBook?,peer:ExpressionBook?,reset:UUID?,time:Double?
        let localfile=base.appendingPathComponent("own.sealed")
        if first && FileManager.default.fileExists(atPath:localfile.path) {
            let raw=try WordVault.bounded(localfile,limit:1800000)
            let record=try PropertyListDecoder().decode(Saved.self,from:raw)
            own=try key.open(record.local,source:WordVault.origin,remote:false)
            if let payload=record.peer {peer=try key.open(payload,source:WordVault.peer,remote:false)}
            reset=record.reset;time=record.received
        }
        #if os(iOS)
        let inbound=base.appendingPathComponent("disabled")
        #else
        let inbound=base.appendingPathComponent("incoming.sealed")
        #endif
        var incoming:ExpressionBook?
        if prefs.exchange,key.transport != nil,let data=try? WordVault.bounded(inbound) {
            incoming=try? key.open(data,source:WordVault.peer,remote:true)
        }
        return Loaded(keys:key,settings:prefs,book:own,other:peer,reset:reset,received:time,incoming:incoming)
    }
    func activate(force:Bool=false) {
        guard persistent else {return}
        let time=ProcessInfo.processInfo.systemUptime
        if working {needReload=needReload || force;return}
        guard force || time-lastRead>5 else {return}
        working=true;lastRead=time
        let first = !ready
        Self.io.async {
            let loaded=try? Self.load(first:first)
            Task { @MainActor in
                self.working=false
                guard let loaded else {
                    if self.needReload {self.needReload=false;self.activate(force:true)}
                    return
                }
                let nowLinked=loaded.keys.transport != nil
                var changed=first || (self.keys?.transport != nil) != nowLinked ||
                    self.options.exchange != loaded.settings.exchange
                self.keys=loaded.keys
                if first {
                    if let book=loaded.book {self.local=book}
                    self.other=loaded.other
                    self.lastRemote=loaded.received
                    if let reset=loaded.reset {self.storedReset=reset}
                    self.ready=true
                }
                self.replaceOptions(loaded.settings)
                let prior=self.local.epoch
                let received=loaded.incoming.map{self.receive($0)} ?? false
                if received {self.lastRemote=Date().timeIntervalSince1970}
                if prior != self.local.epoch {changed=true}
                if changed || received {self.schedule(signal:changed)}
                if self.needReload {self.needReload=false; self.activate(force:true)}
                #if os(macOS)

                #endif
            }
        }
    }
    private func schedule(signal:Bool=true){
        guard persistent,ready,let keys else {return}
        dirty=true
        needsExchange=needsExchange || signal
        guard !writer else {return}
        dirty=false
        writer=true
        let local=self.local,other=self.other,settings=options,received=lastRemote
        Self.io.async {
            do {
                try Self.save(local:local,other:other,settings:settings,keys:keys,received:received)
            } catch {
                var s=PatternSummary.load()
                s.notice="本地学习暂未保存，解锁后再试"
                try? s.save()
            }
            Task { @MainActor in
                self.writer=false
                if self.dirty {self.schedule(signal:false)}
                else if self.needsExchange {
                    self.needsExchange=false
                    #if os(macOS)

                    #endif
                }
            }
        }
    }
    private nonisolated static func save(local:ExpressionBook,other:ExpressionBook?,
               settings:PatternOptions,keys:WordVault.Keys,received:Double?)throws {
        let now=try PatternOptions.get()
        guard settings.reset==now.reset else {return}
        let base=WordVault.directory
        let box=try Saved(local:keys.seal(local,remote:false),
                          peer:other.map{try keys.seal($0,remote:false)},
                          reset:settings.reset,received:received)
        let encoder=PropertyListEncoder()
        encoder.outputFormat = .binary
        try WordVault.put(try encoder.encode(box),at:base.appendingPathComponent("own.sealed"))
        let output=base.appendingPathComponent("outgoing.sealed")
        if now.exchange && settings.exchange && keys.transport != nil {
            try WordVault.put(try keys.seal(local,remote:true),at:output)
        } else {try? FileManager.default.removeItem(at:output)}
        let summary=PatternSummary(personal:local.count,imported:other?.count ?? 0,
            samples:local.english.work.total+local.english.casual.total,linked:keys.transport != nil,
            received:received,ready:true)
        try summary.save()
    }
}
