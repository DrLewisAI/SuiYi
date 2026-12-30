import Foundation

/// Small, editable vocabulary drawn from public terminology and typical
/// work categories. No document paths or dynamically collected messages.
enum WorkVocabulary {
    struct Term {
        let reading:String
        let word:String
        let english:String
        let group:String
    }
    private static let data = """
[外贸与物流]
baojia 报价 quotation
baojiadan 报价单 price quote
zuixiaoqidingliang 最小起订量 minimum order quantity (MOQ)
qidingliang 起订量 minimum order quantity
jiaoqi 交期 lead time
jiaohuoqi 交货期 delivery time
dahuo 大货 bulk order
piliangdingdan 批量订单 bulk order
yangpin 样品 sample
dayang 打样 make a sample
yangpinfei 样品费 sample fee
changjia 厂家 manufacturer
gongyingshang 供应商 supplier
caigou 采购 procurement
xingshifapiao 形式发票 pro forma invoice
shangyefapiao 商业发票 commercial invoice
zhuangxiangdan 装箱单 packing list
tidan 提单 bill of lading
baoguan 报关 customs declaration
qingguan 清关 customs clearance
guanshui 关税 customs duties
yunfei 运费 shipping cost
haiyun 海运 ocean freight
kongyun 空运 air freight
daogang 到港 arrive at the port
mudigang 目的港 port of destination
chuanqi 船期 sailing schedule
fukuanfangshi 付款方式 payment method
dingjin 定金 deposit
weikuan 尾款 remaining balance
zhangqi 账期 payment terms
lianjia 离岸价 free on board (FOB)
chuchangjia 出厂价 factory price
waimao 外贸 international trade
huodai 货代 freight forwarder
[跨境客服]
kuajingdianshang 跨境电商 cross-border e-commerce
shouhou 售后 after-sales support
shouhoufuwu 售后服务 after-sales service
kefu 客服 customer support
dingdan 订单 order
dingdanhao 订单号 order number
wuliu 物流 logistics
wuliuxinxi 物流信息 tracking information
kuaididanhao 快递单号 tracking number
zhuizonghao 追踪号 tracking number
fahuo 发货 ship the order
fahuoshijian 发货时间 dispatch time
xianhuo 现货 in stock
kucun 库存 inventory
quehuo 缺货 out of stock
buhuo 补货 restock
tuihuo 退货 return
tuikuan 退款 refund
huanhuo 换货 exchange
bufa 补发 send a replacement
shenqingtuikuan 申请退款 request a refund
quxiaodingdan 取消订单 cancel the order
shouhuodizhi 收货地址 shipping address
qianshou 签收 confirm receipt
baoxiu 保修 warranty
youhuiquan 优惠券 coupon
shangpinxiangqing 商品详情 product details
peisong 配送 delivery
[海外社媒]
shemei 社媒 social media
shejiaomeiti 社交媒体 social media
pinglunqu 评论区 comments
sixin 私信 direct message
zhuanfa 转发 repost
dianzan 点赞 like
huati 话题 topic
hudonglv 互动率 engagement rate
baoguangliang 曝光量 impressions
dianjilv 点击率 click-through rate
zhuanhualv 转化率 conversion rate
daihuo 带货 promote products
hezuo 合作 collaboration
neirongchuangzuo 内容创作 content creation
chuangzuozhe 创作者 creator
tuiguang 推广 promotion
pingtaiguize 平台规则 platform rules
zhiding 置顶 pin
lianjie 链接 link
pingpaihezuo 品牌合作 brand collaboration
koubo 口播 spoken delivery
"""
    static let terms:[Term] = {
        var group=""
        var list=[Term]()
        for line in data.split(separator:"\n") {
            if line.first=="[" {group=String(line.dropFirst().dropLast());continue}
            let f=line.split(separator:" ",maxSplits:2)
            if f.count==3 {list.append(Term(reading:String(f[0]),word:String(f[1]),english:String(f[2]),group:group))}
        }
        return list
    }()
    static let groups = terms.map(\.group).reduce(into:[String]()){if !$0.contains($1){$0.append($1)}}
    private static let lexicon=Dictionary(grouping:terms,by:\.reading)
    static let replies:[String:[String]] = {
        let source="""
麻烦 把材料发给我|帮我确认一下
我会 尽快给你回复|再确认一下
稍后 我把文件发给你|再联系你
有空 帮我看一下|我们再聊
等我 整理好发给你|忙完给你回电话
明天 我们再确认一下|几点方便
晚上 一起吃个饭吧|回去再说
今天 辛苦大家了|还有时间吗
辛苦 你帮忙确认一下|大家了
谢谢 你的反馈|大家的支持
我觉得 这个思路挺好|还可以再优化一下
这次 更新后感觉怎么样|的效果好很多
你觉得 这样可以吗|还有什么要补充的
你看 这个时间可以吗|还有什么问题
能不能 先给我看一下|换个说法
我想 先确认一下|试试这个功能
把这段 改得更口语化一点|翻译成英文
帮我把 这篇文章整理一下|这段话翻译成英文
这个词 用英文怎么说|换个更地道的说法
我在 路上了|开会，晚点回你
到了 给我发个消息|跟我说一声
你先 忙你的|不用等我
我们 约个时间聊一下|明天再说
方便 的时候给我回个电话|的话发我一下
如果 有问题随时联系我|方便的话告诉我一声
报价 单发给您确认|是否包含运费
报价单 已发到您的邮箱|请您确认
起订量 是多少|可以再商量吗
交期 大概多久|能再提前一点吗
样品 可以先寄一份吗|收到后请告诉我
尾款 到账后安排发货|什么时候可以安排
请确认 收货地址和电话|订单数量和规格
运费 是怎么计算的|需要另算吗
订单 号是多少|已经发货了吗
订单号 发给我看一下|可以提供一下吗
物流 信息更新了吗|单号发给您了
麻烦提供 一下订单号|一下收货地址
退款 申请已收到|进度我来确认
发货 后请提供物流单号|时间可以确认一下吗
私信 我看一下|里发你链接
评论区 见|有不同的看法吗
链接 在评论区|我私信发你
这个帖子 说出了我的感受|让我想起一件事
合作 细节可以私聊|方式可以聊一下吗
"""
        var map=[String:[String]]()
        for line in source.split(separator:"\n") {
            let parts=line.split(separator:" ",maxSplits:1)
            if parts.count==2 {map[String(parts[0])]=parts[1].split(separator:"|").map(String.init)}
        }
        return map
    }()
    static func matching(_ raw:String)->[Term] {
        let key=raw.replacingOccurrences(of:"'",with:"")
        return lexicon[key] ?? []
    }
    static func predicted(_ prefix:String)->[String] {
        if let direct=replies[prefix] {return direct}
        for k in stride(from:min(6,prefix.count),through:2,by:-1) {
            if let matches=replies[String(prefix.suffix(k))] {return matches}
        }
        return []
    }
    /// Only glossary entries literally present in the user's current input
    /// can influence this job. Never include an unrelated term or workspace.
    static func glossary(_ draft:String)->[Term] {
        var seen=Set<String>(),found=[Term]()
        for term in terms where term.word.count>=2 && draft.contains(term.word) {
            guard !found.contains(where:{$0.word.contains(term.word)}), seen.insert(term.word).inserted else {continue}
            found.removeAll {term.word.contains($0.word)}
            found.append(term)
        }
        return Array(found.sorted{$0.word.count>$1.word.count}.prefix(5))
    }
}
