import SwiftUI

@main
struct SuiYiApp: App {
    var body: some Scene {
        WindowGroup {NavigationStack { Practice() }.tint(Color.jade)}
    }
}

struct Practice: View {
    @State private var composer = Composer()
    @State private var sample = PhoneSample()
    @State private var configured = false
    @State private var practiceID = UUID()
    @State private var settings = false
    @State private var calibration = false
    @State private var copied = false
    @State private var testingKeyboard = false
    @State private var keyboardHidden = false
    @Environment(\.scenePhase) private var phase
    private var preview:String {
        guard composer.phoneLiveActive && composer.phoneSync else {return ""}
        return composer.phoneLive?.text ?? ""
    }
    private var output:String {sample.display(preview)}
    private var idle:Bool { !composer.isDraft && composer.roman.isEmpty && sample.text.isEmpty }

    /// The practice keyboard is embedded in this screen. Collapsing it hands
    /// the space back to the writing area; reopening it keeps the composer
    /// (and any unfinished spelling) because the model stays in this parent.
    @ViewBuilder private var practiceKeyboard: some View {
        if keyboardHidden {
            Button { keyboardHidden = false } label: {
                VStack(spacing:5) {
                    Image(systemName:"keyboard").font(.system(size:22,weight:.medium))
                    Text("点这里重新打开键盘").font(.system(size:14,weight:.medium))
                }.foregroundStyle(Color.jade)
                    .frame(maxWidth:.infinity,maxHeight:.infinity)
                    .contentShape(Rectangle())
            }.buttonStyle(.plain)
                .accessibilityIdentifier("reopen-keyboard")
        } else {
            KeyboardView(model: composer, dismissKeyboard: { keyboardHidden = true })
        }
    }

