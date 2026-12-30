import Foundation

/// Keeps only punctuation state; never reads the surrounding document.
struct ChinesePunctuation {
    var latinWord = false
    private var afterNumber = false
    private var closingSingle = false
    private var closingDouble = false

    mutating func boundary() {
        latinWord = false
        afterNumber = false
    }

    mutating func resolve(_ value: String) -> String? {
        if value.count == 1, value.first?.isNumber == true {
            afterNumber = true
            return nil
        }
        if afterNumber && [".",":",",","/","%"].contains(value) {
            boundary()
            return nil
        }
        let inLatin = latinWord
        boundary()
        switch value {
        case ".": return inLatin ? nil : "。"
        case ",": return "，"
        case "?": return "？"
        case "!": return "！"
        case ":": return "："
        case ";": return "；"
        case "\\": return "、"
        case "(": return "（"
        case ")": return "）"
        case "[": return "【"
        case "]": return "】"
        case "<": return "《"
        case ">": return "》"
        case "~": return "～"
        case "^": return "……"
        case "_": return inLatin ? nil : "——"
        case "\"":
            closingDouble.toggle()
            return closingDouble ? "“" : "”"
        case "'":
            guard !inLatin else { return nil }
            closingSingle.toggle()
            return closingSingle ? "‘" : "’"
        default: return nil
        }
    }
}
