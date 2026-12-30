import AppKit
import SwiftUI

@main
struct SuiYiMacApp: App {
    init(){ CommunityInput.check() }
    var body: some Scene {
        Window("随译", id: "practice") {
            MacPractice()
                .frame(minWidth: 824, minHeight: 592)
        }
        .defaultSize(width: 904, height: 640)
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .commands { CommandGroup(replacing: .newItem) {} }
    }
}

// Closures in the practice keyboard outlive a particular render. Keep
// cumulative output and in-progress keystrokes in a single reference.
@MainActor @Observable private final class PracticeBuffer {
    var text = ""
    @ObservationIgnored var deletingPinyin = false
    @ObservationIgnored var consumedSpace = false
    @ObservationIgnored var pendingSpace: Job?
    @ObservationIgnored var held: (MacDraftSnapshot,TimeInterval,LiveEnglish.Wordings?)?
    @ObservationIgnored var returnLayout: Composer.Layout?
    @ObservationIgnored var expiry: Task<Void,Never>?

    func dropHold() {
        held = nil
        expiry?.cancel()
        expiry = nil
    }
    func toggleTranslation(_ model:Composer, live:LiveEnglish, accept:Bool) {
        pendingSpace = nil
        if model.isDraft {
            dropHold()
            if let snap = model.snapshotDraft() {
                let previous = model.roman.isEmpty ? live.snapshot(for:model.liveJob) : nil
                held = (snap,ProcessInfo.processInfo.systemUptime,previous)
                expiry = Task { @MainActor [weak self] in
                    do { try await Task.sleep(for:.seconds(90)) } catch { return }
                    self?.held = nil
                }
            }
            model.changeMode(.chinese)
            model.switchLayout(returnLayout ?? .pinyin)
            returnLayout = nil
        } else {
            returnLayout = model.layout
            model.changeMode(.translate)
            if let (saved,at,history) = held, model.roman.isEmpty, ProcessInfo.processInfo.systemUptime-at<90 {
                model.restoreDraft(saved)
                if let history, history.job == model.liveJob { live.remember(history) }
            } else if model.roman.isEmpty { model.switchLayout(.pinyin) }
            else if accept { model.space() }
            dropHold()
        }
    }
    @ObservationIgnored private var tap = ShiftTap()
    @ObservationIgnored private var shiftEvents: Any?

    // Only inspect native events delivered to our own focused practice window.
    // SwiftUI modifier callbacks can arrive after a slow candidate refresh,
    // which previously treated the Shift release in Shift-Space as a tap.
    func beginShiftHandling(for model: Composer) {
        guard shiftEvents == nil else { return }
        shiftEvents = NSEvent.addLocalMonitorForEvents(matching: [.flagsChanged, .keyDown]) { [weak self, weak model] event in
            guard let self else { return event }
            guard let window = NSApp.keyWindow,
                  window.sheetParent == nil, window.attachedSheet == nil,
                  event.window == nil || event.window === window else {
                self.tap.reset()
                return event
            }
            let switchLanguage = event.type == .keyDown
                ? self.tap.beforeKey(flags:event.modifierFlags,time:event.timestamp)
                : self.tap.changed(code:Int(event.keyCode),flags:event.modifierFlags,time:event.timestamp)
            if switchLanguage {
                model?.togglePracticeLanguage()
            }
            return event
        }
    }

    func endShiftHandling() {
        if let shiftEvents { NSEvent.removeMonitor(shiftEvents) }
        shiftEvents = nil
        tap.reset()
    }
}

struct MacPractice: View {
    @State private var model = Composer()
    @State private var translationShortcut = MacTyping.shared.shortcut
    @State private var buffer = PracticeBuffer()
    private var output: String { buffer.text }
    @State private var live = LiveEnglish()
    private var auto: Bool { model.mode == .translate }
    private var visibleOutput: String { output + (auto && live.ready ? live.text : "") }
    private var previewHint: String {
        if !auto { return "选好的文字会填入这里" }
        if let hint=live.previewLabel { return hint }
        if live.busy { return "正在翻译…" }
        return model.writing.manual ? "选好中文，按回车翻译，确认后再填入" : model.language.rawValue + "译文会随原文更新"
    }
    @State private var settings = false
    @AppStorage("guideWasSeen") private var seenGuide=false
    @State private var guide=false
    @State private var center=MacInstallCenter()
    @State private var copied = false
    @State private var configured = false
    @State private var selectedWhenOpened: Engine = .apple
    @FocusState private var keyboardFocus: Bool
    private let sample = "请确认这批货的交期和运费。"
    private var page: Color { .adaptive(0xF4F6F6, 0x182126) }

