import AppKit
import SwiftUI

/// One short draft, one preview or candidate strip, one action row.
/// Only real content should need another line.
private enum PanelMetrics {
    static let width: CGFloat = 428
    static let manualWidth: CGFloat = 478
    static let defaultHeight: CGFloat = 132
    static let liveHeight: CGFloat = 155
    static let draftHeight: CGFloat = 26
    static let stripHeight: CGFloat = 36
    static let actionHeight: CGFloat = 26
    static let normalClearance: CGFloat = 252
}

@MainActor
private final class PanelHost: NSHostingView<IMEView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor
final class CandidatePanel: NSPanel {
    private var location = NSRect.zero
    private var pendingSize: CGSize?
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    init(session: InputSession) {
        let initial = session.liveMode
            ? NSSize(width: PanelMetrics.width, height: PanelMetrics.liveHeight)
            : NSSize(width: PanelMetrics.manualWidth, height: PanelMetrics.defaultHeight)
        super.init(contentRect: .init(origin: .zero, size: initial),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isOpaque = false
        hasShadow = true
        backgroundColor = .clear
        animationBehavior = .none
        let host = PanelHost(rootView: IMEView(session: session) { [weak self] size in
            // Coalesce measurements from the same layout pass before moving AppKit.
            guard let self, size.height.isFinite, size.height > 20, size.width > 20 else { return }
            let queued = self.pendingSize != nil
            self.pendingSize = CGSize(width: ceil(size.width), height: ceil(size.height))
            if queued { return }
            DispatchQueue.main.async { [weak self] in
                guard let self, let latest = self.pendingSize else { return }
                self.pendingSize = nil
                self.reposition(size: latest)
            }
        })
        host.sizingOptions = []
        contentView = host
    }

    func present(near caret: NSRect) {
        location = caret
        reposition(size: frame.size)
        if !isVisible { orderFrontRegardless() }
    }

    private func reposition(size: CGSize) {
        var origin = location
        if origin == .zero || !origin.minX.isFinite || !origin.minY.isFinite ||
            !NSScreen.screens.contains(where: { $0.frame.contains(origin.origin) }) {
            origin = .init(origin: NSEvent.mouseLocation, size: .init(width: 1, height: 18))
        }
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(origin.origin) }) ?? NSScreen.main else { return }
        let range = screen.visibleFrame.insetBy(dx: 5, dy: 6)
        let width = size.width, height = size.height
        let x = max(range.minX, min(origin.minX - 9, range.maxX - width))
        // Pick the side using space for a normal multi-line draft. Switching
        // between pinyin and a short preview must not flip across the caret.
        let below = origin.minY - 6 - range.minY
        let above = range.maxY - origin.maxY - 5
        let useBelow = below >= max(height, PanelMetrics.normalClearance) || below >= above
        let y = useBelow ? origin.minY - 6 - height : origin.maxY + 5
        let next = NSRect(x: round(x), y: round(max(range.minY, min(y, range.maxY-height))),
                          width: width, height: height)
        guard frame != next else { return }
        setFrame(next, display: true)
        invalidateShadow()
    }
}

private struct IMEView: View {
    let session: InputSession
    let resize: (CGSize) -> Void
    var m: Composer { session.model }
    @State private var readingFullText = false
    @State private var showEmoji=false
    private var choosingEngine: Bool { session.choosingEngine }
    private var engineTitle:String {session.usingSubscription ? CommunityEditor.client.title : m.engine.rawValue}

    // Stay inside the non-activating panel. A pop-up menu can move the
    // first responder away from the editor that owns the marked text.
    private var modelButton: some View {
        Button { session.toggleEnginePicker() } label: {
            HStack(spacing: 4) {
                Text(engineTitle).font(.system(size:12,weight:.medium))
                Image(systemName: choosingEngine ? "chevron.up" : "chevron.down")
                    .font(.system(size:10,weight:.semibold))
            }.padding(.horizontal,7).frame(height:24).foregroundStyle(Color.jade)
                .background(Color.mist, in:.rect(cornerRadius:6)).contentShape(Rectangle())
        }.help("⇧ Tab 切换本句的翻译模型，保留原文和各版译文")
            .accessibilityLabel("切换本句模型，当前 \(engineTitle)")
            .accessibilityIdentifier("choose-engine")
    }

