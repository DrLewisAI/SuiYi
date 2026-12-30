import Foundation
import CryptoKit

enum WritingStyle:String,CaseIterable,Codable {
    case adaptive="自然"
    case trade="外贸"
    case support="客服"
    case social="社媒"
    case precise="忠实"
    var hint:String {
        switch self {
        case .adaptive: return "看语境和标点，聊天自然，工作得体"
        case .trade: return "报价、合同、交期，保留币种、单位和贸易条款"
        case .support: return "售前售后，友好清楚，不擅自承诺退款或补偿"
        case .social: return "适合评论和私信，跟随原文情绪，缩写适量"
        case .precise: return "尽量保留原句的信息顺序和限定条件"
        }
    }
    var professional:Bool {self == .trade || self == .support || self == .precise}
}
struct WritingSettings:Codable,Equatable {
    var target=Language.english.rawValue
    var style=WritingStyle.adaptive
    var compact=false
    var avoidSlang=false
    #if SUIYI_COMMUNITY
    var manual=true
    #else
    var manual=false
    #endif
    var language:Language {Language(rawValue:target) ?? .english}
    func directive(for job:Job)->String {
        var rules=[String]()
        if job.draft.contains("结果") || job.draft.contains("最后") {
            rules.append("Distinguish a stated outcome from an intention, question or conditional. If an outcome actually occurred, make it explicit. Don't turn a possible result or a pending decision into a fact.")
        }
        if job.isSensitiveStyle {return rules.joined(separator:"\n")}
        if style != .adaptive {rules.append(style.hint)}
        if compact {rules.append("用短句，保留全部事实、条件和责任主体。")}
        if avoidSlang {rules.append("不用俚语、短信式缩写或网络梗。")}
        if style == .support || style == .trade {
            rules.append("保留 SKU、货号、币种、数量、Incoterms、时区和日期。不新增责任认定、价格、库存、承诺、问候或落款。")
        }
        return rules.joined(separator:"\n")
    }
}

struct QuickEntry:Codable,Identifiable,Equatable {
    enum Kind:String,Codable,CaseIterable {
        case email="邮箱",phone="电话",name="姓名",address="地址",phrase="常用语"
        var code:String {
            switch self {case .email:return "yx";case .phone:return "dh";case .name:return "xm";case .address:return "dz";case .phrase:return "cy"}
        }
        var full:String {
            switch self {case .email:return "youxiang";case .phone:return "dianhua";case .name:return "xingming";case .address:return "dizhi";case .phrase:return "changyongyu"}
        }
    }
    var id=UUID()
    var kind:Kind
    var label:String
    var code:String
    var value:String
    var valid:Bool {
        let forbidden=CharacterSet.controlCharacters.union(.newlines)
        guard !value.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty,value.count<=300,
              value.rangeOfCharacter(from:forbidden)==nil,
              (1...10).contains(label.count),label.unicodeScalars.allSatisfy({CharacterSet.letters.contains($0)}),
              (2...16).contains(code.utf8.count),code.utf8.allSatisfy({(97...122).contains($0)}) else{return false}
        if kind == .email {
            let parts=value.split(separator:"@",omittingEmptySubsequences:false)
            return parts.count==2 && !parts[0].isEmpty && parts[1].contains(".") && !value.contains(where:\.isWhitespace)
        }
        if kind == .phone {return value.filter(\.isNumber).count>=3 && value.allSatisfy{$0.isNumber || "+() -#".contains($0)}}
        return true
    }
    func matches(_ raw:String)->Bool {code==raw || (code==kind.code && raw==kind.full)}
}

struct SeedWord:Codable,Equatable {
    let spelling:String
    let word:String
    var count:Int
    var valid:Bool {
        (1...48).contains(spelling.utf8.count) && spelling.utf8.allSatisfy{(97...122).contains($0)}
        && ExpressionBook.safe(word,max:16) && count>0 && count<=1_000_000
    }
}
struct StarterProfile:Codable,Equatable {
    var clips=[QuickEntry]()
    var words=[SeedWord]()
    var topics=[String]()
    var suggestTopics=true
    var valid:Bool {
        clips.count<=40 && Set(clips.map(\.id)).count==clips.count && clips.allSatisfy(\.valid)
        && words.count<=Self.limit && words.allSatisfy(\.valid)
    }
    #if os(iOS)
    static let limit=2000
    #else
    static let limit=100000
    #endif
}

