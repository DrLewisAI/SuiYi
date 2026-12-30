import XCTest
@testable import SuiYi

@MainActor final class CostReplayTests:XCTestCase {
    func testRealPinyinControls() async throws {
        for (n,gap,read) in [(0,70,0),(1,230,0),(2,150,720),(3,900,0)] {
            var requests=[String](),output=[String]()
            let c=Composer()
            c.enablePhoneTranslation();c.phoneDictionary=nil
            c.setEngine(.helium)
            // The community build starts in manual mode. Exercise automatic
            // dispatch explicitly, without changing the persisted setting.
            c.applyWriting(WritingSettings(manual:false))
            c.networkAllowed={true}
            c.changeMode(.translate)
            c.phoneLive?.local={_ in throw TranslationIssue.needsPack}
            c.remote={job in
                requests.append(job.draft)
                try await Task.sleep(for:.milliseconds(130))
                return [.init(text:"final "+job.draft,meaning:"")]
            }
            c.insert={output.append($0)}
            let words=["wo","jintian","keyi","zaodian","huijia"]
            for (i,chunk) in words.enumerated() {
                if i>0 {try await Task.sleep(for:.milliseconds(gap))}
                for ch in chunk {
                    c.typePhoneLetter(String(ch),dx:0,dy:0)
                    c.refreshPhoneLive()
                    try await Task.sleep(for:.milliseconds(28))
                }
                if read>0 {try await Task.sleep(for:.milliseconds(read))}
                c.space()
                c.refreshPhoneLive()
            }
            XCTAssertTrue(output.isEmpty)
            let text=c.draft
            XCTAssertEqual(text,"我今天可以早点回家")
            try await Task.sleep(for:.milliseconds(100))
            c.space()
            for _ in 0..<200 where output.isEmpty {
                try await Task.sleep(for:.milliseconds(7))
                c.settlePhoneCommit()
            }
            c.settlePhoneCommit()
            XCTAssertEqual(output,["final "+text])
            XCTAssertEqual(requests.filter{$0==text}.count,1)
            XCTAssertEqual(requests.count,1)
            print("PHONEFLOW|\(n)|\(requests.count)|\(text)|\(output.count)")
        }
    }
}
