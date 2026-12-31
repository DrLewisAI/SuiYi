import SwiftUI
import Translation

struct KeyboardView: View {
    @Bindable var model: Composer
    var globe: AnyView? = nil
    #if os(macOS)
    var changePracticeMode: ((InputMode) -> Void)?
    #else
    var updateHeight: (() -> Void)?
    /// Supplied by the keyboard extension (via UIInputViewController.dismissKeyboard)
    /// and by the in-app practice screen (to collapse the embedded keyboard).
    var dismissKeyboard: (() -> Void)? = nil
    private enum Page { case keys, words, emoji, translation }
    @State private var page:Page = .keys
    @State private var choosingService=false
    private var emoji:Bool {page == .emoji}
    private func showing(_ item:Page)->Binding<Bool> {
        Binding(get:{ page == item },set:{ show in page = show ? item : .keys })
    }
    #endif
    var body: some View {
        GeometryReader { geo in
            let small = geo.size.height < 277
            #if os(iOS)
            let gap: CGFloat = 1
            let edge: CGFloat = PhoneBoard.side
            #else
            let gap: CGFloat = small ? 2 : 4
            let edge: CGFloat = 5
            #endif
            VStack(spacing:gap) {
                #if os(iOS)
                HStack(spacing:5) {
                    if !model.isDraft && !model.roman.isEmpty {
                        Button {
                            model.phoneTouches.finishLetter()
                            model.changeMode(.translate)
                        } label: {
                            Image(systemName:"translate").font(.system(size:19,weight:.semibold))
                                .foregroundStyle(Color.jade).frame(width:45).frame(maxHeight:.infinity)
                                .background(Color.cap.opacity(0.84),in:.rect(cornerRadius:11))
                                .accessibilityLabel("翻译")
                        }.accessibilityIdentifier("mode-翻译")
                    } else {
                        header.frame(width:geo.size.width < 365 ? 103 : 129)
                    }
                    if model.isDraft && !model.directLatin { draftBar }
                    else { phoneSpellingBar }
                }.frame(height:small ? 31 : 42)
                #else
                header.frame(height: small ? 27 : 33)
                #endif
                if model.busy { waiting }
                else if !model.results.isEmpty { previews }
                else {
                    #if os(iOS)
                    if page == .translation, let live=model.phoneLive,model.canChangeWording(live) {
                        PhoneTranslationDetail(model:model,live:live,presented:showing(.translation))
                    } else {
                        if model.isDraft {
                            Group {
                                if choosingService && !model.directLatin { serviceRow }
                                else if model.phoneLiveActive, let live = model.phoneLive { liveBar(live,compact:small) }
                                else { phoneInfo }
                            }.frame(height:small ? 31 : 43)
                        }
                        if page == .words && !model.roman.isEmpty {
                            PhoneChoicePanel(model:model,expanded:showing(.words))
                        } else {
                            PhoneCandidateStrip(model:model,expanded:showing(.words),compact:small)
                                .frame(height:small ? 31 : 44)
                            if emoji && model.roman.isEmpty {
                                PhoneEmojiPanel(model:model,visible:showing(.emoji))
                            } else {
                                KeyRows(model:model,globe:globe,small:small)
                            }
                        }
                    }
                    #else
                    if model.isDraft { draftBar.frame(height:small ? 25 : 32) }
                    candidateBar.frame(height: small ? 25 : 34)
                    KeyRows(model: model, globe: globe, small: small)
                    #endif
                }
            }
            .padding(.horizontal, 3)
            .padding(.top, small ? 2 : edge)
            .padding(.bottom, small ? 3 : edge)
            .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
            .background(Color.board)
            .foregroundStyle(Color.ink)
            .tint(Color.jade)
            .buttonStyle(.plain)
            .dynamicTypeSize(.medium ... .xLarge)
        }
        #if os(iOS)
        .onChange(of: model.phoneJob, initial: true) { model.refreshPhoneLive() }
        .onChange(of: model.roman.isEmpty) {
            page = .keys
            model.refreshPhoneLive()
        }
        .onChange(of: model.mode) {
            choosingService=false
            page = .keys
            updateHeight?()
        }
        .onChange(of: model.layout) { page = .keys; choosingService=false }
        .onChange(of: model.roman) { choosingService=false }
        .onChange(of: model.draft) { choosingService=false }
        .onChange(of: model.engine) { choosingService=false }
        .onDisappear {choosingService=false}
        .onChange(of: model.language) { page = .keys }
        .onChange(of: model.draft.isEmpty) { if model.draft.isEmpty && page == .translation {page = .keys} }
        .onChange(of: model.phoneLive?.phase) { model.settlePhoneCommit() }
        #endif
        .background {
            if let pending = model.pendingLocal {
                Color.clear.id(pending.id)
                    .translationTask(source: Language.source, target: pending.job.language.locale) { session in
                        await model.translateLocal(session, task: pending)
                    }
            }
        }
    }

