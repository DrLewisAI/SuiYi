"""Build an alternate spelling prior from the keyboard lexicon and short
conversation terms. No replay or user data is read."""
import argparse, collections, struct
from pathlib import Path

ROOT=Path(__file__).resolve().parents[1]

def compile_words(data,community=False):
    assert data.startswith(b"SYP1")
    n=struct.unpack_from("<I",data,4)[0]
    assert struct.unpack_from("<I",data,8+n*4)[0]==len(data)
    words=set() if community else set((ROOT/"Tools/phone_topics.txt").read_text().split())
    for name in ["Tools/chat.tsv","Tools/spoken.tsv","RimeConfig/suiyi-phrases.tsv"]:
        if community and name.startswith("Tools/"):continue
        for row in (ROOT/name).read_text().splitlines():
            if row.strip() and not row.startswith("#"):words.add(row.split()[0])
    words.update((ROOT/"Tools/daily_terms.txt").read_text().split())
    words.update("""
        的 了 你 我 他 是 她 都 最 不 会 在 再 没 想 太 没有 和
        有 的话 要 这 那 也 吗 呢 吧 啊 已经 自己 还 就 给 得 跟 能
        去 不用 可以 不要 到 怎么 下午 那个 知道 出 我们 让 他们 挺 对 从 等 请
        把 很 先 来 今天 看 刚 上 后 带 回 说 用 着 过 地 听 多
        几 买 见 怎么样 做 叫 前 开 下 注意 试 换 更 快 试试 帮 行 迟
        多少 能不能 确认 好好 时间 真 真是 好像 太多 还有 快要 一直 方便 收到 需要 觉得 一起 家
        这样 一下 起来 朋友 帮忙 时候 才 别 睡 第 这么 会儿 记得 天 真的 整理 最近 位置
        地方 这次 现在 吃 还没 着急 早 晚点 吃饭 直接 发 抽空 问 有点 发来 看到 没事 一会儿
        可能 这里 那里 有人 找到 麻烦 然后 找 按 嘛 一点 开始 会不会 后面 路上 以为 过来 那边
        这边 吃完 出去 其他 哪儿 结束 还是 好的 可以吗 之前 一样 正在 发生 明白 东西 手机 刚刚 到了
        不会 之后 特别 后天 看看 再说 出门 以后 不好 好用 手 完 发给 拿 写 她们 早上 一定
        下次 晚上 明天 赶快 不想 要不要 是不是 回复 出发 开会 还要 出来 一次 记住 问题 不错 反正 不知道
        那么 这个 工作 刚才 应该 不好意思 休息 新 大家 一个 好 怎么办 资料 再见 号 有空 大概 公司
        如果 上班 下班 多久 别忘 结果 看下 好了 分钟 小时 价格 订单 换成 发货 你好 回来 回去 总共
        昨天 周末 付款 数量 快递 讨论
        """.split())
    words={w for w in words if 1<=len(w)<=4}
    tree={}
    for i in range(n):
        start,end=struct.unpack_from("<II",data,8+i*4)
        length=data[start]
        key=data[start+1:start+1+length]
        if length>20 or not key.isalpha() or not key.islower():continue
        first=start+1+length
        score,size=struct.unpack_from("<HB",data,first)
        # Everyday words get an alternate segmentation cost. Keep less
        # common syllables available, but not as cheap as a clear phrase.
        rank=score+110 if size<=3 and length<=6 else (score+95 if score<=735 else 0)
        single=size<=3
        j=first
        for _ in range(6):
            if j+3>end:break
            c,s=struct.unpack_from("<HB",data,j)
            if j+3+s>end or c>1400:break
            value=data[j+3:j+3+s].decode()
            if value in words:
                common=(225 if len(value)==1 else 228+55*(len(value)-2))+max(0,min(115,(c-420)//3))
                if rank==0 or common<rank:rank=common;single=len(value)==1
            j+=s+3
        if not rank:continue
        piece=tree
        for ch in key:piece=piece.setdefault(ch,{})
        piece[0]=(rank,single)
    out=bytearray(b"SYT2"+bytes(4))
    queue=collections.deque([(0,tree)])
    n=0
    while queue:
        ch,node=queue.popleft()
        cost,single=node.pop(0,(0,False))
        items=sorted(node.items())
        assert 0<=cost<=65535 and len(items)<=26
        out.extend(struct.pack("<IHBB", n+1+len(queue) if items else 0,cost,len(items),ch|(128 if single else 0)))
        queue.extend(items)
        n+=1
    struct.pack_into("<I",out,4,n)
    return out

if __name__=="__main__":
    cli=argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--check",action="store_true")
    cli.add_argument("--community",action="store_true",help="Use only the community dictionary and supplied phrases.")
    args=cli.parse_args()
    content=compile_words((ROOT/"Resources/Pinyin.bin").read_bytes(),args.community)
    path=ROOT/"Keyboard/PhoneFlow.bin"
    if args.check:
        if content!=path.read_bytes():cli.error("rebuild PhoneFlow.bin")
    else:path.write_bytes(content)
    print("Conversation index",len(content),"bytes")
