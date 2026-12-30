import Foundation
import XCTest
@testable import SuiYi

@MainActor final class PilotTests:XCTestCase {
    func testSelectedPhrasesOnly() throws {
        let data=try PropertyListSerialization.data(fromPropertyList:[
            ["shortcut":"yz","phrase":"已转交客服"],
            ["shortcut":"yx","phrase":"private@example.invalid"],
            ["shortcut":"dh","phrase":"12345678"],
            ["shortcut":"a","phrase":"不能使用"]
        ],format:.xml,options:0)
        let imported=try LexiconImport.apple(data)
        XCTAssertEqual(imported.words.count,1)
        XCTAssertEqual(imported.words.first?.word,"已转交客服")
        XCTAssertEqual(imported.words.first?.spelling,"yz")
    }
    func testPaletteAndEmojiBoundaries() {
        XCTAssertEqual(Set(LookPreferences.symbols).count,LookPreferences.symbols.count)
        for emoji in LookPreferences.symbols {XCTAssertTrue(LookPreferences.emoji(emoji),emoji)}
        for code in ["2","hi","🤗🤗","英语","", "xy@example.invalid"] {XCTAssertFalse(LookPreferences.emoji(code))}
        XCTAssertTrue(LookPreferences.emoji("👩🏽‍💻"))
        XCTAssertEqual(KeyboardLook.ordered(["🔥","❤️"],["❤️","📦"],["📦","😅"]),["🔥","❤️","📦","😅"])
        for color in [0,0xffffff,0x7f7f7f,0xff0000,0xff00,0x1111,0x143af3] {
            var custom=LookPreferences()
            custom.skin = .custom;custom.custom=color
            XCTAssertLessThan(LookPreferences.luminance(custom.accent(false)),0.14)
            XCTAssertGreaterThan(LookPreferences.luminance(custom.accent(true)),0.6)
        }
        let m=Composer()
        m.shelf=PersonalShelf(persistent:false)
        for key in "bq" {m.type(String(key))}
        XCTAssertFalse(m.candidates.first?.emojiChoice==true)
        XCTAssertTrue(m.candidates.contains{$0.emojiChoice})
    }