    var body:some View {
        GeometryReader { geo in
            let short=geo.size.height<610
            let fullKeyboard=PhoneBoard.height(width:geo.size.width,short:short,translation:composer.isDraft)
            let keyboard=keyboardHidden ? 52:fullKeyboard
            let room=geo.size.height-keyboard
            VStack(spacing:0) {
                topBar(short:short).padding(.horizontal,18)
                    .frame(height:short ? 50:72)
                VStack(spacing:room<390 ? 9:16) {
                    writingArea(small:room<355)
                        .simultaneousGesture(TapGesture().onEnded { if keyboardHidden { keyboardHidden = false } })
                    if room>=335 && !composer.isDraft {
                        Button {calibration=true} label:{
                            TuningBanner(tuned:composer.thumbOffsets != nil,compact:room<430)
                        }.buttonStyle(.plain).accessibilityIdentifier("calibrate")
                    }
                    if room>=274 {
                        HStack(spacing:8) {
                            if idle {
                                Button {
                                    composer.switchLayout(.pinyin)
                                    for ch in "xiwxie" { composer.type(String(ch)) }
                                } label:{Label("试试纠错",systemImage:"wand.and.stars")}
                                .accessibilityIdentifier("demo-correction")
                            } else {
                                Label(composer.isDraft ? (composer.engine == .apple ? "本机翻译" : composer.engine.rawValue) : "本机输入",
                                      systemImage:composer.isDraft ? "translate":"lock")
                                    .foregroundStyle(Color.mutedInk)
                            }
                            Spacer()
                            Button {testingKeyboard=true} label:{
                                Label("测试系统键盘",systemImage:"keyboard")
                            }.accessibilityIdentifier("test-system")
                        }.font(.system(size:14,weight:.medium)).buttonStyle(.plain)
                            .foregroundStyle(Color.jade)
                            .frame(height:room<390 ? 32:42)
                            .padding(.horizontal,4)
                    }
                }.padding(.horizontal,18).padding(.bottom,room<355 ? 6:15)
                practiceKeyboard
                    .frame(height:keyboard)
                    .background(Color.board.ignoresSafeArea(edges:.bottom))
            }.frame(width:geo.size.width,height:geo.size.height)
                .foregroundStyle(Color.ink)
        }
        .background(Color.paper.ignoresSafeArea())
        .toolbar(.hidden,for:.navigationBar)
        .navigationDestination(isPresented:$settings) {SettingsView()}
        .navigationDestination(isPresented:$testingKeyboard) {SystemKeyboardTest()}
        .navigationDestination(isPresented:$calibration) {ThumbCalibrationView(didChange:reloadPreferences)}
        .onAppear {
            guard !configured else { return }
            configured = true
            composer.insert = { [sample] text in sample.insert(text) }
            composer.erase = { [sample] in sample.erase() }
            composer.adjustHostCaret = { [sample] in sample.move($0) }
            composer.enablePhoneTranslation()
            composer.expressions=ExpressionSession(.shared,writes:false)
            composer.usePhoneLearning(PhoneLearning(store:.personal,readOnly:true))
            reloadPreferences()
            composer.phoneLive?.present = { [weak composer] text in composer?.phoneSync == true && !text.isEmpty }
            composer.setEngine(Keys.preferred)
            // The host is an app, so its own trial does not need the keyboard's full access.
            composer.networkAllowed = { true }
        }
        .onChange(of: settings) {
            if !settings {
                reloadPreferences()
                if composer.engine != Keys.preferred { composer.setEngine(Keys.preferred) }
            }
        }
        .onChange(of: phase) { _, value in
            if value == .background {
                PhoneDraftCache.shared.store(composer.leavePhoneDocument(),for:practiceID)
                sample.clear()
            } else if value == .active {
                reloadPreferences()
                if let pending = PhoneDraftCache.shared.take(for:practiceID) { composer.returnToPhoneDocument(pending) }
            }
        }
    }
    private func reloadPreferences() {
        KeyboardLook.current.reload()
        composer.expressions?.store.refreshPracticeSettings()
        if composer.expressions != nil {
            composer.shelf = .shared
            composer.shelf?.load()
            composer.applyWriting(PatternStore.shared.writing)
        }
        composer.breakPhoneContext()
        composer.phoneLearning?.reload()
        composer.adaptiveTouch.reset(composer.phoneLearning?.reach)
        composer.applyPhoneTuning(composer.phoneLearning?.preferences ?? PhoneProfileStorage.personal.options())
    }
    private func topBar(short:Bool) -> some View {
        HStack(spacing:9) {
            Image("BrandMark").resizable().frame(width:short ? 32:39,height:short ? 32:39)
                .clipShape(.rect(cornerRadius:short ? 9:11)).accessibilityHidden(true)
            Text("随译").font(.system(size:short ? 21:25,weight:.bold))
            Text(composer.usesRime ? "Rime 全拼" : "基础拼音")
                .font(.system(size:12,weight:.medium)).foregroundStyle(Color.mutedInk)
                .accessibilityIdentifier("rime-status")
            Spacer()
            Button {settings=true} label:{
                Image(systemName:"slider.horizontal.3").font(.system(size:19,weight:.semibold))
                    .frame(width:44,height:44)
                    .background(Color.sheetInk,in:Circle())
                    .overlay(Circle().stroke(Color.ink.opacity(0.05)))
            }.accessibilityLabel("启用与设置").accessibilityIdentifier("settings")
        }
    }
    private func writingArea(small:Bool) -> some View {
        VStack(alignment:.leading,spacing:small ? 2:9) {
            HStack(spacing:7) {
                Circle().fill(Color.jade).frame(width:7,height:7).accessibilityHidden(true)
                Text("键盘试打").font(.system(size:14,weight:.semibold))
                Spacer()
                if !output.isEmpty {
                    Button {
                        UIPasteboard.general.string=output
                        copied=true
                    } label:{
                        Image(systemName:copied ? "checkmark":"doc.on.doc")
                            .frame(width:36,height:36).contentShape(Rectangle())
                    }.accessibilityLabel(copied ? "已复制":"复制").accessibilityIdentifier("copy")
                }
                Button("清空") {
                    sample.clear()
                    _ = composer.leavePhoneDocument()
                }.frame(minHeight:36).accessibilityIdentifier("clear")
                    .disabled(output.isEmpty && composer.roman.isEmpty && composer.draft.isEmpty && !composer.canUndoClear)
            }.font(.system(size:14,weight:.medium)).foregroundStyle(Color.jade)
            if output.isEmpty {
                HStack(spacing:4) {
                    RoundedRectangle(cornerRadius:1).frame(width:2,height:24).foregroundStyle(Color.jade)
                    Text(composer.isDraft ? "确认后，译文会出现在这里" : "在这里试试手感")
                        .font(.system(size:small ? 17:21)).foregroundStyle(Color.mutedInk.opacity(0.78))
                        .minimumScaleFactor(0.8).lineLimit(1)
                }.padding(.top,4)
                Spacer(minLength:0)
            } else {
                PracticeText(model:sample,preview:preview,interactive:!composer.isDraft)
                    .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
            }
            if !small {
                Divider().opacity(0.62)
                HStack(spacing:5) {
                    Image(systemName:composer.isDraft && composer.engine != .apple ? "network":"lock")
                    Text(composer.isDraft && composer.engine != .apple ? "停顿或选词后，本句会发给 "+(composer.engine.isGoogle ? "Google":"DeepSeek") : "试打不保存输入历史")
                        .lineLimit(2).minimumScaleFactor(0.9)
                    Spacer(minLength:0)
                    Text("\(output.count) 字").monospacedDigit()
                }.font(.caption).foregroundStyle(Color.mutedInk)
                    .padding(.vertical,3)
            }
        }.buttonStyle(.plain)
            .padding(.horizontal,17).padding(.vertical,small ? 5:11)
            .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
            .background(Color.sheetInk,in:.rect(cornerRadius:22))
            .overlay(RoundedRectangle(cornerRadius:22).stroke(Color.ink.opacity(0.05)))
            .shadow(color:Color.ink.opacity(0.03),radius:6,y:2)
            .onChange(of:output) { copied=false }
    }
}