    @ViewBuilder private var modelOptions: some View {
        if choosingEngine {
            VStack(alignment:.leading,spacing:6) {
                Text(session.liveMode ? "本句模型 · 按数字或点选 · Esc 收起" : "仅限本句 · 点选或按数字切换，按翻译后才请求服务")
                    .font(.system(size:11)).foregroundStyle(Color.mutedInk)
                LazyVGrid(columns:Array(repeating:GridItem(.flexible(), spacing:6),count:3),spacing:5) {
                    ForEach(Array(Engine.desktopOptions.enumerated()), id: \.element.id) { i, engine in
                        Button {
                            session.previewWith(engine)
                        } label: {
                            Text("\(i + 1)  \(engine == .helium ? "Helium API" : engine.desktopTitle)")
                                .lineLimit(1).minimumScaleFactor(0.89)
                                .font(.system(size:12,weight:.medium))
                                .frame(maxWidth:.infinity,minHeight:26)
                                .foregroundStyle(!session.usingSubscription && engine == m.engine ? Color.accentInk : Color.jade)
                                .background(!session.usingSubscription && engine == m.engine ? Color.jade : Color.mist,in:.rect(cornerRadius:6))
                                .contentShape(Rectangle())
                        }.help(engine.model).accessibilityIdentifier("engine-" + engine.model)
                    }
                }
                if session.liveMode && m.language == .english && (CommunityEditor.available || session.preferSubscription) {
                    HStack(spacing:10) {
                        Button {session.chooseSubscription()} label:{
                            Label(session.usingSubscription ? CommunityEditor.client.title :
                                  (session.subscriptionWillRewrite ? "用订阅改写" : "用订阅翻译"),
                                  systemImage:session.usingSubscription ? "checkmark.circle.fill" : "sparkles")
                                .font(.system(size:12,weight:.semibold))
                                .padding(.horizontal,10).frame(height:27)
                                .foregroundStyle(session.usingSubscription ? Color.accentInk : Color.jade)
                                .background(session.usingSubscription ? Color.jade : Color.mist,in:.rect(cornerRadius:6))
                                .contentShape(Rectangle())
                        }.disabled(!session.canChooseSubscription)
                            .accessibilityIdentifier("subscription-editor")
                        Text(CommunityEditor.available ? CommunityEditor.client.notice : "服务未就绪，可取消优先").font(.system(size:11)).foregroundStyle(Color.mutedInk)
                        Spacer(minLength:0)
                        Button {session.toggleSubscriptionPreference()} label:{
                            Label("下次优先",systemImage:session.preferSubscription ? "checkmark.square.fill":"square")
                                .font(.system(size:12,weight:.medium)).foregroundStyle(Color.jade)
                                .frame(height:27).contentShape(Rectangle())
                        }.help("仅 Mac 输入法翻英语时生效。下次进入按需模式，确认后才发送，不自动转 API。")
                            .accessibilityValue(session.preferSubscription ? "已开启":"已关闭")
                            .accessibilityIdentifier("prefer-subscription")
                    }
                }
            }
        }
    }

