import XCTest
import Security
@testable import SuiYi

final class UsageTests:XCTestCase {
    #if targetEnvironment(simulator)
    private final class Fixture:URLProtocol,@unchecked Sendable {
        override class func canInit(with request:URLRequest)->Bool { true }
        override class func canonicalRequest(for request:URLRequest)->URLRequest { request }
        override func startLoading() {
            // A real URLSession and local protocol. No network or credentials.
            let reply=HTTPURLResponse(url:request.url!,statusCode:200,httpVersion:nil,headerFields:nil)!
            client?.urlProtocol(self,didReceive:reply,cacheStoragePolicy:.notAllowed)
            Thread.sleep(forTimeInterval:0.09)
            client?.urlProtocol(self,didLoad:Data(#"{"usageMetadata":{"promptTokenCount":100,"totalTokenCount":120}}"#.utf8))
            client?.urlProtocolDidFinishLoading(self)
        }
        override func stopLoading() {}
    }
    func testCancellationSettlesOnceWithoutSendingAnotherRequest() async throws {
        let cfg=URLSessionConfiguration.ephemeral
        cfg.protocolClasses=[Fixture.self]
        let client=URLSession(configuration:cfg)
        let request=URLRequest(url:URL(string:"https://usage-test.invalid/")!)
        let service="suiyi-test-usage-"+UUID().uuidString
        let store=HeliumMeter.Storage(service:service)
        defer {
            client.invalidateAndCancel()
            let q:[String:Any]=[kSecClass as String:kSecClassGenericPassword,kSecAttrService as String:service]
            SecItemDelete(q as CFDictionary)
        }
        let a=try store.begin(bytes:40,maxOutput:200,auto:true,rewrite:false)
        let canceled=Task {
            withUnsafeCurrentTask{$0?.cancel()}
            return try await Cloud.meteredPost(request,via:client,meter:store,ticket:a)
        }
        do {_=try await canceled.value;XCTFail("cancelled request sent")} catch is CancellationError {}
        XCTAssertEqual(try store.current().used,0)
        let b=try store.begin(bytes:40,maxOutput:200,auto:true,rewrite:false)
        let issued=Task {
            _=try await Cloud.meteredPost(request,via:client,meter:store,ticket:b)
            try Task.checkCancellation()
        }
        try await Task.sleep(for:.milliseconds(40))
        issued.cancel()
        do {try await issued.value;XCTFail("should not deliver obsolete output")} catch is CancellationError {}
        let s=try store.current()
        XCTAssertEqual(s.used,600)
        XCTAssertEqual(s.held,0)
    }
    #endif
    private func period(_ when:String)->Date {ISO8601DateFormatter().date(from:when)!}
    func testChargeIncludesThinkingOnlyOnce() throws {
        typealias Receipt=HeliumMeter.Receipt
        for count in [33,44] {
            let bytes=Data("""
            {"usageMetadata":{"promptTokenCount":25,"candidatesTokenCount":8,"thoughtsTokenCount":11,"totalTokenCount":\(count)}}
            """.utf8)
            let usage=try XCTUnwrap(Receipt(from:bytes))
            XCTAssertEqual(usage.output,19)
            XCTAssertEqual(usage.input,25)
            XCTAssertEqual(usage.cost,360)
        }
        for text in ["{}", #"{"usageMetadata":{"totalTokenCount":1,"promptTokenCount":-1}}"#,
                     #"{"usageMetadata":{"totalTokenCount":10,"promptTokenCount":25}}"#] {
            XCTAssertNil(Receipt(from:Data(text.utf8)))
        }
    }
    func testBudgetBoundaryAndNewPeriod() throws {
        let at=HeliumMeter.Period(period("2027-01-01T07:59:59Z"))
        let next=HeliumMeter.Period(period("2027-01-01T08:00:00Z"))
        XCTAssertEqual(at.month,202612)
        XCTAssertEqual(next.month,202701)
        var ledger=HeliumMeter.Totals(at,limitCents:31)
        XCTAssertEqual(ledger.limit,20000)
        let t=try ledger.reserve(bytes:500,maxOutput:384,auto:true,rewrite:false)
        XCTAssertThrowsError(try ledger.reserve(bytes:500,maxOutput:384,auto:true,rewrite:false))
        ledger.settle(t,usage:nil,unbilled:true)
        XCTAssertEqual(ledger.used,0)
        let u=try ledger.reserve(bytes:500,maxOutput:384,auto:false,rewrite:true)
        ledger.settle(u,usage:nil)
        ledger.settle(u,usage:nil)
        XCTAssertEqual(ledger.used,u.reserve)
        XCTAssertEqual(ledger.starts,2)
        XCTAssertEqual(ledger.automatics,1)
        XCTAssertEqual(ledger.rewrites,1)
        try ledger.nextPeriod(next,limitCents:31)
        ledger.settle(t,usage:nil)
        XCTAssertEqual(ledger.used,0)
        XCTAssertEqual(ledger.limit,620000)
        XCTAssertThrowsError(try ledger.nextPeriod(at,limitCents:31))
    }
    #if targetEnvironment(simulator)
    func testTwoReadersShareReceiptsAndCannotDoubleSettle() throws {
        let service="suiyi-test-usage-"+UUID().uuidString
        defer {
            let q:[String:Any]=[kSecClass as String:kSecClassGenericPassword,kSecAttrService as String:service]
            SecItemDelete(q as CFDictionary)
        }
        let instant=period("2027-05-02T19:20:00Z")
        let a=HeliumMeter.Storage(service:service)
        let b=HeliumMeter.Storage(service:service)
        let receipt=try XCTUnwrap(HeliumMeter.Receipt(from:Data(#"{"usageMetadata":{"promptTokenCount":180,"totalTokenCount":200}}"#.utf8)))
        let n=try a.begin(bytes:800,maxOutput:512,auto:false,rewrite:true,at:instant)
        let k=try b.begin(bytes:550,maxOutput:384,auto:true,rewrite:false,at:instant)
        XCTAssertEqual(try a.current(at:instant).held,n.reserve+k.reserve)
        a.finish(k,usage:receipt,at:instant)
        b.finish(k,usage:receipt,at:instant)
        b.finish(n,usage:nil,unbilled:true,at:instant)
        let current=try a.current(at:instant)
        XCTAssertEqual(current.used,840)
        XCTAssertEqual(current.held,0)
        XCTAssertEqual(current.starts,2)
        XCTAssertEqual(current.rewrites,1)
        // A stale process cannot update a row after another has changed it.
        var query:[String:Any]=[kSecClass as String:kSecClassGenericPassword,
                                kSecAttrService as String:service,kSecAttrAccount as String:"standard",
                                kSecReturnAttributes as String:true]
        var attrs:CFTypeRef?
        XCTAssertEqual(SecItemCopyMatching(query as CFDictionary,&attrs),errSecSuccess)
        let oldLabel=try XCTUnwrap((attrs as? [String:Any])?[kSecAttrLabel as String] as? String)
        query.removeValue(forKey:kSecReturnAttributes as String)
        query[kSecAttrLabel as String]=oldLabel
        DispatchQueue.concurrentPerform(iterations:2) { i in
            let m=(i==0 ? a:b)
            for _ in 0..<5 {
                guard let t=try? m.begin(bytes:500,maxOutput:384,auto:true,rewrite:false,at:instant) else {XCTFail("reservation failed");return}
                m.finish(t,usage:receipt,at:instant)
            }
        }
        XCTAssertEqual(SecItemUpdate(query as CFDictionary,[kSecAttrLabel as String:"stale"] as CFDictionary),errSecItemNotFound)
        let end=try a.current(at:instant)
        XCTAssertEqual(end.starts,12)
        XCTAssertEqual(end.used,11*840)
        XCTAssertEqual(end.held,0)
        let encoding=try JSONEncoder().encode(end)
        XCTAssertLessThan(encoding.count,700)
    }
    #endif
    func testStrictEnglishWireFormatAndMoney() throws {
        let job=Job(mode:.translate,engine:.helium,language:.english,tone:.social,draft:"就为了省3块，我又花了80块。")
        let key="example-not-a-real-key"
        let request=try Cloud.request(job,key:key)
        let body=try XCTUnwrap(request.httpBody)
        XCTAssertFalse(String(decoding:body,as:UTF8.self).contains(key))
        let root=try XCTUnwrap(JSONSerialization.jsonObject(with:body) as? [String:Any])
        let config=try XCTUnwrap(root["generationConfig"] as? [String:Any])
        XCTAssertNil(config["responseJsonSchema"])
        XCTAssertEqual(config["responseMimeType"] as? String,"application/json")
        XCTAssertFalse(job.transportInstruction.contains(job.draft))
        XCTAssertLessThan(job.transportInstruction.utf8.count, job.instruction.utf8.count)
        func decode(_ string:String)throws->[Suggestion]{try Cloud.parse(Data(string.utf8),for:job)}
        for s in [#"{"en":"I spent 80 to save 3."}"#,#"{"translation":"I spent 80 to save 3."}"#,#""I spent 80 to save 3.""#] {
            XCTAssertEqual(try decode(s).first?.text,"I spent 80 to save 3.")
        }
        for s in [#"{"en":"Spent 80 to save 3 bucks."}"#,#"{"en":"Cost $80."}"#,#"{"en":"Wrong","other":"x"}"#,#"["first","second"]"#,"arbitrary text","{}"] {
            XCTAssertThrowsError(try decode(s))
        }
        var rewrite=job;rewrite.previousTranslation="Classic me."
        XCTAssertEqual(try Cloud.parse(Data(#"["One","Two"]"#.utf8),for:rewrite).count,2)
        let order=Job(mode:.translate,engine:.helium,language:.english,tone:.social,draft:"请查订单 B27，运费 $2。")
        XCTAssertThrowsError(try Cloud.parse(Data(#"{"en":"Check C85, shipping is $2."}"#.utf8),for:order))
    }
    func testAutomaticCapPreservesExplicitConfirmation() {
        var gate=TranslationCadence()
        let j=Job(mode:.translate,engine:.helium,language:.english,tone:.social,draft:"明天有空吗？")
        XCTAssertNil(gate.plan(for:j,provisional:true,deliberate:true,deleting:false).delay)
        XCTAssertEqual(gate.plan(for:j,provisional:false,deliberate:false,deleting:false).delay,160)
        gate.startedAutomatically()
        XCTAssertGreaterThan(gate.plan(for:j,provisional:false,deliberate:false,deleting:true).delay!,1000)
        gate.startedAutomatically()
        XCTAssertNil(gate.plan(for:j,provisional:false,deliberate:false,deleting:false).delay)
        XCTAssertEqual(gate.plan(for:j,provisional:false,deliberate:true,deleting:false).delay,0)
    }
    func testPauseLearnedWithinDraftOnly(){
        let j=Job(mode:.translate,engine:.helium,language:.english,tone:.social,draft:"我今天想早点回家")
        var gate=TranslationCadence()
        gate.observed(provisional:false,now:10)
        gate.observed(provisional:true,now:10.91)
        gate.observed(provisional:true,now:10.98)
        XCTAssertGreaterThan(gate.plan(for:j,provisional:false,deliberate:false,deleting:false).delay!,900)
        XCTAssertEqual(gate.plan(for:j,provisional:false,deliberate:true,deleting:false).delay,0)
        XCTAssertEqual(TranslationCadence().plan(for:j,provisional:false,deliberate:false,deleting:false).delay,540)
    }
    @MainActor func testSamePrefixAndLocalNeverWritesOrLeaks() async throws {
        let l=LiveEnglish()
        var sent=0,done=[String]()
        l.present={done.append($0);return true}
        l.previewDevice={_ in "Preview"}
        let j=Job(mode:.translate,engine:.helium,language:.english,tone:.social,draft:"周末去附近看看")
        let provider:(Job) async throws->[Suggestion]={ _ in
            sent+=1;return [.init(text:"Final",meaning:"")]
        }
        l.refresh(j,provisional:false,provider:provider)
        try await Task.sleep(for:.milliseconds(80))
        l.refresh(j,provisional:true,provider:provider)
        try await Task.sleep(for:.milliseconds(750))
        XCTAssertEqual(sent,0)
        XCTAssertEqual(l.localPreview,"Preview")
        XCTAssertTrue(l.confirmationOnly)
        XCTAssertFalse(l.ready)
        XCTAssertTrue(done.isEmpty)
        l.refresh(j,provisional:false,immediate:true,provider:provider)
        for _ in 0..<40 where !l.ready {try await Task.sleep(for:.milliseconds(10))}
        XCTAssertEqual(done,["Final"])
        XCTAssertEqual(sent,1)
        XCTAssertNil(l.localPreview)
        l.stop()
    }
    @MainActor func testLateLocalPreviewCanNeverReplaceAResult() async throws {
        let l=LiveEnglish()
        var delayed:CheckedContinuation<String,Never>?
        l.previewDevice={_ in await withCheckedContinuation {delayed=$0}}
        let j=Job(mode:.translate,engine:.helium,language:.english,tone:.social,draft:"周末去附近看看")
        let provider:(Job) async throws->[Suggestion]={_ in [.init(text:"Final",meaning:"")]}
        l.refresh(j,provisional:true,provider:provider)
        for _ in 0..<120 where delayed == nil {try await Task.sleep(for:.milliseconds(10))}
        let task=try XCTUnwrap(delayed)
        l.refresh(j,provisional:false,immediate:true,provider:provider)
        for _ in 0..<40 where !l.ready {try await Task.sleep(for:.milliseconds(10))}
        task.resume(returning:"Do not display")
        try await Task.sleep(for:.milliseconds(15))
        XCTAssertEqual(l.text,"Final");XCTAssertNil(l.localPreview)
    }
}
