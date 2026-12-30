import SwiftUI
import Translation

struct MacSettings: View {
    @Environment(\.dismiss) private var dismiss
    @State private var selected: Engine = Keys.preferred
    @State private var tab = 0
    @State private var key = ""
    @State private var saved = false
    @State private var feedback = ""
    @State private var deleting = false
    @State private var target: Language = .english
    @State private var configuration: TranslationSession.Configuration?
    @State private var preparing = false

    var body: some View {
        VStack(alignment: .leading,spacing: 16) {
            Picker("设置",selection:$tab) {
                Text("输入习惯").tag(0)
                Text("翻译服务").tag(1)
                Text("资料与偏好").tag(4)
                Text("个人表达").tag(3)
            }.pickerStyle(.segmented).labelsHidden().disabled(preparing)
            if tab == 0 { TypingOptions() }
            else if tab == 3 {PatternSettings()}
            else if tab == 4 {PilotSettings()}
            else { translationSettings }
        }
        .padding(22).frame(width: 602, height: 542)
        .tint(Color.jade)
    }

    private var translationSettings: some View {
        VStack(alignment: .leading, spacing: 16) {
            Picker("首选服务", selection: $selected) {
                ForEach(Engine.desktopOptions) { engine in
                    Text(engine.desktopTitle).tag(engine)
                }
            }.pickerStyle(.menu).disabled(preparing)
            if selected == .apple {
                Text("本机翻译").font(.headline)
                Text("日常中文可直接用 Apple 翻译。网感翻译可选择 DeepSeek 或 Gemini。")
                    .lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Picker("中文译成", selection: $target) {
                        ForEach(Language.allCases, id: \.self) { language in Text(language.rawValue).tag(language) }
                    }.frame(width: 190)
                    Button("准备语言包") {
                        preparing = true
                        feedback = ""
                        if var old = configuration, old.target == target.locale {
                            old.invalidate()
                            configuration = old
                        } else { configuration = .init(source: Language.source, target: target.locale) }
                    }
                }.disabled(preparing)
            } else {
                HStack {
                    Text(selected.model).font(.headline)
                    Spacer()
                    Text(saved ? "已存入钥匙串" : "未设置密钥").foregroundStyle(Color.mutedInk)
                }
                SecureField(saved ? (selected.isGoogle ? "填写新密钥以替换所有 Gemini 共用的密钥" : "填写新 API 密钥以替换") : "粘贴自己的 API 密钥", text: $key)
                    .textFieldStyle(.roundedBorder).privacySensitive().controlSize(.large)
                HStack {
                    Button("保存到本机钥匙串") {
                        if Keys.save(key, for: selected) {
                            saved = true
                            feedback = "已保存，未发起网络请求。"
                            key = ""
                        } else { feedback = "未保存，请检查密钥格式或钥匙串状态。" }
                    }.disabled(key.isEmpty)
                    if saved {
                        Button("删除密钥", role: .destructive) { deleting = true }
                    }
                }
                if selected.isGoogle {
                    Text("所有 Gemini 共用一把 Google 密钥。符合条件的赠金用完后，可能扣预付余额。")
                        .fixedSize(horizontal:false,vertical:true)
                    HStack(spacing:16) {
                        Link("管理 Google 密钥",destination:URL(string:"https://aistudio.google.com/api-keys")!)
                        Link("查看赠金与用量",destination:URL(string:"https://aistudio.google.com/billing")!)
                    }
                } else {
                    Text("DeepSeek Flash · 已关闭思考，按用量计费。")
                    Link("管理 DeepSeek 密钥", destination: URL(string: "https://platform.deepseek.com/api_keys")!)
                }
            }
            if !feedback.isEmpty { Text(feedback).foregroundStyle(Color.jade) }
            Spacer(minLength: 0)
            Divider()
            Text("拼音候选留在本机，联网时仅发送已选定的正文。改写和重译会计费。在「资料与偏好」里查看 Helium 估算或改为按需翻译。")
                .font(.callout).foregroundStyle(Color.mutedInk).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("将\(selected.rawValue)设为首选") {
                    Keys.preferred = selected
                    if Keys.preferred.credentialAccount == selected.credentialAccount { dismiss() }
                    else { feedback = "无法保存首选服务。" }
                }.buttonStyle(.borderedProminent).disabled(preparing || (selected != .apple && !saved) || !key.isEmpty)
            }
        }.onAppear { update() }
            .onChange(of: selected) { update() }
            .onChange(of: target) { feedback = "" }
            .onDisappear { key = "" }
            .confirmationDialog(selected.isGoogle ? "从本机移除所有 Gemini 模型共用的 Google 密钥？" : "从本机移除 DeepSeek 密钥？", isPresented: $deleting, titleVisibility: .visible) {
                Button("删除", role: .destructive) {
                    if Keys.remove(selected) {
                        if Keys.preferred.credentialAccount == selected.credentialAccount { Keys.preferred = .apple }
                        update()
                        feedback = "已移除。"
                    } else { feedback = "删除失败，请检查钥匙串状态。" }
                }
            }
            .translationTask(configuration) { session in
                guard preparing else { return }
                do {
                    try await session.prepareTranslation()
                    feedback = "语言包已就绪。"
                } catch { feedback = "语言包还没准备好，请检查网络和语言支持。" }
                preparing = false
            }
    }
    private func update() {
        key = ""
        feedback = ""
        saved = selected == .apple || Keys.isConfigured(selected)
    }
}