    @ViewBuilder private var liveEditor: some View {
        let live = session.live
        HStack(spacing: 6) {
            ForEach([InputMode.chinese, .translate], id: \.self) { mode in
                Button { session.chooseMode(mode) } label: {
                    Text(mode.rawValue).font(.system(size: 13, weight: .semibold))
                        .padding(.horizontal, 9).padding(.vertical, 5)
                        .foregroundStyle(mode == .translate ? Color.accentInk : Color.mutedInk)
                        .background(mode == .translate ? Color.jade : .clear, in: .rect(cornerRadius: 6))
                }
            }
            ViewThatFits(in:.horizontal) {
                Text(session.toggleHint + " 进出").fixedSize()
                Text(session.toggleHint).fixedSize()
            }.font(.system(size:11)).foregroundStyle(Color.mutedInk).help("进入或退出翻译")
            Spacer(minLength:4)
            if m.roman.isEmpty {
                Button {showEmoji.toggle()}label:{
                    Image(systemName:"face.smiling").foregroundStyle(Color.jade).frame(width:21,height:22)
                }.help("常用表情").accessibilityLabel("常用表情")
            }
            modelButton
            languageButton
            Button("贴中文") { session.paste() }.foregroundStyle(Color.jade)
            Button { session.clear(); session.change(.chinese) } label: {
                Image(systemName: "xmark.circle.fill").font(.system(size: 15))
                    .foregroundStyle(Color.mutedInk).frame(width: 22, height: 22)
            }.accessibilityLabel("退出翻译")
        }.frame(height: 26)
        modelOptions
        if showEmoji && m.roman.isEmpty {
            ScrollView(.horizontal) {
                HStack(spacing:3){
                    ForEach(KeyboardLook.current.available.prefix(32),id:\.self){ symbol in
                        Button(symbol){m.pickEmoji(symbol);session.show()}.font(.system(size:21)).frame(width:32,height:32)
                    }
                }
            }.scrollIndicators(.hidden)
        }
        Divider()
        HStack(alignment: .top, spacing: 8) {
            Text("原文").font(.system(size: 12, weight: .medium)).foregroundStyle(Color.mutedInk).padding(.top,4)
            Group {
                if m.draft.isEmpty && m.roman.isEmpty {
                    Text(session.latin ? "直接写英文，按 Shift 切回拼音" : "输入中文，点原文可改字")
                        .font(.system(size: 14)).foregroundStyle(Color.mutedInk)
                } else {
                    MacDraftEditor(model:m,lines:3,didEdit:{ session.show() })
                        .frame(maxWidth:.infinity,alignment:.leading)
                }
            }
            .frame(maxWidth: .infinity, minHeight: PanelMetrics.draftHeight, alignment: .leading)
        }
        if !m.roman.isEmpty {
            HStack(spacing: 2) {
                ForEach(Array(session.candidates.enumerated()), id: \.offset) { i, option in
                    Button { session.pick(option) } label: {
                        HStack(spacing: 3) {
                            Text("\(i+1)").font(.system(size: 11))
                            Text(option.text).font(.system(size: 15, weight: .medium)).lineLimit(1)
                        }.padding(5).foregroundStyle(i == session.highlight ? Color.jade : .ink)
                         .background(i == session.highlight ? Color.mist : .clear, in: .rect(cornerRadius: 6))
                    }
                }
                Spacer(minLength: 0)
                Button { session.move(-1) } label: { Image(systemName: "chevron.left") }
                    .disabled(session.page == 0)
                Button { session.move(1) } label: { Image(systemName: "chevron.right") }
                    .disabled(!session.hasMore)
            }.frame(maxWidth:.infinity, minHeight:PanelMetrics.stripHeight,
                    maxHeight:PanelMetrics.stripHeight, alignment:.leading)
        }
        // Spelling replaces the idle hint, never a real local or cloud result.
        if m.roman.isEmpty || live.ready || live.localPreview != nil || live.phase == .translating {
            translationStrip(live)
        }
        liveActions(live)
    }

    private func canExpand(_ text:String) -> Bool {
        if readingFullText || text.count > 72 || text.contains("\n") {return true}
        // Wide characters can fill three lines well before the English cutoff.
        let font=NSFont.systemFont(ofSize:16,weight:.medium)
        return (text as NSString).size(withAttributes:[.font:font]).width > (PanelMetrics.width-96)*2.6
    }

