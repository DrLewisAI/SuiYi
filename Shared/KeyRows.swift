import SwiftUI

private struct CapStyle: ButtonStyle {
    let fill: Color
    let ink: Color
    let small: Bool
    func makeBody(configuration: Configuration) -> some View {
        #if os(iOS)
        let radius=KeyboardLook.current.prefs.form.radius(small ? 7:8.5)
        #else
        let radius=KeyboardLook.current.prefs.form.radius(small ? 5:7)
        #endif
        configuration.label
            .foregroundStyle(ink).frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(configuration.isPressed ? Color.mist : fill, in: .rect(cornerRadius:radius))
            .shadow(color: .black.opacity(configuration.isPressed ? 0 : 0.16), radius: 0, y: 1)
            .padding(.horizontal, small ? 2 : 2.25).padding(.vertical, small ? 2 : 3)
            .contentShape(Rectangle())
    }
}

struct KeyRows: View {
    @Bindable var model: Composer
    let globe: AnyView?
    let small: Bool
    private var symbols: Bool { model.layout == .symbols }
    private var upper: Bool { model.layout == .latin && model.shift }
    private var languageTitle: String {
        #if os(iOS)
        if model.chineseSymbols { return "ABC" }
        #endif
        return model.layout == .pinyin ? "ABC" : "中"
    }
    private var rows: [String] {
        if !symbols {
            #if os(iOS)
            return PhoneQWERTY.rows
            #else
            return ["qwertyuiop", "asdfghjkl", "zxcvbnm"]
            #endif
        }
        #if os(iOS)
        if model.chineseSymbols {
            if model.symbolsMore { return ["【】《》「」『』<>", "‘’〔〕—～·$€£", "*^~|{}@"] }
            return ["1234567890", "-/：；（）¥&@“", "，。？！、…”"]
        }
        #endif
        if model.symbolsMore { return ["[]{}#%^*+=", "_\\|~<>€£¥·", "!?;:\"'@"] }
        return ["1234567890", "-/:;()$&@\"", ".,?!'…%"]
    }
    var body: some View {
        GeometryReader { geometry in
            let unit = geometry.size.width / 10
            #if os(iOS)
            // Keep bottom-row controls easy to reach while giving the thumb
            // half the keyboard width for Space on a full-size phone.
            let numberWidth = max(42,unit*1.22)
            let languageWidth = max(40,unit*1.16)
            let periodWidth = max(34,unit)
            let returnWidth = max(58,unit*1.64)
            #else
            let numberWidth = unit*1.34, languageWidth = unit*1.28
            let periodWidth = unit*1.04, returnWidth = unit*2.05
            #endif
            VStack(spacing: 0) {
                row(rows[0])
                #if os(iOS)
                if !symbols {
                    HStack(spacing:0) {
                        ForEach(Array(rows[1]).map(String.init),id:\.self) { value in
                            PhoneKey(model:model,kind:.letter(value),label:upper ? value.uppercased() : value,compact:small)
                                .frame(width: unit * ((value == "a" || value == "l") ? 1.5 : 1))
                                .frame(maxHeight:.infinity)
                        }
                    }
                } else { row(rows[1]) }
                #else
                row(rows[1]).padding(.horizontal, symbols ? 0 : unit / 2)
                #endif
                HStack(spacing: 0) {
                    modifier.frame(width: unit * 1.5)
                    row(rows[2])
                    #if os(iOS)
                    PhoneKey(model:model,kind:.backspace,label:"退格",compact:small)
                        .frame(width:unit * 1.5).frame(maxHeight:.infinity)
                    #else
                    Button { model.backspace() } label: {
                        Image(systemName: "delete.left").font(.system(size: small ? 17 : 21))
                    }.buttonRepeatBehavior(.enabled).buttonStyle(style(.function))
                        .accessibilityLabel("退格").accessibilityIdentifier("backspace")
                        .frame(width: unit * 1.5)
                    #endif
                }
                HStack(spacing: 0) {
                    if let globe {
                        globe.frame(width: unit * 1.14)
                    }
                    Button {
                        #if os(iOS)
                        model.phoneTouches.finishLetter()
                        #endif
                        if symbols { model.returnToLetters() } else { model.switchLayout(.symbols) }
                    } label: {
                        Text(symbols ? "返回" : "123").font(.system(size: 15, weight: .medium))
                    }.buttonStyle(style(.function))
                    #if os(macOS)
                    .disabled(!model.roman.isEmpty)
                    #endif
                        .accessibilityIdentifier("toggle-symbols")
                        .frame(width: numberWidth)
                    Button {
                        #if os(iOS)
                        model.phoneTouches.finishLetter()
                        if model.chineseSymbols {
                            model.takeSpellingAsEnglish()
                            model.switchLayout(.latin)
                            return
                        }
                        #endif
                        model.togglePracticeLanguage()
                    } label: {
                        Text(languageTitle).font(.system(size: 14, weight: .medium))
                    }.buttonStyle(style(.function)).accessibilityIdentifier("toggle-language")
                        .frame(width: languageWidth)
                    #if os(iOS)
                    PhoneKey(model:model,kind:.space,label:spaceTitle,compact:small)
                        .frame(maxWidth:.infinity, maxHeight:.infinity)
                    #else
                    Button { model.space() } label: {
                        Text(model.roman.isEmpty ? (model.layout == .latin ? "space" : "空格") : "选首词")
                            .font(.system(size: 15))
                    }.buttonStyle(style(.cap)).accessibilityIdentifier("space")
                    #endif
                    Button {
                        #if os(iOS)
                        model.phoneTouches.finishLetter()
                        model.phonePunctuation(model.layout == .pinyin ? "。" : ".")
                        #else
                        model.type(model.layout == .pinyin ? "。" : ".")
                        #endif
                    } label: {
                        Text(model.layout == .pinyin ? "。" : ".").font(.system(size: 19))
                    }.buttonStyle(style(.cap))
                    #if os(macOS)
                    .disabled(!model.roman.isEmpty)
                    #endif
                    .frame(width: periodWidth)
                    #if os(iOS)
                    let disabled = model.isDraft && !model.directLatin && model.roman.isEmpty && !model.canRequest
                    let primaryAccent = !disabled && model.isDraft && !model.directLatin && model.roman.isEmpty
                    #else
                    let disabled = model.isDraft && model.roman.isEmpty && !model.canRequest
                    let primaryAccent = !disabled
                    #endif
                    Button {
                        #if os(iOS)
                        model.phoneTouches.finishLetter()
                        #endif
                        model.primary()
                    } label: {
                        Text(model.action).font(.system(size: 15, weight: .semibold))
                            .lineLimit(1).minimumScaleFactor(0.8)
                    }.buttonStyle(style(primaryAccent ? .jade : .function, disabled ? .mutedInk : (primaryAccent ? .accentInk : .ink)))
                        .disabled(disabled).accessibilityIdentifier("primary")
                        .frame(width: returnWidth)
                }
            }
        }
    }

