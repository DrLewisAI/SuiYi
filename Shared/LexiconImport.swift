import Foundation

/// Read only an explicitly selected export. No account, private container,
/// other keyboard, contact book or document discovery.
struct LexiconImport:Sendable {
    enum Problem:LocalizedError {
        case invalid, empty, tooLarge
        var errorDescription:String? {
            switch self {
            case .invalid:return "无法识别这份导出。支持 UTF-8 词表或完整 SGPU 文件。"
            case .empty:return "没有可用的中文词条。请检查列顺序和拼音。"
            case .tooLarge:return "文件过大。请分批导入，文本最多 8 MB，SGPU 最多 64 MB。"
            }
        }
    }
    let format:String
    let records:Int
    let skipped:Int
    let merged:Int
    let trimmed:Int
    let words:[SeedWord]
    let topics:[String]
    // Generated from Wanxiang zi by Tools/sgpu_syllables.py.
    static let sounds="a ai an ang ao ba bai ban bang bao bei ben beng bi bian biao bie bin bing bo bu ca cai can cang cao ce cen ceng cha chai chan chang chao che chen cheng chi chong chou chu chua chuai chuan chuang chui chun chuo ci cong cou cu cuan cui cun cuo da dai dan dang dao de dei den deng di dia dian diao die ding diu dong dou du duan dui dun duo e ei en eng er fa fan fang fei fen feng fiao fo fou fu ga gai gan gang gao ge gei gen geng gong gou gu gua guai guan guang gui gun guo ha hai han hang hao he hei hen heng hong hou hu hua huai huan huang hui hun huo ji jia jian jiang jiao jie jin jing jiong jiu ju juan jue jun ka kai kan kang kao ke kei ken keng kong kou ku kua kuai kuan kuang kui kun kuo la lai lan lang lao le lei leng li lia lian liang liao lie lin ling liu lo long lou lu luan lve lun luo lv ma mai man mang mao me mei men meng mi mian miao mie min ming miu mo mou mu na nai nan nang nao ne nei nen neng ni nian niang niao nie nin ning niu nong nou nu nuan nve nun nuo nv o ou pa pai pan pang pao pei pen peng pi pian piao pie pin ping po pou pu qi qia qian qiang qiao qie qin qing qiong qiu qu quan que qun ran rang rao re ren reng ri rong rou ru rua ruan rui run ruo sa sai san sang sao se sen seng sha shai shan shang shao she shei shen sheng shi shou shu shua shuai shuan shuang shui shun shuo si song sou su suan sui sun suo ta tai tan tang tao te tei teng ti tian tiao tie ting tong tou tu tuan tui tun tuo wa wai wan wang wei wen weng wo wu xi xia xian xiang xiao xie xin xing xiong xiu xu xuan xue xun ya yan yang yao ye yi yin ying yo yong you yu yuan yue yun za zai zan zang zao ze zei zen zeng zha zhai zhan zhang zhao zhe zhei zhen zheng zhi zhong zhou zhu zhua zhuai zhuan zhuang zhui zhun zhuo zi zong zou zu zuan zui zun zuo".split(separator:" ").map(String.init)