    func testSnippetsAreExplicitFrequencyRankedAndNeverLearned() throws {
        let a=QuickEntry(kind:.email,label:"工作邮箱",code:"yx",value:"one@example.invalid")
        let b=QuickEntry(kind:.email,label:"备用邮箱",code:"yx",value:"two@example.invalid")
        let shelf=PersonalShelf(persistent:false)
        shelf.apply(StarterProfile(clips:[a,b]))
        let c=Composer(), memory=PatternStore()
        c.expressions=ExpressionSession(memory)
        c.shelf=shelf
        var out=""
        c.insert={out+=$0}
        for k in "yx" {c.type(String(k))}
        XCTAssertNil(c.candidates.first?.quickID)
        XCTAssertFalse(c.candidates.contains{$0.text.contains("example")})
        let item=try XCTUnwrap(c.candidates.first{$0.quickID==b.id})
        c.quickInsertion={_ in false}
        c.accept(item)
        XCTAssertTrue(out.isEmpty)
        XCTAssertEqual(c.roman,"yx")
        c.quickInsertion=nil
        c.accept(item)
        XCTAssertEqual(out,b.value)
        XCTAssertEqual(memory.local.revision,0)
        XCTAssertEqual(shelf.predictions("youxiang").first?.id,b.id)
        XCTAssertNil(c.liveJob)
        c.accept(item)
        XCTAssertEqual(out,b.value)
        out=""
        for k in "yx" {c.type(String(k))}
        c.space()
        XCTAssertFalse(out.contains("@"))
        c.reset()
        c.sensitiveField=true
        for k in "yx"{c.type(String(k))}
        XCTAssertFalse(c.candidates.contains{$0.quickID != nil})
        c.reset()
        c.sensitiveField=false
        c.changeMode(.translate)
        for k in "youxiang" {c.type(String(k))}
        XCTAssertFalse(c.candidates.contains{$0.quickID != nil})
        XCTAssertFalse(c.liveJob?.draft.contains("@") == true)
    }
    func testImportLimitsAndTopics() throws {
        let data=Data("海运\thai yun\t30\n海运 hai yun 8\n报价单,baojiadan,9\n退款,tuikuan,20\n12345678\nfake@example.invalid\n密码 5\n请确认\n".utf8)
        let result=try LexiconImport.parse(data,limit:2)
        XCTAssertEqual(result.words.count,2)
        XCTAssertEqual(result.words.first?.count,38)
        XCTAssertEqual(result.skipped,3)
        XCTAssertEqual(result.merged,1)
        XCTAssertEqual(result.trimmed,2)
        XCTAssertEqual(result.topics.first,"外贸与物流")
        XCTAssertThrowsError(try LexiconImport.parse(Data("SGPU".utf8)))
        XCTAssertThrowsError(try LexiconImport.parse(Data("me@example.invalid".utf8)))
        let shelf=PersonalShelf(persistent:false)
        shelf.apply(StarterProfile(words:result.words,topics:result.topics))
        XCTAssertEqual(shelf.ranked([],raw:"haiyun").first?.text,"海运")
        XCTAssertTrue(shelf.ranked([],raw:"hai").isEmpty)
        XCTAssertEqual(LexiconImport.sounds.count,413)
    }
    func testSGPUBoundsFrequencyAndDeletion() throws {
        var bytes=Data(repeating:0,count:160)
        func set(_ i:Int,_ n:Int){bytes[i]=UInt8(n&255);bytes[i+1]=UInt8(n>>8)}
        bytes.replaceSubrange(0..<4,with:"SGPU".utf8)
        set(16,160);set(56,80);set(60,8);set(64,2);set(68,88);set(72,72);set(76,72)
        set(80,0);set(84,34)
        for pos in [88,122] {
            set(pos,12);set(pos+9,4)
            set(pos+11,try XCTUnwrap(LexiconImport.sounds.firstIndex(of:"hai")))
            set(pos+13,try XCTUnwrap(LexiconImport.sounds.firstIndex(of:"yun")))
            set(pos+15,6);set(pos+17,4)
            bytes.replaceSubrange((pos+19)..<(pos+23),with:"海运".data(using:.utf16LittleEndian)!)
        }
        XCTAssertEqual(try LexiconImport.parse(bytes).words,[SeedWord(spelling:"haiyun",word:"海运",count:24)])
        set(84,0)
        XCTAssertThrowsError(try LexiconImport.parse(bytes))
        set(84,34);set(122+9,60000)
        XCTAssertThrowsError(try LexiconImport.parse(bytes))
        for i in 0..<160 {XCTAssertThrowsError(try LexiconImport.parse(bytes.prefix(i)))}
    }
    func testStyleOptionsAndDraftSeparation(){
        let m=PatternStore()
        var choice=m.options
        choice.writing=WritingSettings(style:.support,compact:true,avoidSlang:true,manual:true)
        m.replaceOptions(choice)
        let a=Job(mode:.translate,engine:.helium,language:.english,tone:.social,draft:"今天给客户跟进物流",writing:m.writing)
        m.replaceOptions(PatternOptions())
        let job=m.prepare(a)
        XCTAssertTrue(job.instruction.contains("退款"))
        XCTAssertTrue(job.instruction.contains("SKU"))
        XCTAssertFalse(job.instruction.contains(a.draft))
        XCTAssertFalse(job.instruction.contains("replying on X"))
        XCTAssertEqual(try? JSONDecoder().decode(PatternOptions.self,from:JSONEncoder().encode(choice)),choice)
        let old=try? JSONDecoder().decode(PatternOptions.self,from:JSONEncoder().encode(PatternOptions()))
        XCTAssertNotNil(old)
        XCTAssertNil(old?.writing)
    }
    func testManualDoesNotTransmitWhileTypingOrChangingModel() async throws {
        let c=Composer()
        c.applyWriting(WritingSettings(style:.trade,manual:true))
        c.enablePhoneTranslation()
        c.networkAllowed={true}
        c.setEngine(.helium);c.changeMode(.translate)
        var requests=0,writes=0
        c.remote={_ in requests+=1;return [Suggestion(text:"Please confirm the lead time.",meaning:"")]}
        c.commitPhone={_,_ in writes+=1;return true}
        c.insertPaste("请确认一下交期")
        c.refreshPhoneLive()
        c.choosePhoneProvider(.deepSeek)
        c.refreshPhoneLive(immediate:true)
        try await Task.sleep(for:.milliseconds(400))
        XCTAssertEqual(requests,0)
        c.primary()
        for _ in 0..<100 where c.phoneLive?.ready != true {try await Task.sleep(for:.milliseconds(20))}
        XCTAssertEqual(requests,1);XCTAssertEqual(writes,0)
        c.primary()
        XCTAssertEqual(writes,1)
        XCTAssertEqual(requests,1)
    }
}
