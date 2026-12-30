// Held separately from model development. All labels and events are synthetic.
// Check both top-one output and whether a reader can still tap the right word.
import Foundation
#if os(iOS)
import XCTest
@testable import SuiYi

@MainActor final class EverydayReplayTests:XCTestCase {
    func testEverydayInput() { EverydayReplay.run() }
}
#endif

@MainActor enum EverydayReplay {
    private static let examples = """
    麻烦再发一次 mafanzaifayici
    那我就放心了 nawojiufangxinle
    我们明早碰面 womenmingzaopengmian
    你先别着急 nixianbiezhaoji
    真没想到会这样 zhenmeixiangdaohuizheyang
    这也太好看了吧 zheyetaihaokanleba
    我一会就来 woyihuijiulai
    回去路上注意安全 huiqulushangzhuyianquan
    还好赶上了 haihaoganshangle
    再让我想想 zairangwoxiangxiang
    帮我留个位置 bangwoliugeweizhi
    到家了说一声 daojialeshuoyisheng
    今天准备吃点什么 jintianzhunbeichidianshenme
    我可能要迟到了 wokenengyaochidaole
    有空一起喝咖啡 youkongyiqihekafei
    你怎么发现的 nizenmefaxiande
    这个真的很有意思 zhegezhendehenyouyisi
    终于等到这一天了 zhongyudengdaozheyitianle
    太让人惊喜了 tairangrenjingxile
    我也是这么觉得的 woyeshizhemejuedede
    这个功能终于有了 zhegegongnengzhongyuyoule
    一开始我还不信 yikaishiwohaibuxin
    这个笑话我听过 zhegexiaohuawotingguo
    我得试试看 wodeishishikan
    别忘了告诉我 biewanglegaosuwo
    看完我就明白了 kanwanwojiumingbaile
    有机会一定去 youjihuiyidingqu
    怎么会这样呢 zenmehuizheyangne
    这个价格能接受 zhegejiagenengjieshou
    包装可以换吗 baozhuangkeyihuanma
    请发我一份报价单 qingfawoyifenbaojiadan
    这个订单我来跟进 zhegedingdanwolaigenjin
    请问还有库存吗 qingwenhaiyoukucunma
    我想确认一下数量 woxiangquerenyixiashuliang
    麻烦提供一下单号 mafantigongyixiadanhao
    现在可以安排发货吗 xianzaikeyianpaifahuoma
    发票已经开好了 fapiaoyijingkaihaole
    运费包含在里面吗 yunfeibaohanzailimianma
    大概什么时候能到 dagaishenmeshihounengdao
    样品今天已经寄出 yangpinjintianyijingjichu
    能不能再便宜一点 nengbunengzaipianyiyidian
    这个问题解决了吗 zhegewentijiejuelema
    地址已经修改了 dizhiyijingxiugaile
    这次麻烦你了 zhecimafannile
    如果有变化通知我 ruguoyoubianhuatongzhiwo
    你先看下这个方案 nixiankanxiazhegefangan
    我明天发给大家 womingtianfageidajia
    能帮我检查一下吗 nengbangwojianchayixiama
    开完会再联系 kaiwanhuizailianxi
    周四下午方便吗 zhousixiawufangbianma
    我们下周再讨论 womenxiazhouzaitaolun
    时间改到明天吧 shijiangaidaomingtianba
    会议提前了半小时 huiyitiqianlebanxiaoshi
    我把资料整理一下 wobaziliaozhengliyixia
    还有几个细节 haiyoujigexijie
    已经收到邮件了 yijingshoudaoyoujianle
    这个版本可以用 zhegebanbenkeyiyong
    你觉得这样行吗 nijuedezheyangxingma
    等下我再确认一下 dengxiawozaiquerenyixia
    这里还需要调整 zhelihaixuyaotiaozheng
    """
    private struct Tap {
        var key:Character
        var dx:Double=0
    }
    private static let rows=["qwertyuiop","asdfghjkl","zxcvbnm"].map(Array.init)
    private static func slip(_ taps:inout [Tap],at j:Int,toRight:Bool) {
        let row=rows.first{$0.contains(taps[j].key)}!
        let x=row.firstIndex(of:taps[j].key)!
        let d = x==0 ? 1 : ((x==row.count-1 || !toRight) ? -1:1)
        taps[j]=Tap(key:row[x+d],dx:Double(-d)*0.425)
    }
    static func run() {
        let c=Composer()
        c.expressions=ExpressionSession(PatternStore(),writes:false)
        #if os(iOS)
        c.phoneDictionary=nil
        #endif
        var host=""
        c.insert={host+=$0}
        c.networkAllowed={false}
        c.remote={_ in preconditionFailure("No provider during local replay")}
        let samples=examples.split(separator:"\n")
        precondition(samples.count==60)
        for (i,line) in samples.enumerated() {
            let row=line.split(separator:" ")
            precondition(row.count==2 && row[1].utf8.allSatisfy{(97...122).contains($0)})
            let literal=row[1].map{Tap(key:$0)}
            let p=(i*229+5)%(literal.count-2)+1
            let q=(p+literal.count/2)%literal.count
            for test in 0..<6 {
                var keys=literal
                switch test {
                case 1:keys.remove(at:p)
                case 2:
                    let j=literal[p].key != literal[p+1].key ? p:p-1
                    keys.swapAt(j,j+1)
                case 3:slip(&keys,at:p,toRight:i%2==0)
                case 4:slip(&keys,at:q,toRight:i%3==0);keys.remove(at:p)
                case 5:keys.insert(literal[p],at:p)
                default:break
                }
                #if os(iOS)
                _=c.leavePhoneDocument()
                #else
                c.reset()
                #endif
                host=""
                for k in keys {
                    #if os(iOS)
                    c.typePhoneLetter(String(k.key),dx:k.dx,dy:0)
                    #else
                    c.type(String(k.key))
                    #endif
                }
                let raw=String(keys.map(\.key))
                precondition(c.roman==raw && host.isEmpty)
                var first=c.candidates.map(\.text)
                #if os(iOS)
                if let hint=c.phoneCorrection {
                    first.removeAll{$0==hint.word}
                    first.insert(hint.word,at:c.phoneSpaceCorrection==nil ? min(1,first.count):0)
                }
                #endif
                c.space()
                print("SYDAILY|\(i)|\(test)|\(row[0])|\(raw)|\(host)|\(first.prefix(3).contains(String(row[0])) ? 1:0)")
            }
        }
    }
}