/// Snippets and imports never join the prediction replicas or a translation prompt.
/// Only the containing app writes the profile. The keyboard owns opaque usage counts.
enum StarterDisk {
    enum Problem:Error {case invalid,missing,full}
    private static let tag="starter-v1"
    private static let key=Data("SuiYi/hand-entered/v1".utf8)
    private static let file=WordVault.directory.appendingPathComponent(tag+".sealed")
    private static let hits=WordVault.directory.appendingPathComponent(tag+".uses")
    #if os(iOS)
    private struct Index:Codable {
        let id:UUID
        let count:Int
        func name(_ n:Int)->String {"starter-\(id.uuidString)-\(n)"}
    }
    private static func index()throws->Index? {
        guard let bytes=try WordVault.readItem(tag) else {return nil}
        let entry=try JSONDecoder().decode(Index.self,from:bytes)
        guard (1...160).contains(entry.count) else {throw Problem.invalid}
        return entry
    }
    private static func remove(_ entry:Index) {
        for i in 0..<entry.count {WordVault.removeStarterChunk(entry.name(i))}
    }
    #endif
    static func revision()throws->String {
        #if os(iOS)
        return try index()?.id.uuidString ?? "-"
        #else
        guard FileManager.default.fileExists(atPath:file.path) else {return "-"}
        let info=try FileManager.default.attributesOfItem(atPath:file.path)
        return String(describing:info[.systemFileNumber])+"-"+String(describing:info[.modificationDate])
        #endif
    }
    static func read()throws->StarterProfile {
        let bytes:Data
        #if os(iOS)
        guard let index=try index() else {return StarterProfile()}
        var merged=Data()
        for i in 0..<index.count {
            guard let chunk=try WordVault.readItem(index.name(i)),chunk.count<=3400 else {throw Problem.missing}
            merged.append(chunk)
        }
        bytes=merged
        #else
        guard FileManager.default.fileExists(atPath:file.path) else {return StarterProfile()}
        bytes=try WordVault.bounded(file,limit:16_000_000)
        #endif
        let raw=try AES.GCM.open(AES.GCM.SealedBox(combined:bytes),using:WordVault.Keys.active().local,authenticating:key)
        let value=try PropertyListDecoder().decode(StarterProfile.self,from:raw)
        guard value.valid else {throw Problem.invalid}
        return value
    }
    static func save(_ value:StarterProfile)throws {
        guard value.valid else {throw Problem.invalid}
        try WordVault.prepareDirectory()
        let plist=PropertyListEncoder();plist.outputFormat = .binary
        let data=try plist.encode(value)
        guard let sealed=try AES.GCM.seal(data,using:WordVault.Keys.active().local,authenticating:key).combined,
              sealed.count<=16_000_000 else {throw Problem.full}
        #if os(iOS)
        let previous=try index()
        let new=Index(id:UUID(),count:(sealed.count+3399)/3400)
        guard new.count<=160 else {throw Problem.full}
        do {
            for i in 0..<new.count {
                let chunk=sealed.subdata(in:i*3400..<min((i+1)*3400,sealed.count))
                try WordVault.storeItem(chunk,key:new.name(i),onlyNew:true)
            }
            try WordVault.storeItem(JSONEncoder().encode(new),key:tag)
        }catch {remove(new);throw error}
        if let previous {remove(previous)}
        #else
        try WordVault.put(sealed,at:file)
        #endif
    }
    static func counts()->[UUID:Int] {
        guard let data=try? WordVault.bounded(hits,limit:16384) else {return [:]}
        return (try? JSONDecoder().decode([UUID:Int].self,from:data)) ?? [:]
    }
    static func saveCounts(_ dict:[UUID:Int]) {
        do {
            try WordVault.prepareDirectory()
            try WordVault.put(JSONEncoder().encode(dict),at:hits)
        } catch {}
    }
}

@MainActor final class PersonalShelf {
    static let shared=PersonalShelf()
    private let persistent:Bool
    private var revision:String?
    private var index=[String:[SeedWord]]()
    private var counts=[UUID:Int]()
    private var clips=[QuickEntry]()
    private(set) var topics=Set<String>()
    private var loading=false
    private var reloadNeeded=false
    private let io=DispatchQueue(label:"suiyi.local.shortcuts",qos:.userInitiated)
    init(persistent:Bool=true){self.persistent=persistent}
    func apply(_ value:StarterProfile,usage:[UUID:Int]?=nil) {
        clips=value.clips.filter(\.valid)
        topics=value.suggestTopics ? Set(value.topics):[]
        index=Dictionary(grouping:value.words,by:\.spelling)
        counts=usage ?? [:]
    }
    func load() {
        guard persistent else {return}
        if loading {reloadNeeded=true;return}
        loading=true
        let old=revision
        io.async {
            do {
                let token=try StarterDisk.revision()
                if token != old {
                    let profile=try StarterDisk.read()
                    let ranked=Dictionary(grouping:profile.words,by:\.spelling)
                    let usage=StarterDisk.counts()
                    Task { @MainActor in
                        self.index=ranked; self.clips=profile.clips;self.counts=usage
                        self.topics=profile.suggestTopics ? Set(profile.topics):[]
                        self.revision=token
                        self.finished()
                    }
                    return
                }
            }catch{
                Task { @MainActor in self.clips=[];self.index=[:];self.revision=nil;self.topics=[];self.finished() }
                return
            }
            Task { @MainActor in self.finished() }
        }
    }
    private func finished(){
        loading=false
        if reloadNeeded {reloadNeeded=false;load()}
    }
    func predictions(_ raw:String)->[QuickEntry] {
        clips.enumerated().filter{$0.element.matches(raw)}.sorted {
            let a=counts[$0.element.id] ?? 0,b=counts[$1.element.id] ?? 0
            return a==b ? $0.offset<$1.offset:a>b
        }.map(\.element)
    }
    func resolve(_ id:UUID,raw:String)->QuickEntry? {
        guard let value=clips.first(where:{$0.id==id && $0.matches(raw)}) else {return nil}
        if persistent, (try? StarterDisk.revision()) != revision {load();return nil}
        return value
    }
    func used(_ id:UUID) {
        let active=Set(clips.map(\.id))
        counts=counts.filter{active.contains($0.key)}
        counts[id]=max(0,min(1_000_000,counts[id] ?? 0))+1
        if persistent {
            let snapshot=counts
            io.async {StarterDisk.saveCounts(snapshot)}
        }
    }
    func ranked(_ candidates:[Candidate],raw:String)->[Candidate] {
        guard let items=index[raw] else{return candidates}
        var list=candidates
        let protected=list.first?.personalWord == true
        for term in items.prefix(4).reversed() {
            if term.word == list.first?.text {continue}
            let promote = !protected && (term.count >= (term.word.count==1 ? 5:3) || term.word.count>=4)
            list.removeAll{$0.text==term.word}
            list.insert(Candidate(text:term.word,consumed:raw.utf8.count,personalWord:true),at:min(promote ? 0:1,list.count))
        }
        return list
    }
}