private struct TypingOptions: View {
    @Environment(\.dismiss) private var dismiss
    @State private var learning = true
    @State private var shortcut = MacTyping.Shortcut.shiftSpace
    @State private var count = 0
    @State private var importOn = false
    @State private var importedWords = 0
    @State private var importedSingles = 0
    @State private var failed = false
    @State private var confirming = false
    private let preferences = MacTyping.shared

    var body: some View {
        VStack(alignment:.leading,spacing:importedWords > 0 ? 10 : 15) {
            Toggle("优先显示常用字词", isOn:Binding(get:{ learning },set:{ value in
                preferences.setEnabled(value)
                refresh()
            })).toggleStyle(.switch).font(.headline)
              .accessibilityIdentifier("learn-choices")
            Text("同一拼音连续两次选中同一个字词，下次排到首位。只学习普通中文模式下确认的短词，最多六个汉字。英文、粘贴和翻译草稿不参与。排序文件不保存输入原文。")
                .foregroundStyle(Color.mutedInk).lineSpacing(3).fixedSize(horizontal:false,vertical:true)
            HStack {
                Text("本机已记住 \(count) 组拼音").font(.callout)
                Spacer()
                Button("清除学习记录…") { confirming = true }.disabled(count == 0)
            }
            Text("打拼音时按 ⌥0，只恢复这组拼音的原始排序。")
                .font(.callout).foregroundStyle(Color.mutedInk)
            Divider()
            if importedWords > 0 {
                Toggle("搜狗个人词库",isOn:Binding(get:{ importOn }, set:{ value in
                    preferences.setImportEnabled(value)
                    refresh()
                })).toggleStyle(.switch).font(.headline).accessibilityIdentifier("sogou-import")
                Text("本机共 \(importedWords) 条，含 \(importedSingles) 条单字读音。全拼匹配后按词频推荐，随译新学的选择优先。关掉可恢复原词库。")
                    .font(.callout).foregroundStyle(Color.mutedInk).lineSpacing(2)
                    .fixedSize(horizontal:false,vertical:true)
                Divider()
            }
            Text("翻译快捷键").font(.headline)
            Picker("翻译快捷键",selection:Binding(get:{ shortcut },set:{ value in
                preferences.setShortcut(value)
                refresh()
            })) {
                ForEach(MacTyping.Shortcut.allCases,id:\.self) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.segmented).labelsHidden().accessibilityIdentifier("translation-shortcut")
            Text("同一组合键打开和暂时退出翻译。点原文改字，空格选词或确认。轻按 Shift 或 ⌥E 切中英，⌥T 始终可用。")
                .foregroundStyle(Color.mutedInk).lineSpacing(3).fixedSize(horizontal:false,vertical:true)
            Spacer(minLength:0)
            HStack {
                Text(failed ? "写入失败，请重试。" : "更改自动保存，仅在本机生效。")
                    .foregroundStyle(Color.mutedInk).font(.callout)
                Spacer()
                Button("完成") { dismiss() }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
            }
        }
        .onAppear { refresh() }
        .confirmationDialog("清除所有常用字词排序？",isPresented:$confirming) {
            Button("清除",role:.destructive) { preferences.forgetAll();refresh() }
            Button("取消",role:.cancel) {}
        }
    }

    private func refresh() {
        preferences.reload()
        learning = preferences.enabled
        shortcut = preferences.shortcut
        count = preferences.count
        importOn = preferences.importEnabled
        importedWords = preferences.imported?.count ?? 0
        importedSingles = preferences.imported?.singles ?? 0
        failed = preferences.lastSaveFailed
    }
}