    static func open(_ url:URL)throws->Self {
        let scoped=url.startAccessingSecurityScopedResource()
        defer {if scoped {url.stopAccessingSecurityScopedResource()}}
        let info=try url.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey])
        guard info.isRegularFile==true,info.isSymbolicLink != true,let size=info.fileSize,size>0 else {throw Problem.invalid}
        guard size<=64*1024*1024 else {throw Problem.tooLarge}
        let handle=try FileHandle(forReadingFrom:url)
        defer {try? handle.close()}
        guard let bytes=try handle.read(upToCount:size+1),bytes.count==size else {throw Problem.invalid}
        if url.pathExtension.lowercased()=="plist" || bytes.starts(with:"bplist".utf8) {return try apple(bytes)}
        return try parse(bytes)
    }
    static func parse(_ bytes:Data,limit:Int=StarterProfile.limit)throws->Self {
        guard !bytes.isEmpty,bytes.count<=64*1024*1024,limit>0 else {throw Problem.tooLarge}
        var rows=[String:SeedWord](),total=0,invalid=0
        let sgpu=bytes.starts(with:"SGPU".utf8)
        func add(_ word:String,_ spelling:String,_ frequency:Int) {
            let entry=SeedWord(spelling:spelling,word:word,count:min(1_000_000,frequency))
            guard entry.valid else {invalid+=1;return}
            let key=spelling+"|"+word
            if var old=rows[key] {
                old.count=min(1_000_000,old.count+entry.count)
                rows[key]=old
            }else{rows[key]=entry}
        }
        if sgpu {
            try bytes.withUnsafeBytes{(raw:UnsafeRawBufferPointer) throws in
                func int(_ offset:Int)->Int {Int(UInt32(littleEndian:raw.loadUnaligned(fromByteOffset:offset,as:UInt32.self)))}
                func short(_ offset:Int)->Int {Int(UInt16(littleEndian:raw.loadUnaligned(fromByteOffset:offset,as:UInt16.self)))}
                guard raw.count>=140,int(16)==raw.count else {throw Problem.invalid}
                let start=int(56),capacity=int(60),n=int(64),body=int(68),allocated=int(72),used=int(76)
                guard start>=80,(1...400000).contains(n),n*4<=capacity,start+capacity<=body,
                      used>0,used<=allocated,body+allocated<=raw.count else {throw Problem.invalid}
                var seen=Set<Int>()
                for i in 0..<n {
                    let offset=int(start+4*i),r=body+offset
                    guard seen.insert(offset).inserted,offset+15<=used else {throw Problem.invalid}
                    total+=1
                    let freq=short(r),width=short(r+9),desc=r+11+width
                    guard freq>0 else {invalid+=1;continue}
                    guard width%2==0,desc+4<=body+used else {throw Problem.invalid}
                    let span=short(desc),length=short(desc+2)
                    guard length%2==0,span>=length+2,desc+2+span<=body+used else {throw Problem.invalid}
                    guard length==width,(2...32).contains(length),
                          let word=String(bytes:raw[(desc+4)..<(desc+4+length)],encoding:.utf16LittleEndian),
                          word.count*2==length,ExpressionBook.safe(word,max:16) else {invalid+=1;continue}
                    var spelling=""
                    for k in 0..<(width/2) {
                        let pos=short(r+11+2*k)
                        if pos>=sounds.count {spelling="";break}
                        spelling+=sounds[pos]
                    }
                    add(word,spelling,freq)
                }
            }
        }else{
            guard bytes.count<=8*1024*1024 else {throw Problem.tooLarge}
            guard let data=String(data:bytes,encoding:.utf8),!data.contains("\u{0}") else {throw Problem.invalid}
            for line in data.split(whereSeparator:\.isNewline) {
                let line=line.trimmingCharacters(in:.whitespacesAndNewlines.union(CharacterSet(charactersIn:"\u{feff}")))
                if line.isEmpty || line.hasPrefix("#"){continue}
                total+=1
                guard total<=120_000 else {throw Problem.tooLarge}
                guard line.utf8.count<=256 else {invalid+=1;continue}
                var fields=line.split(whereSeparator:{$0=="\t" || $0=="," || $0=="，"})
                    .map{$0.trimmingCharacters(in:.whitespaces.union(CharacterSet(charactersIn:"\"")))}
                if fields.count==1 {fields=line.split(whereSeparator:\.isWhitespace).map(String.init)}
                if fields.count>1,let n=Int(fields.last ?? ""),n>=1000000 {invalid+=1;continue}
                var frequency=1
                if let n=Int(fields.last ?? "") {frequency=n;fields.removeLast()}
                guard !fields.isEmpty,let pos=fields.firstIndex(where:{ExpressionBook.safe($0,max:16)}),
                      pos==0 || pos==fields.count-1 else {invalid+=1;continue}
                let word=fields.remove(at:pos)
                guard !["词语","词条","中文","词组","汉字"].contains(word) || !fields.isEmpty else {invalid+=1;continue}
                let source=fields.isEmpty ? word.applyingTransform(.toLatin,reverse:false) ?? "" : fields.joined()
                let code=source.lowercased().replacingOccurrences(of:"ü",with:"v")
                    .applyingTransform(.stripCombiningMarks,reverse:false)?
                    .filter{!$0.isWhitespace && $0 != "'"} ?? ""
                guard code.count>=word.count,code.count<=word.count*7 else {invalid+=1;continue}
                add(word,code,frequency)
            }
        }
        guard !rows.isEmpty else {throw Problem.empty}
        let ranked=rows.values.sorted{a,b in
            if a.count != b.count {return a.count>b.count}
            if a.word.count != b.word.count {return a.word.count>b.word.count}
            if a.word != b.word {return a.word<b.word}
            return a.spelling<b.spelling
        }
        return Self(format:sgpu ? "搜狗 SGPU":"文本词表",records:total,skipped:invalid,
                    merged:total-invalid-ranked.count,trimmed:max(0,ranked.count-limit),
                    words:Array(ranked.prefix(limit)),topics:inferredTopics(ranked))
    }
    static func inferredTopics(_ words:[SeedWord])->[String] {
        var points=[String:Int]()
        let exact=Dictionary(uniqueKeysWithValues:WorkVocabulary.terms.map{($0.word,$0.group)})
        var markers=[String:Set<String>]()
        for term in WorkVocabulary.terms where term.word.count>=2 {
            let head=String(term.word.prefix(2))
            markers[head,default:[]].insert(term.group)
        }
        var unique=Set<String>()
        for entry in words where entry.word.count>=2 && unique.insert(entry.word).inserted {
            let value=min(6,1+Int(log2(Double(max(1,entry.count)))))
            if let g=exact[entry.word] {points[g,default:0]+=value*3}
            else {
                let prefix=String(entry.word.prefix(2))
                if let groups=markers[prefix],groups.count==1,let g=groups.first {points[g,default:0]+=value}
            }
        }
        return points.filter{$0.value>=6}.sorted{$0.value==$1.value ? $0.key<$1.key:$0.value>$1.value}.prefix(3).map(\.key)
    }
}