private struct TuningBanner:View {
    let tuned:Bool
    let compact:Bool
    var body:some View {
        HStack {
            VStack(alignment:.leading,spacing:8) {
                HStack(spacing:7) {
                    Text(tuned ? "重新校准":"手感校准")
                        .font(.system(size:compact ? 18:20,weight:.semibold))
                    Image(systemName:"arrow.up.right").font(.system(size:13,weight:.bold))
                }.foregroundStyle(Color.white)
                Text(tuned ? "已启用你的触点偏移" : "轻点 18 次，适应你的落点")
                    .font(.system(size:13,weight:.medium)).lineLimit(1)
                    .minimumScaleFactor(0.85).foregroundStyle(.white.opacity(0.86))
            }.padding(.leading,20)
            Spacer(minLength:0)
            KeyDrawing().frame(width:compact ? 110:137).accessibilityHidden(true)
        }
        .frame(height:compact ? 82:106)
        .background(LinearGradient(colors:[Color(red:0.012,green:0.29,blue:0.27),
                                            Color(red:0.02,green:0.48,blue:0.40)],
                                   startPoint:.leading,endPoint:.trailing))
        .clipShape(.rect(cornerRadius:20)).contentShape(Rectangle())
    }
}

/// A small keyboard print, illustrated with the same stagger as the live keys.
private struct KeyDrawing: View {
    var body:some View {
        Canvas { context, size in
            let p = size.height*0.36
            context.translateBy(x:size.width*0.48,y:size.height*0.55)
            context.rotate(by:.degrees(-16))
            let lines=["QWERT","ASDF","ZXCV"]
            for (row,line) in lines.enumerated() {
                for (col,key) in line.enumerated() {
                    let x = (CGFloat(col)+[0,0.5,1][row]-2.32)*p
                    let y = (CGFloat(row)-1.5)*p
                    let r=CGRect(x:x,y:y,width:p*0.88,height:p*0.88)
                    let hot = key == "S"
                    let path=Path(roundedRect:r,cornerRadius:p*0.22,style:.continuous)
                    context.fill(path,with:.color(hot ? Color.leaf : .white.opacity(0.10)))
                    context.stroke(path,with:.color(.white.opacity(hot ? 0:0.22)),lineWidth:0.8)
                    let print=Text(String(key).lowercased()).font(.system(size:p*0.51,weight:.medium,design:.rounded))
                        .foregroundStyle(hot ? Color(red:0.015,green:0.31,blue:0.23) : .white.opacity(0.70))
                    context.draw(print,at:CGPoint(x:r.midX,y:r.midY))
                    if hot {
                        let mark=CGRect(x:r.maxX-9,y:r.maxY-11,width:9,height:9)
                        context.fill(Path(ellipseIn:mark),with:.color(.white))
                        for inset in [CGFloat(5),CGFloat(11)] {
                            context.stroke(Path(ellipseIn:mark.insetBy(dx:-inset,dy:-inset)),with:.color(.white.opacity(inset==5 ? 0.85:0.46)),lineWidth:1.25)
                        }
                    }
                }
            }
        }
    }
}
