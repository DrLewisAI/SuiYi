#if os(iOS)
import UIKit

/// Only host traits, never surrounding document contents. Re-evaluate
/// on field changes even when UIKit keeps the same controller alive.
struct PhoneField: Equatable {
    private static let sensitive:Set<UITextContentType> = [
        .password, .newPassword, .oneTimeCode, .creditCardNumber, .creditCardSecurityCode,
        .creditCardExpiration, .creditCardExpirationMonth, .creditCardExpirationYear,
        .creditCardName, .creditCardGivenName, .creditCardMiddleName, .creditCardFamilyName, .creditCardType
    ]
    let privateInput: Bool
    let mayLearn: Bool
    let returnTitle: String
    init(secure:Bool, keyboard:UIKeyboardType?, content:UITextContentType?, action:UIReturnKeyType?) {
        privateInput = secure || content.map(Self.sensitive.contains) == true
        let identifiers:[UIKeyboardType]=[.numberPad,.decimalPad,.phonePad,.namePhonePad,.asciiCapableNumberPad,.numbersAndPunctuation,.emailAddress,.URL]
        mayLearn = !privateInput && content != .username && content != .emailAddress &&
            content != .telephoneNumber && content != .URL &&
            !identifiers.contains(keyboard ?? .default)
        switch action {
        case .search,.google,.yahoo: returnTitle="搜索"
        case .send: returnTitle="发送"
        case .done: returnTitle="完成"
        case .go: returnTitle="前往"
        case .next: returnTitle="下一项"
        case .continue: returnTitle="继续"
        case .join: returnTitle="加入"
        case .route: returnTitle="路线"
        default: returnTitle="换行"
        }
    }
}
#endif
