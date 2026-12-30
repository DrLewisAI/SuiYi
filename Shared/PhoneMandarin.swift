#if os(iOS) && SUIYI_RIME
import Foundation

/// Local grammatical ties between homophones. Only consumes a Chinese
/// preview made from the same spelling. No inspection of the host text.
/// Keep the original candidate selectable, including valid alternate senses.
enum PhoneMandarin {
    private static let people=["我","你","他","她","我们","你们","他们","她们","大家","别人","对方"]
    private static let time=["以后","之后","过会","一会","一会儿","等会","等会儿","晚点","稍后","回头","下次","回来","回家",
        "明天","明早","明晚","后天","今晚","这周","下周","下个月","明年","周末","早上","上午","中午","下午","晚上",
        "周一","周二","周三","周四","周五","周六","周日","到了","完了","好了","结束","下班","有空","有时间"]
    private static let actions=["告诉","商量","讨论","研究","联系","找","回复","通知","说","聊","谈","发给","安排","确认",
        "核对","解决","决定","试试","试一试","想想","检查","处理","考虑","问","约","过来","回来","打电话","看一下"]
    private static let degree=["挺","很","非常","有点","太","真","特别","比较","这么","那么"]
    private static let verbs=Set("说讲做写答问猜唱画聊")
    static func isQuestionStem(_ text:Substring)->Bool {
        guard text.count>=3,
              !["往","在","去","到","喜欢","从","说","找","回","向","住","是","吗","哪","那"].contains(where:text.hasSuffix) else {return false}
        if ["好","可以","行","有空","有时间","方便","了","有货","一起","忙","合适","有问题"].contains(where:text.hasSuffix) {
            return true
        }
        let modal=["可以","方便","能帮","请问"].contains(where:text.contains)
        return modal && ["换","确认","发货","看看","过来","联系","回复","安排","退","取","改","参加","处理"].contains(where:text.hasSuffix)
    }
    static func protectsTime(_ text:String,over other:String)->Bool {
        let changed=zip(text,other).prefix(while:{$0==$1}).count
        guard let i=text.indices.dropFirst(changed).first else{return false}
        let next=text.index(after:i)
        let prefix=text[..<next]
        return time.contains(where:prefix.hasSuffix) && text[next...].hasPrefix("先")
    }
    static func refine(_ text:String,spelling:String)->String? {
        guard text.count>=4,spelling.utf8.count>=8,
              text.unicodeScalars.allSatisfy(LiveEnglish.isHan) else{return nil}
        var next=text
        func tail(_ original:String,_ replacement:String,_ test:(Substring)->Bool) {
            guard next.hasSuffix(original) else {return}
            let start=next.dropLast(original.count)
            if test(start) {next=String(start)+replacement}
        }
        if let i=next.lastIndex(of:"线"),time.contains(where:next[..<i].hasSuffix) {
            let right=next[next.index(after:i)...]
            if ["去","回","发","做","处理","看看","联系","问","聊","说","这样","把","不","让","给"].contains(where:right.hasPrefix) {
                next.replaceSubrange(i...i,with:"先")
            }
        }
        tail("受到了吗","收到了吗"){prefix in
            ["文件","数据","信息","照片","图片","资料","发票","货物","快递","材料","邮件","消息","验证码","链接","款","单据"].contains(where:prefix.hasSuffix)
        }
        // A polite request for a single field uses the verbal softener.
        // Explicit list markers and enumerations keep 以下.
        if let m=next.range(of:"以下",options:.backwards),
           ["请","麻烦","劳烦","方便","帮忙","帮我","可以","能否"].contains(where:next.contains),
           ["确认","提供","查","发","告诉","核对","查看","留","填","补充"].contains(where:next[..<m.lowerBound].hasSuffix),
           ["地址","时间","订单号","单号","货号","运费","价格","数量","链接","电话","邮箱","尺寸","进度"].contains(String(next[m.upperBound...])) {
            next.replaceSubrange(m,with:"一下")
        }
        if spelling.contains("zai") {
            // A later action vs. an action already in progress. Location
            // phrases and explicit durations retain their original reading.
            if let i=next.lastIndex(of:"在") {
                let left=next[..<i],right=next[next.index(after:i)...]
                if !left.hasSuffix("正") && !left.hasSuffix("现") &&
                    ((time.contains(where:left.hasSuffix) && actions.contains(where:right.hasPrefix)) ||
                     (people.contains(where:left.hasSuffix) &&
                      ["对一下","看一遍","说一遍","问一次","试一次","确认一遍"].contains(where:right.hasPrefix))) {
                    next.replaceSubrange(i...i,with:"再")
                }
            }
            if let marker=next.range(of:"再等",options:.backwards) {
                let left=next[..<marker.lowerBound],right=next[marker.upperBound...]
                if (people.contains(where:left.hasSuffix) || ["一直","都","还"].contains(where:left.hasSuffix)),
                   let person=people.first(where:right.hasPrefix),
                   ["回","发","接","下班","过来","上线","到家","出发"].contains(where:right.dropFirst(person.count).hasPrefix) {
                    next.replaceSubrange(marker,with:"在等")
                }
            }
            tail("在实施","再试试"){p in
                guard let who=people.first(where:p.hasPrefix) else {return false}
                return ["过会","等会儿","一会儿","晚点","稍后","回头"].contains(String(p.dropFirst(who.count)))
            }
        }
        tail("一生","一声"){prefix in
            if ["通知","吱","喊","叫","说","问","回","应","提醒","打个招呼"].contains(where:prefix.hasSuffix) {return true}
            guard let who=people.first(where:prefix.hasSuffix) else{return false}
            return ["告诉","通知","跟","提醒","叫","喊","问"].contains(where:prefix.dropLast(who.count).hasSuffix)
        }
        tail("把","吧"){prefix in
            guard let person=people.first(where:prefix.hasSuffix) else{return false}
            return ["等","帮","找","问","联系","陪","告诉","通知","回复","交给","发给","留给","转给","给"].contains(where:prefix.dropLast(person.count).hasSuffix)
        }
        tail("的同时","的同事"){prefix in
            guard let who=people.first(where:prefix.hasSuffix) else{return false}
            return ["转交给","发给","找","转给","告诉","联系","这是","那是","交给","麻烦"].contains(where:prefix.dropLast(who.count).hasSuffix)
        }
        tail("眼色","颜色"){prefix in ["换个","换种","换一个","换成别的","其他","哪种","有几种"].contains(where:prefix.hasSuffix)}
        if let j=next.range(of:"买账"),next.count>=5,
           ["票","卡","纸","照片","桌子","地图","车票","机票","门票","电影票"].contains(where:next[j.upperBound...].hasSuffix),
           !next[j.upperBound...].hasPrefix("单") {next.replaceSubrange(j,with:"买张")}
        if spelling.contains("kuai"), !spelling.contains("hui"), next.hasSuffix("了"),
           let j=next.lastIndex(of:"会"), !next[next.index(after:j)...].hasPrefix("计"),
           !next[next.index(after:j)...].hasPrefix("稽"), !next[..<j].hasSuffix("财") {
            next.replaceSubrange(j...j,with:"快")
        }
        tail("快乐","快了"){prefix in
            guard let word=degree.first(where:prefix.hasSuffix) else{return false}
            var subject=prefix.dropLast(word.count)
            if subject.last=="也" {subject=subject.dropLast()}
            return ["这","那个","这个","速度","反应","处理","回复","发货","更新","上传","下载"].contains(where:subject.hasSuffix)
        }
        if let i=next.lastIndex(of:"听"),
           ["有趣","实用","有意思","方便","好用","不错","漂亮","划算"].contains(String(next[next.index(after:i)...])),
           ["事情","想法","办法","感觉","东西","地方","设计","计划","工具","话题","价格","方案","软件","看着"].contains(where:next[..<i].hasSuffix) {
            next.replaceSubrange(i...i,with:"挺")
        }
        if let marker=next.range(of:"房哪",options:.backwards),
           ["行李","衣服","书包","东西","钥匙","快递","手机","电脑","背包","雨伞","鞋子","文件"].contains(where:next[..<marker.lowerBound].hasSuffix),
           ["里","儿","了","边"].contains(String(next[marker.upperBound...])) {
            next.replaceSubrange(marker,with:"放哪")
        }
        tail("的有道理","得有道理"){p in p.last.map{verbs.contains($0)} ?? false}
        return next==text ? nil:next
    }
}
#endif