    #if os(iOS)
    private var phoneSpellingBar: some View {
        HStack(spacing:1) {
            if !model.roman.isEmpty {
                PhoneReadingEditor(model:model)
                    .frame(maxWidth:.infinity,maxHeight:.infinity)
                Button { model.clearPhoneDraft() } label: {
                    Image(systemName:"xmark.circle.fill").foregroundStyle(Color.mutedInk)
                        .frame(width:32).frame(maxHeight:.infinity).contentShape(Rectangle())
                }.accessibilityLabel("清空拼音").accessibilityIdentifier("clear-pinyin")
                Button {
                    if model.chineseSymbols { model.returnToLetters() }
                    model.type("'")
                } label: {
                    Text("分词").font(.system(size:14,weight:.medium))
                        .frame(width:41).frame(maxHeight:.infinity).contentShape(Rectangle())
                }.accessibilityLabel("分词").accessibilityIdentifier("syllable-break")
            } else {
                if model.canUndoClear && !model.isDraft {
                    Button { model.undoPhoneClear() } label: {
                        Label("撤销清空",systemImage:"arrow.uturn.backward")
                            .font(.system(size:14,weight:.semibold)).foregroundStyle(Color.jade)
                            .frame(maxHeight:.infinity)
                    }.accessibilityIdentifier("undo-clear")
                }
                Spacer(minLength:0)
                Button {
                    model.phoneTouches.finishLetter()
                    if model.roman.isEmpty { page = emoji ? .keys : .emoji }
                } label: {
                    Image(systemName:emoji ? "keyboard" : "face.smiling")
                        .font(.system(size:21,weight:.regular))
                        .foregroundStyle(emoji ? Color.jade : Color.ink)
                        .frame(width:46).frame(maxHeight:.infinity).contentShape(Rectangle())
                }.accessibilityLabel(emoji ? "返回键盘" : "表情").accessibilityIdentifier("show-emoji")
            }
            Divider().padding(.vertical,9).padding(.horizontal,2)
            ForEach([-1,1],id:\.self) { step in
                Button {
                    model.phoneTouches.finishLetter()
                    model.slidePhoneCaret(step)
                } label: {
                    Image(systemName:step < 0 ? "chevron.left" : "chevron.right")
                        .font(.system(size:16,weight:.medium))
                        .frame(width:41).frame(maxHeight:.infinity).contentShape(Rectangle())
                }.buttonRepeatBehavior(.enabled)
                 .accessibilityLabel(step < 0 ? "左移光标" : "右移光标")
                 .accessibilityIdentifier(step < 0 ? "caret-left" : "caret-right")
            }
            if dismissKeyboard != nil {
                Divider().padding(.vertical,9).padding(.leading,2)
                dismissKey
            }
        }.padding(.leading,6).frame(maxWidth:.infinity,maxHeight:.infinity)
    }

    /// UIKit requires a custom keyboard to call dismissKeyboard() to hide
    /// itself; it cannot resign the host field's responder directly.
    private var dismissKey: some View {
        Button {
            model.phoneTouches.finishLetter()
            dismissKeyboard?()
        } label: {
            Image(systemName:"keyboard.chevron.compact.down")
                .font(.system(size:19,weight:.medium))
                .foregroundStyle(Color.ink)
                .frame(width:32).frame(maxHeight:.infinity).contentShape(Rectangle())
        }
        .accessibilityLabel("收起键盘")
        .accessibilityHint("隐藏键盘，已输入的内容会保留")
        .accessibilityIdentifier("dismiss-keyboard")
    }