    private func translationStrip(_ live:LiveEnglish) -> some View {
        HStack(alignment:.top,spacing:0) {
            if readingFullText && live.ready {
                ScrollView {
                    Text(live.text).font(.system(size:16,weight:.medium)).lineSpacing(3)
                        .fixedSize(horizontal:false,vertical:true)
                        .frame(maxWidth:.infinity,alignment:.leading)
                }.id(live.wordingIndex).frame(height:154)
                    .padding(11).background(Color.mist,in:.rect(cornerRadius:10))
            } else {
                compactTranslation(live)
            }
            if live.ready && canExpand(live.text) {
                Button {readingFullText.toggle()} label:{
                    Image(systemName:readingFullText ? "arrow.down.right.and.arrow.up.left":"arrow.up.left.and.arrow.down.right")
                        .font(.system(size:13,weight:.medium))
                        .frame(width:30,height:40).contentShape(Rectangle()).foregroundStyle(Color.jade)
                }.help(readingFullText ? "收起译文":"展开完整译文")
                    .accessibilityIdentifier("mac-expand-translation")
            }
        }
    }

    @ViewBuilder private func liveActions(_ live:LiveEnglish) -> some View {
        if live.ready {
            if session.copyFailed {
                Text("无法写入剪贴板，请重试复制。").font(.system(size: 12))
            }
            switch session.destination {
            case .selected(let selection):
                HStack(spacing: 8) {
                    Text("已选中文字。想保留原文，请先点选插入位置。")
                        .foregroundStyle(Color.mutedInk).lineLimit(2)
                    Spacer(minLength: 2)
                    Button("替换选中") { _ = session.finishEnglish(.replace(selection)) }
                        .foregroundStyle(Color.jade).fontWeight(.semibold)
                        .help("仅替换刚才选中的文字")
                }.font(.system(size: 12))
            case .verifyEmpty:
                HStack(spacing:8) {
                    Text("请核对正文，已有译文就不要再填。").foregroundStyle(Color.mutedInk)
                    Spacer(minLength:2)
                    Button("确认未写入，补填") { _ = session.finishEnglish(.checkedMissing) }
                        .fontWeight(.semibold).foregroundStyle(Color.jade)
                }.font(.system(size:12))
            case .possiblyInserted:
                Text("光标或正文已变动。请核对正文，缺少译文时可复制粘贴。")
                    .font(.system(size: 12)).foregroundStyle(Color.mutedInk)
            case .moved:
                Text("光标已移动。再次确认可填入当前位置。")
                    .font(.system(size: 12)).foregroundStyle(Color.mutedInk)
            case .unavailable:
                Text("暂时无法确认输入位置。请点回原输入框后再试。")
                    .font(.system(size: 12)).foregroundStyle(Color.mutedInk)
            case .caret, .currentInsertion, .none: EmptyView()
            }
        }
        if let notice = live.retryWording ? live.retryMessage : live.rephraseNotice {
            Text(notice).lineLimit(2).font(.system(size:12)).foregroundStyle(Color.mutedInk)
        }
        if let problem = m.error ?? (live.error != nil ? live.retryMessage ?? live.error?.rawValue : nil) {
            HStack {
                Text(problem).lineLimit(2).font(.system(size: 12))
                    .foregroundStyle(Color.adaptive(0x8B451A,0xFFBD90))
                Spacer()
                if live.needsAuthorization {
                    Button("授权并重试") { session.authorizeAndRetry() }.foregroundStyle(Color.jade)
                } else if live.retryOriginal {
                    Button("重新翻译") { session.retryTranslation() }.foregroundStyle(Color.jade)
                } else {
                    Button("重试") { session.request() }.foregroundStyle(Color.jade)
                }
            }
        }
        HStack(spacing: 8) {
            if session.usingSubscription {
                Text("按需").foregroundStyle(Color.mutedInk).help("只在确认时发送本句，不会自动转 API")
            } else {
                Button(session.autoTranslate ? "自动":"按需") { session.toggleAutomatic() }
                    .foregroundStyle(Color.jade).help(session.autoTranslate ? "改为按需翻译":"改为停顿后翻译")
            }
            if m.canChangeWording(live) {
                Button { session.changeWording() } label: {
                    Label(live.rephraseTitle,systemImage:"arrow.triangle.2.circlepath")
                        .fontWeight(.semibold).foregroundStyle(Color.jade)
                }
                    .disabled(live.rephrasing).accessibilityIdentifier("change-wording")
                    .help(live.retryWording ? "重试刚才的改写，旧版本仍可点选" : "每次点击生成新表达，左右箭头查看已有版本")
                if live.wordingCount > 1 { WordingPager(model:m,live:live) }
            } else if m.engine != .apple {
                Text(session.model.writing.style == .adaptive ? "网感":session.model.writing.style.rawValue).foregroundStyle(Color.mutedInk)
            }
            Spacer(minLength: 0)
            if live.ready {
                let synced = live.placed && session.destination == nil
                if live.canRequestOriginal && m.roman.isEmpty {
                    Button("本机短句 · 用\(m.engine.rawValue)重译") {session.retryTranslation()}
                        .foregroundStyle(Color.jade).help("将这句中文发给所选模型")
                } else if live.wordingCount < 10 && !live.retryWording && !live.rephrasing {
                    Text(["本机快译","本机短句","英文"].contains(live.source) ? live.source :
                         (session.usingSubscription ? (live.source == CommunityEditor.source ? "订阅":"API") :
                         (synced ? "已同步" : (session.inWeChat ? "微信预览" : "仅预览"))))
                        .foregroundStyle(Color.mutedInk)
                }
                Button(session.copiedEnglish ? "已复制" : "复制译文") { session.copyEnglish() }
                    .foregroundStyle(Color.jade).help("复制当前完整译文")
                if !m.roman.isEmpty {
                    Text("空格选词").fontWeight(.semibold).foregroundStyle(Color.jade)
                } else if live.rephrasing {
                    ProgressView().controlSize(.small)
                } else if session.destination != .possiblyInserted && session.destination != .verifyEmpty {
                    if live.retryWording {
                        Button("用上版") { _ = session.finishEnglish() }.foregroundStyle(Color.jade)
                            .help("填入当前显示的上一版，空格或回车可重试改写")
                    } else {
                    Button(session.confirmOnSpace ? (synced ? "空格确认" : "空格填入") : (synced ? "完成 ↩" : "填入 ↩")) { _ = session.finishEnglish() }
                        .fontWeight(.semibold).padding(.horizontal,9).padding(.vertical,5)
                        .background(Color.jade,in:.rect(cornerRadius:7)).foregroundStyle(Color.accentInk)
                        .help("在当前光标处填入，不覆盖已选文字")
                    }
                }
            } else if live.phase == .failed || live.retryPreview {
                Text(live.retryPreview ? "重译后请确认" : (session.confirmOnSpace ? "空格重试" : "回车重试")).foregroundStyle(Color.mutedInk)
            } else if (!session.autoTranslate || live.confirmationOnly) && m.roman.isEmpty && !live.busy {
                Button(session.usingSubscription ? "订阅翻译 ↩" : "翻译 ↩"){session.request()}.disabled(!m.canRequest)
                    .fontWeight(.semibold).foregroundStyle(Color.jade)
            } else {
                Text(session.queuedCommit != nil && live.busy ? "译好后自动填入" :
                     (!m.roman.isEmpty && !session.autoTranslate ? "空格选词" : "空格选词 · 长按填入"))
                    .foregroundStyle(Color.mutedInk)
            }
        }.font(.system(size: 12))
            .frame(minHeight: PanelMetrics.actionHeight, alignment: .center)
    }

