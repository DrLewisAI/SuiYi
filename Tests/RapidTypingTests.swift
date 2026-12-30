// New, fixed, non-personal replay for everyday Chinese. The model never sees
// the intended reading, the expected string or the simulated hand position.
import XCTest
@testable import SuiYi

@MainActor final class RapidTypingTests:XCTestCase {
    private let corpus="""
    刚看到你发的照片 gangkandaonifadezhaopian
    我今天不加班 wojintianbujiaban
    别忘了带身份证 biewangledaishenfenzheng
    等车的时候给我回个电话 dengchedeshihougeiwohuigedianhua
    过两天再看吧 guoliangtianzaikanba
    你到楼下了吗 nidaolouxialema
    我在门口等车 wozaimenkoudengche
    到了给我说一声 daolegeiwoshuoyisheng
    这也太巧了吧 zheyetaiqiaoleba
    我差点没赶上 wochadianmeiganshang
    上班路上买杯咖啡 shangbanlushangmaibeikafei
    我们晚上吃火锅吧 womenwanshangchihuoguoba
    这周五可以吗 zhezhouwukeyima
    要不要一起去爬山 yaobuyaoyiqiqupashan
    这边信号不太好 zhebianxinhaobutaihao
    一会见面再说 yihuijianmianzaishuo
    路上有点堵车 lushangyoudianduche
    还没找到停车位 haimeizhaodaotingchewei
    下午我去接孩子 xiawuwoqujiehaizi
    能不能帮忙买个东西 nengbunengbangmangmaigedongxi
    我先去拿个快递 woxianqunagekuaidi
    别等我吃饭了 biedengwochifanle
    请帮忙查一下物流 qingbangmangchayixiawuliu
    货已经发出去了吗 huoyijingfachuqulema
    现在还有现货吗 xianzaihaiyouxianhuoma
    收货人写谁的名字 shouhuorenxiesheidemingzi
    今天能开票吗 jintiannengkaipiaoma
    需要先付定金吗 xuyaoxianfudingjinma
    麻烦发一下产品图片 mafanfayixiachanpintupian
    你想要哪个尺寸 nixiangyaonagechicun
    这个颜色卖完了 zhegeyansemaiwanle
    我再确认一下价格 wozaiquerenyixiajiage
    目前还没有消息 muqianhaimeiyouxiaoxi
    下次能不能提前说 xiacinengbunengtiqianshuo
    把文件发到我邮箱 bawenjianfadaowoyouxiang
    方便开个会吗 fangbiankaigehuima
    先把时间定下来 xianbashijiandingxialai
    下午还有别的安排 xiawuhaiyoubiedeanpai
    我们明天见面聊 womenmingtianjianmianliao
    这个问题我来解决 zhegewentiwolaijiejue
    能发下会议链接吗 nengfaxiahuiyilianjiema
    我明天上午再回复 womingtianshangwuzaihuifu
    资料放在桌上了 ziliaofangzaizhuoshangle
    我先把表格填一下 woxianbabiaogetianyixia
    名字怎么写 mingzizenmexie
    我觉得很有道理 wojuedehenyoudaoli
    你这个办法真不错 nizhegebanfazhenbucuo
    没想到这么容易 meixiangdaozhemerongyi
    我以为只有我这样 woyiweizhiyouwozheyang
    也就几分钟 yejiujifenzhong
    你学得挺快的 nixuedetingkuaide
    真的笑死我了 zhendexiaosiwole
    看了好几遍 kanlehaojibian
    怎么会有这种事 zenmehuiyouzhezhongshi
    有点期待了 youdianqidaile
    太让人意外了 tairangrenyiwaile
    这两个版本有什么区别 zhelianggebanbenyoushenmequbie
    刚更新完 ganggengxinwan
    怎么打开这个页面 zenmedakaizhegeyemian
    我这里还是不行 wozhelihaishibuxing
    刚试了一下新功能 gangshileyixiaxingongneng
    这个工具太方便了 zhegegongjutaifangbianle
    刚才手机没电了 gangcaishoujimeidianle
    我明天早点出发 womingtianzaodianchufa
    """
    private struct Generator {
        var state:UInt64=0x5a8cb730
        mutating func number()->Double {
            state=state &* 6364136223846793005 &+ 1442695040888963407
            return (Double(state>>32)+0.5)/4294967296
        }
        mutating func jitter()->Double {
            sqrt(-2*log(number()))*cos(Double.pi*2*number())
        }
    }
    struct Tap {
        let c:Character
        let dx:Double
        let dy:Double
        init(_ a:Character,_ x:Double=0,_ y:Double=0) {c=a;dx=x;dy=y}
    }
    func testNewTraces() {
        let lines=corpus.split(separator:"\n")
        XCTAssertEqual(lines.count,64)
        let c=Composer()
        c.phoneDictionary=nil
        c.networkAllowed={false}
        var text=""
        c.insert={text+=$0}
        let rows=["qwertyuiop","asdfghjkl","zxcvbnm"].map(Array.init)
        let first=[0.0,0.5,1.5]
        var rng=Generator()
        for mode in 0..<8 {
            c.usePhoneLearning(PhoneLearning())
            for (index,item) in lines.enumerated() {
                let fields=item.split(separator:" ")
                XCTAssertEqual(fields.count,2)
                let input=fields[1]
                let pos=Int(rng.number()*Double(input.count-2))+1
                let direction=index/8%2==0 ? 1.0:-1.0
                var taps=[Tap]()
                for (j,ch) in input.enumerated() {
                    let y=rows.firstIndex{$0.contains(ch)}!
                    let x=rows[y].firstIndex(of:ch)!
                    if mode==3 || mode==4 {
                        let at=(pos+input.count/2)%input.count
                        if j==at {
                            let inc=(x==0 || (x+1<rows[y].count && direction>0)) ? 1:-1
                            taps.append(.init(rows[y][x+inc],-Double(inc)*(0.29+0.19*rng.number()),0))
                        } else {taps.append(.init(ch))}
                    } else if mode>=6 {
                        let center=Double(x)+first[y]+0.5
                        let dx=mode==6 ? 0.16*direction : (center<5 ? 0.13:-0.13)
                        let a=center+dx+0.23*rng.jitter(), b=Double(y)+0.55+0.195*rng.jitter()
                        let yy=max(0,min(2,Int(floor(b))))
                        let xx=max(0,min(rows[yy].count-1,Int(floor(a-first[yy]))))
                        taps.append(Tap(rows[yy][xx],a-first[yy]-0.5-Double(xx),b-Double(yy)-0.5))
                    } else { taps.append(.init(ch)) }
                }
                if mode==1 || mode==4 {taps.remove(at:pos)}
                if mode==2 {taps.swapAt(pos,pos+1)}
                if mode==5 {taps.insert(taps[pos],at:pos)}
                _=c.leavePhoneDocument()
                text=""
                for t in taps {c.typePhoneLetter(String(t.c),dx:t.dx,dy:t.dy)}
                XCTAssertTrue(text.isEmpty)
                let prediction=c.phoneSpaceCorrection?.word ?? c.candidates.first?.text
                let top3=([c.phoneCorrection?.word].compactMap{$0}+c.candidates.prefix(c.phoneCorrection==nil ? 3:2).map(\.text))
                c.space()
                let raw=String(taps.map(\.c))
                print("SYNEW|\(mode)|\(index)|\(fields[0])|\(raw)|\(text)|\(top3.contains(String(fields[0])) ? 1:0)|\(prediction==text ? 1:0)")
            }
        }
    }

