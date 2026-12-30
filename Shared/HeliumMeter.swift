import Foundation
import Security
#if os(macOS)
import Darwin
#endif

/// A local guard for standard Helium usage. Half a microdollar is the
/// smallest billing unit here: prompt 3, output (including thought) 15.
/// No draft, translation, account identifier or credential is stored.
enum HeliumMeter {
    @TaskLocal static var automatic = false
    static let unitsPerDollar = 2_000_000
    #if SUIYI_COMMUNITY
    // Community users bring their own keys; never apply the owner's allowance.
    static let deviceCents:Int? = nil
    #elseif os(macOS)
    static let deviceCents:Int? = 760
    #else
    static let deviceCents:Int? = 190
    #endif
    static let shared=Storage()
    struct Receipt:Equatable {
        let input:Int
        let output:Int
        var cost:Int { input*3 + output*15 }
        init?(from data:Data) {
            struct Response:Decodable {
                struct Usage:Decodable {
                    let promptTokenCount:Int
                    let candidatesTokenCount:Int?
                    let thoughtsTokenCount:Int?
                    let totalTokenCount:Int
                }
                let usageMetadata:Usage
            }
            guard data.count < 2_000_000,let res=try? JSONDecoder().decode(Response.self,from:data) else {return nil}
            let u=res.usageMetadata
            let answer=u.candidatesTokenCount ?? 0,thought=u.thoughtsTokenCount ?? 0
            guard (1...2_000_000).contains(u.promptTokenCount),
                  (u.promptTokenCount...4_000_000).contains(u.totalTokenCount),
                  (0...2_000_000).contains(answer),(0...2_000_000).contains(thought) else{return nil}
            input=u.promptTokenCount
            // Include thought tokens exactly once. Count any cached input
            // at full price rather than understating a variable discount.
            output=max(answer+thought,u.totalTokenCount-input)
        }
    }
    struct Period:Equatable {
        let month:Int
        let remainingDays:Int
        let days:Int
        init(_ now:Date) {
            var c=Calendar(identifier:.gregorian)
            c.timeZone=TimeZone(identifier:"America/Los_Angeles")!
            let s=c.dateComponents([.year,.month,.day],from:now)
            month=s.year!*100+s.month!
            days=c.range(of:.day,in:.month,for:now)!.count
            remainingDays=days-s.day!+1
        }
    }
    struct Ticket {
        let month:Int
        let id:UUID
        let reserve:Int
    }
    struct Totals:Codable,Equatable {
        var month:Int
        var limit:Int?
        var starts=0,automatics=0,rewrites=0,input=0,output=0
        var unknown=0
        var pending=[UUID:Int]()
        var charges:Int { input*3 + output*15 }
        var held:Int {unknown + pending.values.reduce(0,+)}
        var used:Int {charges+held}
        init(_ p:Period,first:Bool=true,limitCents:Int?=HeliumMeter.deviceCents) {
            month=p.month
            limit=limitCents.map { $0*(unitsPerDollar/100)*(first ? p.remainingDays:p.days)/p.days }
        }
        var valid:Bool {
            (200001...999912).contains(month) && pending.count<=24 &&
            [starts,automatics,rewrites,input,output,unknown,limit ?? 0].allSatisfy{ (0...1_000_000_000_000).contains($0) } &&
            automatics+rewrites<=starts && pending.values.allSatisfy{(1...100_000_000).contains($0)}
        }
        mutating func nextPeriod(_ p:Period,limitCents:Int?=HeliumMeter.deviceCents)throws {
            guard valid,p.month>=month else {throw TranslationIssue.usageUnavailable}
            if p.month>month {self=Totals(p,first:false,limitCents:limitCents)}
            if let cents=limitCents {
                guard let limit,limit<=cents*(unitsPerDollar/100) else {throw TranslationIssue.usageUnavailable}
            }
        }
        mutating func reserve(bytes:Int,maxOutput:Int,auto:Bool,rewrite:Bool)throws->Ticket {
            guard valid, (0...1_000_000).contains(bytes),(1...8192).contains(maxOutput) else {throw TranslationIssue.usageUnavailable}
            // The server's final cost is unknown at dispatch. Reserve a
            // conservative bound including the protocol overhead first.
            let amount=(bytes+1024)*3+maxOutput*15
            if let limit, used+amount>limit {throw TranslationIssue.localBudget}
            if pending.count>=24, let entry=pending.first {
                unknown+=entry.value
                pending.removeValue(forKey:entry.key)
            }
            let ticket=Ticket(month:month,id:UUID(),reserve:amount)
            starts+=1
            if rewrite {rewrites+=1} else if auto {automatics+=1}
            pending[ticket.id]=amount
            return ticket
        }
        mutating func settle(_ t:Ticket,usage:Receipt?,unbilled:Bool=false) {
            guard t.month==month,pending[t.id]==t.reserve else{return}
            pending.removeValue(forKey:t.id)
            if let usage { input+=usage.input;output+=usage.output }
            else if !unbilled { unknown+=t.reserve }
        }
    }