    @ViewBuilder private func compactTranslation(_ live:LiveEnglish) -> some View {
        let hint = session.autoTranslate ? "译文会显示在这里" :
            (session.latin ? "按回车翻译" : "选好中文后按空格翻译")
        let content = HStack(alignment:.center,spacing:8) {
            Text("EN").font(.system(size: 12, weight: .bold)).foregroundStyle(Color.jade)
            Text(live.previewLabel ?? (live.ready ? live.text : (live.busy ? "正在翻译…" : hint)))
                .font(.system(size: live.ready ? 16 : 13, weight: live.ready ? .medium : .regular))
                .lineLimit(3).fixedSize(horizontal:false,vertical:true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .multilineTextAlignment(.leading)
                .foregroundStyle(live.ready ? Color.ink : .mutedInk)
            if live.busy || live.rephrasing { ProgressView().controlSize(.small) }
            else if live.ready && m.roman.isEmpty { Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.jade) }
        }.padding(.horizontal, 10).padding(.vertical, 7)
            .frame(minHeight: PanelMetrics.stripHeight)
            .background(Color.mist, in: .rect(cornerRadius: 8)).contentShape(Rectangle())
        if live.ready {
            Button {
                if m.roman.isEmpty { _ = session.finishEnglish() }
                else if let option=session.candidates.dropFirst(session.highlight).first { session.pick(option) }
            } label: { content }
            .disabled(live.rephrasing).accessibilityLabel("确认英文 \(live.text)")
        } else {
            content
        }
    }