    /// Zero-offset replay inputs that the old confidence gates withheld.
    /// Apple's Pinyin and the new gates both pick the target from context.
    func testNeighborCenterContextCorrection() {
        let cases=[("吃饭了吗","chiganlema"),("下雨了记得带伞","xiayulejudedaisan"),
                   ("好久不见","haojiunujian"),("已经到了","yijinhdaole"),
                   ("我刚才在开车","wogangcaizaikaoche"),("我去接你吧","woqujiwniba"),
                   ("有时间吗","toushijianma"),("我在楼下等你","wozailouxiafengni"),
                   ("我现在不方便","woxianzaibufangnian"),("通知","rongzhi"),
                   ("早餐","zaican"),("晚点联系","wanduanlianxi"),("太好了","taigaole"),
                   ("没关系","meiguanci"),("晚上吃什么","wanshangchushenme"),
                   ("好不好","haonuhao"),("没听清","meitinqing"),
                   ("最近怎么样","zuijinzenmeang")]
        for (goal,raw) in cases {
            let c=Composer()
            c.phoneDictionary=nil
            c.networkAllowed={false}
            var text=""
            c.insert={text+=$0}
            c.usePhoneLearning(PhoneLearning())
            for ch in raw { c.typePhoneLetter(String(ch),dx:0,dy:0) }
            c.space()
            XCTAssertEqual(text,goal,raw)
        }
    }



    /// strongEvidence hints now pass the automatic Space gate when they
    /// replace an equal-length rival with non-negative, non-worse grammar.
    /// These four 601 replay variants previously picked the rival phrase.
    func testStrongEvidenceGrammarGate() {
        let cases=[("键盘用起来很顺手","jianpanyongqilaihenshunsou",-1,0.0),
                   ("通知","rongzhi",0,0.435),
                   ("休息","xiuci",3,-0.435),
                   ("太好了","taigaole",3,0.435)]
        for (goal,raw,index,offset) in cases {
            let c=Composer()
            c.phoneDictionary=nil
            c.networkAllowed={false}
            var text=""
            c.insert={text+=$0}
            c.usePhoneLearning(PhoneLearning())
            for (i,ch) in raw.enumerated() {
                c.typePhoneLetter(String(ch),dx:i==index ? offset:0,dy:0)
            }
            c.space()
            XCTAssertEqual(text,goal,raw)
        }
    }
}