    #if os(iOS)
    private var spaceTitle: String {
        if !model.roman.isEmpty { return "空格" }
        if model.layout == .latin { return "space" }
        if model.phonePaused { return "继续翻译" }
        if model.phoneLiveActive && model.canRequest && model.layout == .pinyin {
            if model.phoneLive?.phase == .failed { return "重新翻译" }
            if model.writing.manual && model.phoneLive?.ready != true { return model.phoneLive?.busy == true ? "翻译中":"翻译" }
            if model.pendingPhoneCommit != nil { return "等待译文" }
            return model.phoneSync ? "确认英文" : "填入译文"
        }
        return "空格"
    }
    #endif
    private func style(_ fill: Color, _ ink: Color = .ink) -> CapStyle {
        .init(fill: fill, ink: ink, small: small)
    }

    private func row(_ string: String) -> some View {
        HStack(spacing: 0) {
            ForEach(Array(string).map(String.init), id: \.self) { value in
                #if os(iOS)
                PhoneKey(model:model,kind:.letter(value),label:upper ? value.uppercased() : value,compact:small)
                    .frame(maxWidth:.infinity,maxHeight:.infinity)
                #else
                Button { model.type(value) } label: {
                    Text(upper ? value.uppercased() : value)
                        .font(.system(size: small ? 17 : 23, weight: .regular, design: .rounded))
                }.buttonStyle(style(.cap)).accessibilityIdentifier("key-\(value)")
                #endif
            }
        }
    }
    @ViewBuilder private var modifier: some View {
        switch model.layout {
        case .pinyin:
            #if os(iOS)
            Button {
                model.phoneTouches.finishLetter()
                model.phonePunctuation("，")
            } label: {
                Text("，").font(.system(size:22,weight:.medium))
            }.buttonStyle(style(.function)).accessibilityIdentifier("comma")
            #else
            Button {
                if model.roman.isEmpty { model.type("，") } else { model.type("'") }
            } label: {
                Text(model.roman.isEmpty ? "，" : "分词").font(.system(size: model.roman.isEmpty ? 20 : 14))
            }.buttonStyle(style(.function))
            #endif
        case .latin:
            #if os(iOS)
            Button {
                model.phoneTouches.finishLetter()
                model.tapPhoneShift()
            } label: {
                Image(systemName:model.capsLocked ? "capslock.fill" : model.shift ? "shift.fill" : "shift")
                    .font(.system(size:19,weight:.medium))
            }.buttonStyle(style(model.shift ? .cap : .function,model.shift ? .jade : .ink))
                .accessibilityIdentifier("phone-shift")
                .accessibilityLabel(model.capsLocked ? "大写锁定" : model.shift ? "下一字母大写" : "大写")
                .accessibilityHint("轻点一次大写一个字母，连点两次锁定大写")
            #else
            Button { model.shift.toggle() } label: {
                Image(systemName: model.shift ? "shift.fill" : "shift").font(.system(size: 19))
            }.buttonStyle(style(.function)).accessibilityLabel("大写")
            #endif
        case .symbols:
            Button { model.symbolsMore.toggle() } label: {
                Text(model.symbolsMore ? "123" : "#+=").font(.system(size: 15))
            }.buttonStyle(style(.function))
        }
    }
}