    /// The host and the input method can overlap. Serialize the entire
    /// read-modify-write sequence across processes, and fail closed.
    final class Storage: @unchecked Sendable {
        #if os(iOS)
        // Serialize all instances in this process. The revision predicate
        // still protects against a second process (keyboard vs host).
        private static let writer=NSLock()
        private let service:String
        init(service:String="org.suiyi.community.usage.helium.1") {self.service=service}
        private var base:[String:Any] {
            [kSecClass as String:kSecClassGenericPassword,kSecAttrService as String:service,
             kSecAttrAccount as String:"standard",kSecAttrSynchronizable as String:false]
        }
        #else
        private let directory:URL
        init(directory:URL=WordVault.directory){self.directory=directory}
        #endif
        private struct Entry:Codable {
            let revision:UUID
            let totals:Totals
        }
        private func mutate<T>(_ date:Date, readOnly:Bool=false,_ change:(inout Totals)throws->T)throws->T {
            let period=Period(date)
            #if os(iOS)
            Self.writer.lock()
            defer {Self.writer.unlock()}
            #endif
            #if os(macOS)
            let fs=FileManager.default
            try fs.createDirectory(at:directory,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
            guard try directory.resourceValues(forKeys:[.isSymbolicLinkKey]).isSymbolicLink != true else {throw TranslationIssue.usageUnavailable}
            let path=directory.appendingPathComponent("helium-usage.json")
            let fd=open(directory.appendingPathComponent("helium-usage.lock").path,O_CREAT|O_RDWR|O_NOFOLLOW|O_CLOEXEC,0o600)
            guard fd>=0 else {throw TranslationIssue.usageUnavailable}
            defer{close(fd)}
            guard flock(fd,LOCK_EX)==0 else {throw TranslationIssue.usageUnavailable}
            defer{flock(fd,LOCK_UN)}
            let data=fs.fileExists(atPath:path.path) ? try WordVault.bounded(path,limit:8192):nil
            #endif
            for attempt in 0..<24 {
                #if os(iOS)
                if attempt>0 {Thread.sleep(forTimeInterval:Double.random(in:0.001...0.005))}
                var read=base
                read[kSecReturnData as String]=true
                read[kSecMatchLimit as String]=kSecMatchLimitOne
                var item:CFTypeRef?
                let result=SecItemCopyMatching(read as CFDictionary,&item)
                let data=item as? Data
                guard result==errSecItemNotFound || (result==errSecSuccess && data != nil) else {throw TranslationIssue.usageUnavailable}
                #endif
                let old=try data.map{try JSONDecoder().decode(Entry.self,from:$0)}
                var totals=old?.totals ?? Totals(period)
                try totals.nextPeriod(period)
                let value=try change(&totals)
                if readOnly {return value}
                guard totals.valid else {throw TranslationIssue.usageUnavailable}
                let entry=Entry(revision:UUID(),totals:totals)
                let bytes=try JSONEncoder().encode(entry)
                #if os(iOS)
                let update:[String:Any]=[kSecAttrLabel as String:entry.revision.uuidString,kSecValueData as String:bytes]
                var match=base
                if let old {
                    match[kSecAttrLabel as String]=old.revision.uuidString
                    let status=SecItemUpdate(match as CFDictionary,update as CFDictionary)
                    if status==errSecItemNotFound {continue}
                    guard status==errSecSuccess else {throw TranslationIssue.usageUnavailable}
                } else {
                    match[kSecAttrAccessible as String]=kSecAttrAccessibleWhenUnlockedThisDeviceOnly
                    let status=SecItemAdd(match.merging(update){$1} as CFDictionary,nil)
                    if status==errSecDuplicateItem {continue}
                    guard status==errSecSuccess else {throw TranslationIssue.usageUnavailable}
                }
                #else
                try WordVault.put(bytes,at:path)
                #endif
                return value
            }
            throw TranslationIssue.usageUnavailable
        }
        func current(at date:Date=Date())throws->Totals {try mutate(date,readOnly:true){$0}}
        func begin(bytes:Int,maxOutput:Int,auto:Bool,rewrite:Bool,at date:Date=Date())throws->Ticket {
            do {return try mutate(date){try $0.reserve(bytes:bytes,maxOutput:maxOutput,auto:auto,rewrite:rewrite)}}
            catch let issue as TranslationIssue {throw issue}
            catch {throw TranslationIssue.usageUnavailable}
        }
        func finish(_ t:Ticket,usage:Receipt?,unbilled:Bool=false,at date:Date=Date()) {
            // A failed write leaves the original reservation in place.
            try? mutate(date){$0.settle(t,usage:usage,unbilled:unbilled)}
        }
    }
}
