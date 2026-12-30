// This file also builds unchanged against 1.3. All training occurs in
// disposable touch profiles, with no word/dictionary samples at all.
import XCTest
@testable import SuiYi

@MainActor final class HabitReplayTests:XCTestCase {
    private let examples="""
    地址 dizhi
    今天 jintian
    出门 chumen
    价格 jiage
    还是 haishi
    晚饭 wanfan
    学校 xuexiao
    确定 queding
    时间 shijian
    准备 zhunbei
    周末 zhoumo
    更新 gengxin
    消息 xiaoxi
    文件 wenjian
    打开 dakai
    手机 shouji
    什么时候 shenmeshihou
    刚到家 gangdaojia
    没关系 meiguanxi
    看一下 kanyixia
    知道了 zhidaole
    没有问题 meiyouwenti
    有时间吗 youshijianma
    我没听懂 womeitingdong
    有点麻烦 youdianmafan
    看到了吗 kandaolema
    在家吗 zaijiama
    小心一点 xiaoxinyidian
    生日快乐 shengrikuaile
    真的很棒 zhendehenbang
    你说什么 nishuoshenme
    谢谢大家 xiexiedajia
    等你回来 dengnihuilai
    一会儿见 yihuierjian
    你几点到 nijidiandao
    明天几点见 mingtianjidianjian
    还在路上 haizailushang
    发生什么了 fashengshenmele
    这个还不错 zhegehaibucuo
    我也不知道 woyebuzhidao
    能帮我看下吗 nengbangwokanxiama
    我们明天见 womenmingtianjian
    路上注意安全 lushangzhuyianquan
    我来帮你吧 wolaibangniba
    今天早点休息 jintianzaodianxiuxi
    你什么时候到 nishenmeshihoudao
    我们周末再去 womenzhoumozaiqu
    谢谢你的帮助 xiexienidebangzhu
    """
    @MainActor private struct Repetition {
        let from:UInt8
        let target:UInt8
        let dx:Double
        let dy:Double
        func train(count:Int) -> PhoneLearning {
            let touch=AdaptiveTouch()
            let memory=PhoneLearning()
            for j in 0..<count {
                let t=Double(j)+10
                let first=touch.tap(from,index:0,prefix:10+j,dx:dx,dy:dy,manual:nil,now:t)
                precondition(first.letter==from)
                touch.erased(index:0,now:t+0.10)
                let key=touch.tap(target,index:0,prefix:10+j,dx:0.03,dy:0.01,manual:nil,now:t+0.21)
                precondition(key.letter==target)
                touch.confirm(String(UnicodeScalar(target)),using:memory,now:t+0.32)
            }
            precondition(memory.count==0)
            return memory
        }
    }
    func testFixedFingerHabits(){
        let rows=["qwertyuiop","asdfghjkl","zxcvbnm"].map{Array($0.utf8)}
        let c=Composer()
        var text=""
        c.phoneDictionary=nil;c.insert={text+=$0};c.networkAllowed={false}
        let corpus=examples.split(separator:"\n")
        XCTAssertEqual(corpus.count,48)
        for (i,item) in corpus.enumerated() {
            let cells=item.split(separator:" ")
            let expected=String(cells[0])
            let code=Array(cells[1].utf8)
            for scene in 0..<8 {
                let pos=(i*17+scene*13+3)%code.count
                let key=code[pos]
                let y=rows.firstIndex{$0.contains(key)}!,x=rows[y].firstIndex(of:key)!
                let d=(x==0 || (x+1<rows[y].count && scene%2==0)) ? 1:-1
                let other=rows[y][x+d]
                let amount=[0.28,0.31,0.34,0.38,0.4,0.44,0.02,0.3][scene]
                let slip=Repetition(from:other,target:key,dx:-0.445*Double(d),dy:0.01)
                // The last two samples are intact inputs, including one
                // testing whether the very same key is still usable.
                let clean=scene>=6
                let pressed=clean ? key:other
                let train=clean ? Repetition(from:key,target:other,dx:0.445*Double(d),dy:0.01):slip
                var raw=code;raw[pos]=pressed
                for count in [0,2,5] {
                    _=c.leavePhoneDocument()
                    c.usePhoneLearning(train.train(count:count))
                    text=""
                    for (index,k) in raw.enumerated(){
                        let x=index==pos ? (clean ? 1.0:-1.0)*Double(d)*amount : 0
                        c.typePhoneLetter(String(UnicodeScalar(k)),dx:x,dy:0)
                    }
                    let actual=c.roman
                    let top=c.phoneSpaceCorrection?.word ?? c.candidates.first?.text ?? ""
                    var visible=c.candidates.map(\.text)
                    if let hint=c.phoneCorrection {
                        visible.removeAll{$0==hint.word}
                        visible.insert(hint.word,at:c.phoneSpaceCorrection != nil ? 0:min(1,visible.count))
                    }
                    c.space()
                    XCTAssertEqual(actual,String(decoding:raw,as:UTF8.self))
                    print("SYHABIT|\(i)|\(scene)|\(count)|\(actual)|\(expected)|\(text)|\(top)|\(visible.prefix(3).contains(expected) ? 1:0)")
                }
            }
        }
    }
}