    private var languageButton: some View {
        Button { session.toggleEnglish() } label: {
            Text(session.caps ? "ABC" : (session.english ? "英" : "拼")).font(.system(size: 13, weight: .semibold))
                .frame(minWidth: 25, minHeight: 23)
                .foregroundStyle(Color.jade)
                .background(Color.mist, in: .rect(cornerRadius: 6))
        }.accessibilityLabel(session.latin ? "英文输入，点击切回拼音" : "拼音输入，点击切到英文")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: session.liveMode ? 6 : 8) {
            if session.liveMode {
                liveEditor
            } else {
                manualEditor
            }
        }.padding(.horizontal, session.liveMode ? 10 : 12)
            .padding(.vertical, session.liveMode ? 8 : 12)
            .frame(width: session.liveMode ? PanelMetrics.width : PanelMetrics.manualWidth)
            .fixedSize(horizontal: false, vertical: true)
            .background(Color.panel, in: .rect(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.ink.opacity(0.16)))
            .buttonStyle(.plain).font(.system(size: 13)).foregroundStyle(Color.ink)
            .onChange(of:m.draft) {readingFullText=false}
            .onGeometryChange(for: CGSize.self) { $0.size } action: { resize($0) }
    }

    @ViewBuilder private var manualEditor: some View {
            HStack(spacing: 5) {
                Text("随译").font(.system(size: 14, weight: .bold)).foregroundStyle(Color.jade)
                ForEach([InputMode.translate, .chinese], id: \.self) { mode in
                    Button { session.chooseMode(mode) } label: {
                        Text(mode.rawValue).font(.system(size: 13, weight: .semibold))
                            .padding(.horizontal, 8).padding(.vertical, 5)
                            .foregroundStyle(m.mode == mode ? Color.accentInk : Color.ink)
                            .background(m.mode == mode ? Color.jade : Color.clear, in: .rect(cornerRadius: 7))
                            .contentShape(Rectangle())
                    }
                }
                Spacer(minLength: 2)
                if m.isDraft { modelButton }
                languageButton
                if m.mode == .translate {
                    Button("手动") { session.toggleAutomatic() }.foregroundStyle(Color.jade)
                }
                if m.isDraft {
                    Button { session.paste() } label: {
                        Label("贴中文", systemImage: "doc.on.clipboard")
                    }.disabled(m.busy).foregroundStyle(Color.jade)
                }
                Button { session.clear(); session.change(.chinese) } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 15)).foregroundStyle(Color.mutedInk)
                        .frame(width: 23, height: 23)
                }.accessibilityLabel("取消本次输入")
            }
            if m.isDraft { modelOptions }
            if !m.draft.isEmpty || !m.roman.isEmpty {
                MacDraftEditor(model:m,didEdit:{ session.show() })
                    .frame(maxWidth:.infinity,alignment:.leading)
            }
            if m.busy {
                HStack {
                    ProgressView().controlSize(.small)
                    Text(m.source + " · " + "正在翻译")
                    Spacer()
                    Button("取消  Esc") { m.cancel() }.foregroundStyle(Color.jade)
                }.padding(.vertical, 6)
            } else if !m.results.isEmpty {
                ScrollView {
                    VStack(spacing: 6) {
                        ForEach(Array(m.results.enumerated()), id: \.offset) { index, result in
                            Button { session.choose(result) } label: {
                                HStack(alignment: .top, spacing: 9) {
                                    Text(String(index+1)).font(.system(size: 12, weight: .semibold))
                                        .frame(width: 20, height: 20).background(Color.mist, in: .circle)
                                        .foregroundStyle(Color.jade)
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(result.text).font(.system(size: 15, weight: .medium))
                                            .fixedSize(horizontal: false, vertical: true)
                                        if !result.meaning.isEmpty {
                                            Text(result.meaning).font(.system(size: 12))
                                                .fixedSize(horizontal: false, vertical: true)
                                                .foregroundStyle(Color.mutedInk)
                                        }
                                    }.frame(maxWidth: .infinity, alignment: .leading)
                                    Image(systemName: "arrow.up.forward").foregroundStyle(Color.jade)
                                }.multilineTextAlignment(.leading).padding(9)
                                    .background(Color.cap, in: .rect(cornerRadius: 8)).contentShape(Rectangle())
                            }
                        }
                    }
                }.frame(height: 114).scrollBounceBehavior(.basedOnSize)
                HStack {
                    Button("返回编辑  Esc") { m.cancel() }
                    Spacer()
                    Text(m.source + " · 按数字或点选填入译文").foregroundStyle(Color.jade)
                }
            } else {
                if let problem = m.error {
                    HStack {
                        Text(problem).font(.system(size: 12)).foregroundStyle(Color.adaptive(0xAB4514, 0xFDC191))
                        if problem == TranslationIssue.lockedKey.rawValue {
                            Spacer()
                            Button("授权并重试") { session.authorizeAndRetry() }
                                .padding(6).background(Color.mist, in: .rect(cornerRadius: 6))
                                .foregroundStyle(Color.jade)
                        }
                    }
                }
                if !m.roman.isEmpty {
                    HStack(spacing: 4) {
                        ForEach(Array(session.candidates.enumerated()), id: \.offset) { index, option in
                            Button { session.pick(option) } label: {
                                HStack(spacing: 3) {
                                    Text(String(index+1)).font(.system(size: 11))
                                    Text(option.text).font(.system(size: 16, weight: .medium))
                                        .lineLimit(1).truncationMode(.tail)
                                }.padding(5).foregroundStyle(index == session.highlight ? Color.jade : Color.ink)
                                    .background(index == session.highlight ? Color.mist : Color.clear, in: .rect(cornerRadius: 6))
                            }
                        }
                        Spacer(minLength: 0)
                        Button { session.move(-1) } label: { Image(systemName: "chevron.left") }
                            .disabled(session.page == 0)
                        Button { session.move(1) } label: { Image(systemName: "chevron.right") }
                            .disabled(!session.hasMore)
                    }.frame(height: 30)
                } else if m.draft.isEmpty {
                    Text("输入全拼，空格选词")
                        .foregroundStyle(Color.mutedInk)
                }
                Divider()
                HStack(spacing: 8) {
                    if m.isDraft {
                        if m.engine != .apple {
                            Text(session.model.writing.style == .adaptive ? "网感":session.model.writing.style.rawValue).foregroundStyle(Color.mutedInk)
                        }
                    }
                    Spacer(minLength: 1)
                    Text(session.toggleHint + " 进出").foregroundStyle(Color.mutedInk)
                    if m.roman.isEmpty && m.isDraft {
                        if m.engine != .apple {
                            Button("本机快译 ⌥↩") { session.request(localOnly: true) }
                                .disabled(!m.canRequest).foregroundStyle(Color.jade)
                                .padding(.horizontal, 7).padding(.vertical, 5)
                                .background(Color.mist, in: .rect(cornerRadius: 7))
                        }
                        Button { session.request() } label: {
                            Text("翻译 ↩").fontWeight(.semibold)
                                .padding(.horizontal, 8).padding(.vertical, 5)
                                .foregroundStyle(m.canRequest ? Color.accentInk : Color.mutedInk)
                                .background(m.canRequest ? Color.jade : .board, in: .rect(cornerRadius: 7))
                        }.disabled(!m.canRequest)
                    } else { Text("空格选词").foregroundStyle(Color.mutedInk) }
                }.font(.system(size: 12))
            }
    }
}