    private var provider:some View {
        Button {
            model.phoneTouches.finishLetter()
            model.cancelPendingPhoneCommit()
            choosingService=true
        } label:{
            HStack(spacing:3) {
                Text(model.engine.rawValue).lineLimit(1).minimumScaleFactor(0.85)
                Image(systemName:"chevron.down").font(.system(size:9,weight:.bold))
            }.font(.system(size:12,weight:.semibold)).foregroundStyle(Color.jade)
                .padding(.horizontal,5).frame(minHeight:27)
                .background(Color.cap,in:.rect(cornerRadius:8))
                .frame(maxHeight:.infinity).contentShape(Rectangle())
        }.accessibilityLabel("本句模型，"+model.engine.rawValue)
            .accessibilityHint("切换本句翻译服务").accessibilityIdentifier("provider")
            .fixedSize(horizontal:true,vertical:false)
    }

    private var serviceRow:some View {
        HStack(spacing:4) {
            Text("仅本句").font(.system(size:12,weight:.medium)).foregroundStyle(Color.mutedInk)
            ForEach([Engine.deepSeek,.helium,.apple]) { item in
                let selected=model.engine==item
                Button {
                    choosingService=false
                    model.choosePhoneProvider(item)
                } label:{
                    Text(item.rawValue).lineLimit(1).minimumScaleFactor(0.75)
                        .font(.system(size:14,weight:.semibold))
                        .foregroundStyle(selected ? Color.accentInk:Color.jade)
                        .frame(maxWidth:.infinity,maxHeight:.infinity)
                        .background(selected ? Color.jade:Color.cap,in:.rect(cornerRadius:9))
                        .contentShape(Rectangle())
                }.accessibilityAddTraits(selected ? .isSelected:[])
                    .accessibilityIdentifier("provider-"+item.rawValue)
                    .accessibilityHint(item == .apple ? "只在本机翻译":"把本句交给"+item.rawValue+"翻译")
            }
            Button { choosingService=false } label:{
                Image(systemName:"xmark").font(.system(size:14,weight:.semibold))
                    .foregroundStyle(Color.mutedInk).frame(width:33).frame(maxHeight:.infinity)
                    .contentShape(Rectangle())
            }.accessibilityLabel("取消切换").accessibilityIdentifier("provider-close")
        }.padding(.leading,7).padding(.vertical,2)
            .background(Color.mist,in:.rect(cornerRadius:10))
    }

    private var phoneInfo: some View {
        HStack {
            if model.directLatin { Image(systemName:"keyboard") } else {provider}
            Text(model.directLatin ? "英文直接输入" : "本机翻译")
            Spacer()
            if model.directLatin {
                Button("切回拼音") { model.togglePracticeLanguage() }.foregroundStyle(Color.jade)
            }
        }.font(.system(size:14,weight:.medium)).foregroundStyle(Color.mutedInk)
            .padding(.horizontal,12).frame(maxHeight:.infinity)
            .background(Color.panel,in:.rect(cornerRadius:9))
    }