    var body: some View {
        VStack(spacing: 17) {
            HStack(spacing: 10) {
                Image(nsImage:NSApplication.shared.applicationIconImage)
                    .resizable().frame(width:44,height:44).accessibilityHidden(true)
                Text("随译").font(.system(size: 23, weight: .bold))
                Button {guide=true} label:{ Label("管理输入法",systemImage:"keyboard") }.buttonStyle(.bordered)
                if center.release != nil {Text("有新版").foregroundStyle(Color.jade)}
                Text("社区版").font(.system(size: 13, weight: .medium)).foregroundStyle(Color.mutedInk)
                Spacer()
                #if SUIYI_RIME
                Text(model.usesRime ? "Rime " + (RimeInput.version ?? "") : "基础拼音 · 离线数据不可用")
                    .font(.system(size: 12, weight: .medium)).foregroundStyle(Color.mutedInk)
                    .accessibilityIdentifier("input-engine")
                #endif
                Button { selectedWhenOpened = Keys.preferred; settings = true } label: {
                    Label("输入与翻译", systemImage: "slider.horizontal.3")
                        .padding(.horizontal, 11).padding(.vertical, 8)
                        .background(Color.cap, in: Capsule())
                        .foregroundStyle(Color.jade)
                }.buttonStyle(.plain).keyboardShortcut(",", modifiers: .command)
                .accessibilityIdentifier("mac-settings")
            }
            HStack(alignment: .top, spacing: 20) {
                VStack(spacing: 14) {
                    outputPanel
                    KeyboardView(model: model, changePracticeMode: { mode in
                        if mode != model.mode { buffer.toggleTranslation(model,live:live,accept:false) }
                        keyboardFocus = true
                    })
                        .frame(height: 350).clipShape(.rect(cornerRadius: 16))
                        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.ink.opacity(0.08)))
                }
                sidebar.frame(width: 245)
            }
        }
        .padding(.horizontal, 24).padding(.bottom, 22).padding(.top, 16)
        .frame(maxWidth: 1180, maxHeight: 840)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(Color.ink).tint(Color.jade)
        .background(LinearGradient(colors: [.mist, page, page], startPoint: .topLeading, endPoint: .bottomTrailing)
            .ignoresSafeArea())
        .focusable().focusEffectDisabled().focused($keyboardFocus)
        .onKeyPress(phases: [.down, .repeat], action: physicalKey)
        .onChange(of: settings) {
            if settings { buffer.endShiftHandling() }
            else { model.expressions?.store.refreshPracticeSettings();model.applyWriting(PatternStore.shared.writing);model.shelf?.load();buffer.beginShiftHandling(for: model) }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
            buffer.endShiftHandling()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if !settings { buffer.beginShiftHandling(for: model) }
        }
        .onChange(of: model.liveJob) {
            if buffer.pendingSpace != model.liveJob { buffer.pendingSpace = nil }
            if !settings { model.refreshPractice() }
        }
        .onChange(of: live.phase) {
            guard let job = buffer.pendingSpace else { return }
            if live.phase == .failed || live.phase == .idle { buffer.pendingSpace = nil }
            if live.ready && live.error == nil && !live.rephrasing && !live.retryWording &&
               job == model.liveJob && job == live.job && model.roman.isEmpty {
                buffer.pendingSpace = nil
                model.primary()
            }
        }
        .onChange(of: model.mode) {
            if !settings && auto && model.draft.isEmpty && model.roman.isEmpty {
                live.prepareAutomatic(model.engine)
            }
        }
        .onChange(of: model.roman.isEmpty) {
            if !settings { model.refreshPractice() }
        }
        .onDisappear { buffer.endShiftHandling(); buffer.dropHold(); live.stop() }
        .onAppear {
            if !settings { buffer.beginShiftHandling(for: model) }
            guard !configured else { return }
            configured = true
            if !seenGuide || !CommunityInput.installed {guide=true} else {Task {await center.check(automatic:true)}}
            #if SUIYI_RIME
            model.typingPreferences = .shared
            KeyboardLook.current.reload()
            PatternStore.shared.refreshPracticeSettings()
            model.applyWriting(PatternStore.shared.writing)
            model.shelf = .shared
            model.shelf?.load()
            model.expressions=ExpressionSession(.shared,writes:false)
            model.onPointing = { [weak buffer] in buffer?.pendingSpace = nil }
            #endif
            model.insert = { [buffer] line in buffer.text += line }
            model.erase = { [buffer] in
                if !buffer.text.isEmpty { buffer.text.removeLast() }
            }
            model.networkAllowed = { true }
            live.warmHelium = Cloud.warmHelium
            model.practiceLive = live
            model.remote = { try await Cloud.translate($0, interactive: false) }
            model.changeMode(.chinese)
            model.setEngine(Keys.preferred)
            keyboardFocus = true
            NSApp.activate(ignoringOtherApps: true)
        }
        .onChange(of:center.quitAfterDismissal) {
            if center.quitAfterDismissal {guide=false}
        }
        .sheet(isPresented:$guide,onDismiss:{
            if center.quitAfterDismissal {
                DispatchQueue.main.async {NSApplication.shared.terminate(nil)}
            } else {
                seenGuide=true
                keyboardFocus=true
            }
        }) {CommunityGuide(center:center)}
        .sheet(isPresented: $settings, onDismiss: {
            MacTyping.shared.reload()
            translationShortcut = MacTyping.shared.shortcut
            keyboardFocus = true
            if selectedWhenOpened != Keys.preferred {
                model.setEngine(Keys.preferred)
            }
        }) { MacSettings() }
    }

    private var outputPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 15) {
                Label(auto ? "模拟聊天框 · 自动翻译" : "模拟聊天框", systemImage: "text.bubble")
                    .font(.system(size: 14, weight: .semibold))
                Spacer()
                Button { pasteChinese() } label: { Label("粘贴中文", systemImage: "doc.on.clipboard") }
                    .keyboardShortcut("v", modifiers: .command)
                    .disabled(model.busy)
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(visibleOutput, forType: .string)
                    copied = true
                    Task { try? await Task.sleep(for: .seconds(1.5)); copied = false }
                } label: { Label(copied ? "已复制" : "复制", systemImage: copied ? "checkmark" : "doc.on.doc") }
                    .disabled(visibleOutput.isEmpty || (auto && live.busy))
                Button("清空") {
                    buffer.text = ""
                    buffer.dropHold()
                    model.reset()
                    keyboardFocus = true
                }.keyboardShortcut("k", modifiers: .command)
            }.buttonStyle(.plain).font(.system(size: 13, weight: .medium)).foregroundStyle(Color.jade)
            ScrollView {
                (visibleOutput.isEmpty ? Text(previewHint) : Text(output) + Text(auto ? (live.previewLabel ?? (live.ready ? live.text:"")) : "").underline())
                    .font(.system(size: visibleOutput.isEmpty ? 18 : 22, weight: .medium, design: .rounded))
                    .foregroundStyle(visibleOutput.isEmpty ? Color.mutedInk.opacity(0.85) : Color.ink)
                    .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("mac-output")
            }.scrollBounceBehavior(.basedOnSize)
            HStack(spacing: 8) {
                if auto && live.busy {
                    ProgressView().controlSize(.small)
                    Text("正在更新译文…")
                } else if auto, let error = live.error {
                    if live.needsAuthorization && model.engine.isGoogle {
                        Text("试用窗口需单独授权 Google 密钥，本句未发送。")
                    } else {
                        Text(live.retryMessage ?? (live.ready ? (live.needsAuthorization ? "试用窗口使用本机快译 · 系统输入法单独授权" : "已使用本机快译") : error.rawValue))
                    }
                    if live.needsAuthorization {
                        Button("授权并重试") { model.refreshPractice(force: true, authorize: true) }
                    } else { Button("重新翻译") {
                        buffer.pendingSpace=nil
                        model.refreshPractice(force:true,localOnly:live.job?.engine == .apple)
                    } }
                } else if auto && model.canChangeWording(live) {
                    if live.canRequestOriginal {
                        Button("本机短句 · 用\(model.engine.rawValue)重译") {model.refreshPractice(force:true)}
                    } else {
                        Text(live.retryMessage ?? live.rephraseNotice ?? (live.rephrasing ? "保留上版，正在改写" : "回车确认，Esc 取消")).lineLimit(1)
                    }
                    Spacer()
                    if live.wordingCount > 1 {
                        WordingPager(model:model,live:live) { keyboardFocus = true }
                    }
                    if live.retryWording {Button("用上版") {model.acceptPracticePreview();keyboardFocus=true}}
                    Button(live.rephraseTitle) { model.changeWording(live); keyboardFocus = true }
                        .buttonStyle(.plain).disabled(live.rephrasing)
                        .fontWeight(.semibold).foregroundStyle(Color.jade)
                        .accessibilityIdentifier("change-wording")
                } else if auto {
                    Text(live.ready ? live.source + " · 回车确认，Esc 取消" : "按设置触发翻译 · 仅在这里试打")
                } else {
                    Label("只在此窗口试打，不会发送消息或发帖。", systemImage: "lock")
                }
            }.font(.system(size: 12)).foregroundStyle(Color.mutedInk)
        }
        .padding(18).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color.cap, in: .rect(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.jade.opacity(0.12)))
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("试用模型").font(.system(size: 15, weight: .semibold))
            Picker("试用模型", selection:Binding(get: { model.engine }, set: { value in
                guard value != model.engine else { return }
                buffer.pendingSpace = nil
                model.setEngine(value)
                if auto {
                    if !model.writing.manual && model.draft.isEmpty && model.roman.isEmpty { live.prepareAutomatic(value) }
                    model.refreshPractice(immediate:true)
                }
                keyboardFocus = true
            })) {
                ForEach(Engine.desktopOptions) { engine in Text(engine.desktopTitle).tag(engine) }
            }.pickerStyle(.menu).labelsHidden().accessibilityIdentifier("practice-engine")
                .help("仅影响试用窗口。有原文时会用所选模型翻译当前句。")
            Button {
                model.reset()
                model.changeMode(.translate)
                model.setLanguage(model.writing.language)
                model.insertPaste(sample)
                keyboardFocus = true
            } label: {
                VStack(alignment: .leading, spacing: 7) {
                    HStack {
                        Label(model.writing.style.rawValue+" · 中译"+String(model.writing.language.rawValue.prefix(1)), systemImage: "character.book.closed")
                            .font(.system(size: 13, weight: .semibold))
                        Spacer()
                        Image(systemName: "arrow.down.left")
                    }.foregroundStyle(Color(red:0.82,green:0.96,blue:0.59))
                    Text(sample).font(.system(size: 15, weight: .medium)).lineSpacing(3)
                        .foregroundStyle(Color.white)
                    Text("点击试译 · \(model.engine.rawValue)")
                        .font(.system(size: 12)).foregroundStyle(.white.opacity(0.85))
                }.padding(15).frame(maxWidth: .infinity, alignment: .leading)
                    .background(LinearGradient(colors:[Color(red:0.01,green:0.29,blue:0.27),
                                                       Color(red:0.03,green:0.46,blue:0.39)],
                                               startPoint:.leading,endPoint:.trailing),in:.rect(cornerRadius:15))
                    .contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityIdentifier("try-local")
            Text("在其他应用中用随译").font(.system(size: 14, weight: .semibold))
            Text("Shift 切中英，\(translationShortcut == .original ? "⌥T" : translationShortcut.rawValue) 进出翻译。⇧ Tab 切换模型。点击原文定位，拖选后可删改。⌥0 恢复拼音排序。")
                .font(.system(size: 12.5)).foregroundStyle(Color.mutedInk).lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
            Text(model.engine == .apple ? "本机翻译不发送草稿。" : (model.writing.manual ? "确认翻译后，本句会发送给所选服务。":"停顿或选词后，本句会发送给所选服务，删改可能多次计费。")+"试用模型不影响系统首选。")
                .font(.system(size: 12)).foregroundStyle(Color.mutedInk).lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 2)
            Divider()
            Label("可点屏幕，也可直接打拼音", systemImage: "keyboard")
                .font(.system(size: 13, weight: .medium)).foregroundStyle(Color.mutedInk)
            HStack(spacing: 5) {
                keyHint("空格", "选词")
                Spacer()
                keyHint("↩", auto ? "确认" : "回车")
                Spacer()
                keyHint("1–5", "选词")
            }
        }.padding(.top, 3)
    }

    private func keyHint(_ key: String, _ label: String) -> some View {
        HStack(spacing: 4) {
            Text(key).font(.system(size: 11, weight: .semibold))
                .padding(.horizontal, 5).padding(.vertical, 3)
                .background(Color.cap, in: .rect(cornerRadius: 4))
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.ink.opacity(0.12)))
            Text(label).font(.system(size: 12)).foregroundStyle(Color.mutedInk)
        }
    }

    private func pasteChinese() {
        guard let text = NSPasteboard.general.string(forType: .string), !text.isEmpty else {
            model.error = "剪贴板里没有文字。"; return
        }
        if !model.isDraft { model.changeMode(.translate) }
        model.insertPaste(text)
        keyboardFocus = true
    }

    private func physicalKey(_ event: KeyPress) -> KeyPress.Result {
        if event.key != .space { buffer.consumedSpace = false; buffer.pendingSpace = nil }
        if event.key == .space && event.phase == .repeat && buffer.consumedSpace { return .handled }
        if event.key == .space && event.phase == .down { buffer.consumedSpace = false }
        #if SUIYI_RIME
        if !settings, event.modifiers.intersection([.command,.control]).isEmpty {
            if NSApp.currentEvent?.keyCode == 49,
               MacTyping.shared.matchesTranslationSpace(shift:event.modifiers.contains(.shift),
                                                         option:event.modifiers.contains(.option)) {
                guard event.phase == .down else { return .handled }
                buffer.toggleTranslation(model,live:live,accept:true)
                return .handled
            }
            if NSApp.currentEvent?.keyCode == 29, event.modifiers.contains(.option),
               !event.modifiers.contains(.shift), !model.roman.isEmpty {
                model.forgetCurrentSpelling()
                return .handled
            }
        }
        #endif
        if !settings, event.phase == .down, event.modifiers.intersection([.command, .control, .option]) == .option {
            switch NSApp.currentEvent?.keyCode {
            case 14: model.togglePracticeLanguage()
            case 17: buffer.toggleTranslation(model,live:live,accept:false)
            case 6:
                if model.isDraft { buffer.toggleTranslation(model,live:live,accept:false) }
                model.switchLayout(.pinyin)
            default: break
            }
            if let code = NSApp.currentEvent?.keyCode, [14, 17, 6].contains(code) { return .handled }
        }
        if !settings, event.key == .return, event.modifiers.contains(.option),
           model.mode == .translate, model.canRequest, model.results.isEmpty {
            if event.phase == .down { model.request(localOnly: true) }
            return .handled
        }
        guard !settings, event.modifiers.intersection([.command, .option, .control]).isEmpty else { return .ignored }
        if !model.isDraft { buffer.dropHold() }
        if event.key == .escape {
            if !model.roman.isEmpty { model.discardPinyin() }
            else if auto { model.reset(); model.changeMode(.chinese) }
            else { model.cancel() }
            return .handled
        }
        if model.busy { return .ignored }
        if !model.results.isEmpty {
            if let number = Int(event.characters), number > 0, number <= model.results.count, event.phase == .down {
                model.choose(model.results[number - 1])
                return .handled
            }
            if event.key == .delete { model.cancel(); return .handled }
            return .ignored
        }
        if event.key == .delete || event.key == .deleteForward || event.characters == "\u{7f}" {
            if event.phase == .down { buffer.deletingPinyin = !model.roman.isEmpty }
            if buffer.deletingPinyin && model.roman.isEmpty { return .handled }
            if event.key == .deleteForward && model.roman.isEmpty && auto { model.forwardDelete() }
            else { model.backspace() }
        } else if auto && model.roman.isEmpty && (event.key == .leftArrow || event.key == .rightArrow) {
            model.moveCursor(event.key == .leftArrow ? -1 : 1,extending:event.modifiers.contains(.shift))
        } else if event.key == .return {
            if event.phase == .down { model.primary() }
        } else if event.key == .space {
            if auto && model.layout == .pinyin && model.roman.isEmpty {
                if let job = model.liveJob {
                    buffer.consumedSpace = true
                    if live.retryPreview || live.rephrasing {return .handled}
                    if live.phase == .failed || (live.ready && live.job == job) || live.localOverride(for:job) { buffer.pendingSpace=nil; model.primary() }
                    else {
                        if model.writing.manual {model.primary()}
                        else {
                            buffer.pendingSpace = job
                            model.refreshPractice(immediate:true)
                        }
                    }
                }
            } else if event.phase == .down || model.roman.isEmpty { model.space() }
        } else if let number = Int(event.characters), number > 0, number <= model.candidates.count {
            model.accept(model.candidates[number - 1])
        } else if let ch = event.characters.first, !ch.isNewline && !ch.isWhitespace && !ch.isSymbolControl {
            let raw = NSApp.currentEvent?.characters ?? event.characters
            let text = raw.isEmpty ? event.characters : raw
            let marks = [",":"，", ".":"。", "?":"？", "!":"！", ";":"；"]
            if model.layout == .latin { model.type(text) }
            else if model.roman.isEmpty, ch.isLetter, !event.modifiers.intersection([.shift,.capsLock]).isEmpty {
                model.typeLiteral(text)
            } else if let mark = marks[text], let first = model.candidates.first {
                model.accept(first, followedBy: mark)
            } else { model.type(marks[text] ?? text.lowercased()) }
        } else { return .ignored }
        return .handled
    }
}

private extension Character {
    var isSymbolControl: Bool { unicodeScalars.allSatisfy { CharacterSet.controlCharacters.contains($0) } }
}
