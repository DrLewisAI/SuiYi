import Foundation

/// Check a small set of unambiguous references after generation. This is
/// local to the current request and does not validate the sentence's meaning.
struct EnglishDetails {
    private var references=Set<String>()
    private var amounts=Set<String>()
    private var barePrice=false
    private static let namedMoney=try! NSRegularExpression(pattern:
        #"(?i)[$€£¥￥]|\b(?:USD|CNY|RMB|EUR|GBP|dollars?|bucks?|yuan|euros?|pounds?)\b|美元|美金|美刀|欧元|英镑|人民币|日元|港币|加元|澳元"#)
    private static func explicitMoney(_ text:String)->Bool {
        namedMoney.firstMatch(in:text,range:NSRange(text.startIndex...,in:text)) != nil
    }

    // Match links before handles / item codes so a URL is compared as a unit.
    // Bounds limit both look-ahead and backtracking on pasted input.
    private static let reference=try! NSRegularExpression(pattern:
        #"(?i:https?://)[a-zA-Z0-9%][a-zA-Z0-9_./~:%@?&=#+,;!$()'\-]*"# +
        #"|(?<![a-zA-Z0-9_.+%-])(?:[a-zA-Z0-9_.+%-]{1,64}@[a-zA-Z0-9.-]{1,245}\.[a-zA-Z]{2,15}|@[a-zA-Z0-9_]{1,32})(?![a-zA-Z0-9_])"# +
        #"|(?<![a-zA-Z0-9_])(?:[a-zA-Z][a-zA-Z0-9]{1,15}[-_][0-9][a-zA-Z0-9_-]{0,29}|[vV][0-9]+(?:\.[0-9]+){1,4}|(?!(?:USD|EUR|GBP|RMB|CNY)[0-9])[A-Z]{1,10}[0-9]{2,12})(?![a-zA-Z0-9_])"#)
    private static let money: NSRegularExpression = {
        let currency = #"(?i:US\$|USD|GBP|EUR|CNY|RMB)|[$€£]|美元|美金|欧元|英镑|人民币"#
        let amount = #"[0-9]{1,16}(?:,[0-9]{3}){0,4}(?:\.[0-9]{1,8})?"#
        return try! NSRegularExpression(pattern:
            #"(?<![a-zA-Z])("# + currency + #")\h*("# + amount + #")(?![0-9]|[.,][0-9]|[万亿千])"# +
            #"|(?<![a-zA-Z0-9.])("# + amount + #")\h*("# + currency + #"|[%％]|(?i:percent)\b)(?![a-zA-Z])"#)
    }()
    init(_ line:String) {
        if line.contains("块") && !Self.explicitMoney(line) {
            barePrice = line.range(of:#"[0-9零一二三四五六七八九十百千万亿两几多]块"#,options:.regularExpression) != nil
        }
        guard line.utf8.contains(where:{$0==64 || $0==58 || (48...57).contains($0)}) else {return}
        let ns=line as NSString
        let range=NSRange(location:0,length:ns.length)
        var withoutLinks=line as NSString
        let matches=Self.reference.matches(in:line,range:range)
        if !matches.isEmpty {
            let buffer=NSMutableString(string:line)
            for m in matches.reversed() {
                var token=ns.substring(with:m.range)
                if token.contains("://") {
                    while let last=token.last, ".,;!?'".contains(last) {token.removeLast()}
                    if token.hasSuffix(")") && !token.contains("(") {token.removeLast()}
                }
                references.insert(token)
                buffer.replaceCharacters(in:m.range,with:" ")
            }
            withoutLinks=buffer
        }
        for m in Self.money.matches(in:withoutLinks as String,range:NSRange(location:0,length:withoutLinks.length)) {
            let leading=m.range(at:1).location != NSNotFound
            let unit=withoutLinks.substring(with:m.range(at:leading ? 1:4)).uppercased()
            let value=withoutLinks.substring(with:m.range(at:leading ? 2:3)).replacingOccurrences(of:",",with:"")
            guard let number=Decimal(string:value,locale:Locale(identifier:"en_US_POSIX")) else {continue}
            let kind:String
            switch unit {
            case "美元","美金","USD","$","US$":kind="USD"
            case "欧元","EUR","€":kind="EUR"
            case "英镑","GBP","£":kind="GBP"
            case "人民币","RMB","CNY":kind="CNY"
            default:kind="%"
            }
            amounts.insert(kind+":"+NSDecimalNumber(decimal:number).stringValue)
        }
    }
    var protected:Bool {barePrice || !references.isEmpty || !amounts.isEmpty}
    func matches(_ output:String)->Bool {
        if barePrice && Self.explicitMoney(output) {return false}
        let other=Self(output)
        return references==other.references && (amounts.isEmpty || amounts==other.amounts)
    }
}