    private func liveBar(_ live: LiveEnglish, compact: Bool) -> some View {
        HStack(spacing: 4) {
            provider
            Button {
                model.togglePhoneSync()
            } label: {
                Text(model.phoneSync ? "同步" : "预览")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.jade).padding(.horizontal, 6).frame(minHeight: 27)
                    .background(Color.cap, in: .rect(cornerRadius: 7))
            }.accessibilityLabel(model.phoneSync ? "同步上屏，点按改为仅预览" : "只预览，点按改为同步上屏")
            let problem = live.error ?? (live.ready ? nil : model.phoneAccessProblem)
            let sending = live.phase == .translating && problem == nil
            if sending { ProgressView().controlSize(.small) }
            let hint = model.phonePaused ? "已保留原文，轻点继续翻译" : problem?.rawValue ?? (model.pendingPhoneCommit != nil ? "译好后自动填入" :
                (sending ? "正在翻译…" : (model.writing.manual ? "选词后点翻译，确认再填入" : (!model.roman.isEmpty ? "空格选词，停顿后试译" : "选词后自动翻译"))))
            if model.canChangeWording(live) {
                PhoneWordingPreview(model:model,live:live,compact:compact)
                    .frame(maxWidth:.infinity,maxHeight:.infinity)
                if live.text.count>22 || model.draft.count>16 {
                    Button {page = .translation} label:{
                        Image(systemName:"arrow.up.left.and.arrow.down.right")
                            .font(.system(size:16,weight:.medium))
                            .foregroundStyle(Color.jade).frame(width:37)
                            .frame(maxHeight:.infinity).contentShape(Rectangle())
                    }.accessibilityLabel("展开译文").accessibilityIdentifier("expand-translation")
                } else if live.source == "本机短句" {
                    Text("本机").font(.system(size:11,weight:.medium)).foregroundStyle(Color.jade)
                        .accessibilityLabel("本机短句")
                }
            } else {
                Button {
                    if model.phonePaused { model.resumePhonePreview() }
                    else if live.ready {
                        if model.roman.isEmpty { model.acceptPhoneLive() }
                        else { model.space() }
                    }
                    else if live.phase == .failed || ((model.writing.manual || live.confirmationOnly) && model.canRequest && !live.busy) { model.refreshPhoneLive(force:true) }
                } label: {
                    Text(problem != nil || model.pendingPhoneCommit != nil ? hint : (live.previewLabel ?? (live.ready ? live.text : hint)))
                        .font(.system(size:live.text.isEmpty ? 13 : 15,weight:.medium))
                        .foregroundStyle(problem != nil ? Color.adaptive(0x934113,0xFFBF8C) : (live.ready ? Color.ink : Color.mutedInk))
                        .minimumScaleFactor(0.85).lineLimit(compact ? 1 : 2)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth:.infinity,alignment:.leading)
                        .contentShape(Rectangle())
                }.accessibilityIdentifier("live-translation")
                if live.phase == .failed { Image(systemName:"arrow.clockwise").foregroundStyle(Color.jade) }
            }
            if model.canChangeWording(live) {
                Button {
                    model.changeWording(live)
                } label: {
                    HStack(spacing:3) {
                        if live.rephrasing { ProgressView().controlSize(.small) }
                        else { Image(systemName:"arrow.triangle.2.circlepath") }
                        Text(live.rephraseTitle).lineLimit(1)
                    }.font(.system(size:12,weight:.semibold))
                        .frame(width:78).frame(maxHeight:.infinity)
                        .background(Color.cap,in:.rect(cornerRadius:8)).padding(.vertical,3)
                        .contentShape(Rectangle()).foregroundStyle(Color.jade)
                }.disabled(live.rephrasing)
                    .accessibilityLabel(live.rephraseTitle).accessibilityIdentifier("change-wording")
                    .accessibilityHint("生成新表达，左右箭头可查看之前的版本")
            }
        }.padding(.horizontal,7).frame(maxHeight:.infinity).background(Color.mist,in:.rect(cornerRadius:9))
    }
    #endif

    private func modeTitle(_ item: InputMode) -> String {
        #if os(iOS)
        if item == .chinese && model.mode == .chinese && model.layout == .latin { return "英文" }
        #endif
        return item.rawValue
    }

    private var header: some View {
        HStack(spacing: 7) {
            HStack(spacing: 2) {
                ForEach(InputMode.allCases, id: \.self) { mode in
                    let selected = model.mode == mode
                    Button {
                        #if os(macOS)
                        if let changePracticeMode { changePracticeMode(mode) }
                        else { model.changeMode(mode) }
                        #else
                        model.phoneTouches.finishLetter()
                        page = .keys
                        model.changeMode(mode)
                        #endif
                    } label: {
                        HStack(spacing:3) {
                            #if os(iOS)
                            if mode == .translate {
                                Image(systemName:"arrow.left.arrow.right")
                                    .font(.system(size:11,weight:.bold)).accessibilityHidden(true)
                            }
                            #endif
                            Text(modeTitle(mode))
                                .font(.system(size: 14, weight: selected ? .semibold : .medium))
                                .minimumScaleFactor(0.85).lineLimit(1)
                        }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(selected ? (mode == .translate ? Color.jade : Color.cap) : .clear, in: .rect(cornerRadius: 9))
                            .foregroundStyle(selected ? (mode == .translate ? Color.accentInk : Color.jade) : .mutedInk)
                            .contentShape(Rectangle())
                    }
                    .accessibilityIdentifier("mode-\(mode.rawValue)")
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }.padding(3).background(Color.function.opacity(0.56), in: .rect(cornerRadius: 12))
            #if os(macOS)
            if model.mode == .translate && model.engine != .apple && model.results.isEmpty {
                Button("本机快译") { model.request(localOnly:true) }
                    .font(.system(size:13, weight:.semibold)).disabled(!model.canRequest)
                    .padding(.horizontal,8).frame(maxHeight:.infinity)
                    .background(Color.cap,in:.rect(cornerRadius:8))
            }
            Text(model.isDraft ? model.engine.rawValue : (model.usesRime ? "Rime" : "随译"))
                .font(.system(size:13,weight:.semibold)).foregroundStyle(Color.jade).padding(.horizontal,8)
            #endif
        }
    }

    private var draftBar: some View {
        HStack(spacing: 6) {
                Menu {
                    Section("目标语言") {
                        ForEach(Language.allCases, id: \.self) { language in
                            Button { model.setLanguage(language) } label: {
                                if language == model.language { Label(language.rawValue, systemImage: "checkmark") }
                                else { Text(language.rawValue) }
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        #if os(iOS)
                        Text(model.language.rawValue)
                        #else
                        Text("\(model.language.rawValue) · \(model.tone.rawValue)")
                        #endif
                        Image(systemName: "chevron.down").font(.system(size: 10))
                    }.font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.jade)
                }.fixedSize(horizontal: true, vertical: false)
                 .accessibilityIdentifier("target-language")
            Divider().padding(.vertical, 7)
            #if os(iOS)
            if model.roman.isEmpty && !model.canUndoClear {
                Button {page=emoji ? .keys:.emoji}label:{
                    Image(systemName:emoji ? "keyboard":"face.smiling")
                        .foregroundStyle(Color.jade).frame(width:28,height:36).contentShape(Rectangle())
                }.accessibilityLabel("常用表情")
            }
            if model.canUndoClear {
                Button { model.undoPhoneClear() } label: {
                    Label("撤销清空",systemImage:"arrow.uturn.backward")
                        .font(.system(size:14,weight:.semibold)).foregroundStyle(Color.jade)
                        .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.leading)
                }.accessibilityIdentifier("undo-clear")
            } else if model.draft.isEmpty && model.roman.isEmpty {
                Text("输入中文")
                    .font(.system(size:14)).foregroundStyle(Color.mutedInk)
                    .frame(maxWidth:.infinity,alignment:.leading).lineLimit(1)
            } else {
                PhoneReadingEditor(model:model).frame(maxWidth:.infinity,maxHeight:.infinity)
                Button { model.clearPhoneDraft() } label: {
                    Image(systemName:"xmark.circle.fill").foregroundStyle(Color.mutedInk).frame(width:32,height:32)
                }.accessibilityLabel("清空草稿").accessibilityIdentifier("clear-draft")
            }
            #else
            if model.draft.isEmpty && model.roman.isEmpty {
                Text(model.layout == .latin ? "直接输入英文" : "输入中文，点原文可改字")
                    .font(.system(size:14)).foregroundStyle(Color.mutedInk)
                    .frame(maxWidth:.infinity,alignment:.leading).lineLimit(1)
            } else {
                MacDraftEditor(model:model,lines:1)
                    .frame(maxWidth:.infinity,alignment:.leading)
                Button { model.reset() } label: {
                    Image(systemName:"xmark.circle.fill").foregroundStyle(Color.mutedInk).frame(width:29,height:29)
                }.accessibilityLabel("清空草稿")
            }
            #endif
            #if os(iOS)
            if dismissKeyboard != nil {
                Divider().padding(.vertical, 7)
                dismissKey
            }
            #endif
        }.padding(.horizontal, 10).background(Color.panel, in: .rect(cornerRadius: 9))
    }

    #if os(macOS)
    @ViewBuilder private var candidateBar: some View {
        if let error = model.error {
            Button { model.error = nil } label: {
                HStack(spacing: 5) {
                    Image(systemName: "exclamationmark.circle")
                    Text(error).lineLimit(2).minimumScaleFactor(0.78)
                    Spacer()
                    Image(systemName: "xmark")
                }.font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Color.adaptive(0x8A3D12, 0xFFBE90))
                    .padding(.horizontal, 6).contentShape(Rectangle())
            }
        } else if !model.roman.isEmpty {
            ScrollView(.horizontal) {
                LazyHStack(spacing: 0) {
                    #if os(macOS)
                    if !model.isDraft {
                        Text(model.reading).font(.system(size:14,weight:.medium))
                            .foregroundStyle(Color.mutedInk).padding(.horizontal,8)
                            .lineLimit(1).truncationMode(.middle).frame(maxWidth:104,minHeight:28)
                        Divider().padding(.vertical,5)
                    }
                    #endif
                    ForEach(model.candidates, id: \.self) { choice in
                        Button { model.accept(choice) } label: {
                            Text(choice.text).font(.system(size: 19, weight: .medium))
                                .fixedSize().padding(.horizontal, 11).frame(minHeight: 31)
                                .foregroundStyle(choice == model.candidates.first ? Color.jade : .ink)
                                .background(choice == model.candidates.first ? Color.mist : .clear,in:.rect(cornerRadius:6))
                                .contentShape(Rectangle())
                        }.accessibilityIdentifier("candidate-\(choice.text)")
                        .onAppear {
                            if model.hasAdditionalCandidates && choice == model.candidates.last { model.loadMoreCandidates() }
                        }
                    }
                }
            }.id(model.reading).scrollIndicators(.hidden)
        } else {
            HStack(spacing: 0) {
                let marks = ["，", "。", "？", "！", "、", "…", "😂", "😭", "👍"]
                ForEach(marks, id: \.self) { mark in
                    Button { model.type(mark) } label: {
                        Text(mark).font(.system(size: 19)).frame(maxWidth: .infinity, maxHeight: .infinity)
                            .contentShape(Rectangle())
                    }
                }
            }
        }
    }

    #endif

    private var waiting: some View {
        VStack(spacing: 14) {
            ProgressView()
            Text("\(model.source) 正在处理…").font(.subheadline)
            Button("取消，返回编辑") { model.cancel() }.foregroundStyle(Color.jade)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var previews: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                Button { model.cancel() } label: {
                    Label("编辑", systemImage: "chevron.left").font(.system(size: 14, weight: .medium))
                }.foregroundStyle(Color.jade).fixedSize()
                Text(model.draft)
                    .font(.system(size: 14)).lineLimit(1)
                Spacer(minLength: 0)
                Text(model.source).font(.system(size: 12)).foregroundStyle(Color.mutedInk).fixedSize()
            }.padding(.horizontal, 6).frame(minHeight: 24)
            ScrollView {
                VStack(spacing: 6) {
                    ForEach(Array(model.results.enumerated()), id: \.offset) { index, item in
                        Button { model.choose(item) } label: {
                            HStack(spacing: 7) {
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(item.text)
                                        .font(.system(size: 20, weight: .medium))
                                        .fixedSize(horizontal: false, vertical: true)
                                    HStack(alignment: .top, spacing: 7) {
                                        Text(model.job.labels.indices.contains(index) ? model.job.labels[index] : "").font(.system(size: 11, weight: .bold))
                                            .foregroundStyle(Color.jade)
                                            .padding(.horizontal, 5).padding(.vertical, 2)
                                            .background(Color.mist, in: .rect(cornerRadius: 4)).fixedSize()
                                        if !item.meaning.isEmpty {
                                            Text(item.meaning).font(.system(size: 12)).foregroundStyle(Color.mutedInk)
                                                .fixedSize(horizontal: false, vertical: true)
                                        }
                                    }
                                }.frame(maxWidth: .infinity, alignment: .leading)
                                Image(systemName: "arrow.up.forward.circle.fill")
                                    .font(.system(size: 22)).foregroundStyle(Color.jade)
                            }.multilineTextAlignment(.leading)
                                .padding(.vertical, 9).padding(.horizontal, 12)
                                .background(Color.cap, in: .rect(cornerRadius: 11))
                                .contentShape(Rectangle())
                        }.accessibilityIdentifier("result-\(index)")
                    }
                }
            }.scrollIndicators(.visible)
            HStack {
                Image(systemName: "hand.tap")
                Text("点选填入\(model.job.language.rawValue)，不会自动发送")
                Spacer()
                if model.engine != .apple && model.source == model.engine.rawValue {
                    Button("重新生成") { model.request() }.foregroundStyle(Color.jade)
                }
            }.font(.system(size: 12, weight: .medium))
                .foregroundStyle(Color.mutedInk).padding(.horizontal, 7).frame(minHeight: 20)
        }.padding(.vertical, 2)
    }
}
