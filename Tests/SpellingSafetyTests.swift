import XCTest
@testable import SuiYi

@MainActor final class SpellingSafetyTests: XCTestCase {
    func testProtectLiteralSpelling() throws {
        // Compare with the same unmodified Rime reading. Homophones like
        // 在 / 再 must not be counted as an inserted h or a changed key.
        let engine = try XCTUnwrap(RimeInput())
        for pinyin in ["wogangcaisouleyixia","keyizaisouyici","woxiangheshui","wojintianhenkaixin"] {
            let baseline = try XCTUnwrap(engine.resolvePreview(pinyin))
            let c=Composer()
            c.phoneDictionary=nil
            c.networkAllowed={false}
            c.usePhoneLearning(PhoneLearning())
            var answer=""
            c.insert={answer+=$0}
            for key in pinyin { c.typePhoneLetter(String(key),dx:0,dy:0) }
            XCTAssertNil(c.phoneSpaceCorrection, pinyin)
            c.space()
            XCTAssertEqual(answer,baseline,pinyin)
            if pinyin.contains("sou") { XCTAssertTrue(answer.contains("搜"),pinyin) }
        }
    }

    func testDoNotInventAnotherEdit() {
        XCTAssertFalse(SpellingAgreement.supportsMissingH("sou",replacement:"shou", original:"搜",proposed:"手"))
        XCTAssertFalse(SpellingAgreement.supportsMissingH("woshihao",replacement:"woshihhao",original:"这是个例子",proposed:"这是个句子"))
    }
}
