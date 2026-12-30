import SwiftUI
import Translation

struct SettingsView: View {
    @State private var language = Language.english
    @State private var config: TranslationSession.Configuration?
    @State private var info = ""
    @State private var preparing = false
    @State private var preferred = Keys.preferred

    var body: some View {
        List {
            Section {
                NavigationLink {SystemKeyboardTest()} label:{
                    Label("测试系统键盘",systemImage:"keyboard")
                }
                DisclosureGroup("在 iPhone 上启用") {
                    guide("1","在「设置 → 通用 → 键盘 → 键盘」里添加随译。")
                    guide("2","使用联网翻译时打开「允许完全访问」。仅打字或使用本机翻译可保持关闭。")
                    guide("3","在输入框长按地球键，选择随译。")
                }
            }
            Section {
                Picker("首选服务",selection:$preferred) {
                    ForEach(Engine.allCases) { item in Text(item.rawValue).tag(item) }
                }.accessibilityIdentifier("default-engine").onChange(of:preferred) {
                    guard preferred != Keys.preferred else {return}
                    Keys.preferred=preferred
                    if Keys.preferred != preferred {
                        preferred=Keys.preferred
                        info="未能保存服务选择，请稍后再试。"
                    }
                }
                NavigationLink {ServiceSettings(engine:.deepSeek)} label:{
                    HStack {
                        Label("DeepSeek",systemImage:"key")
                        Spacer()
                        Text("Flash").font(.subheadline).foregroundStyle(.secondary)
                    }
                }.accessibilityIdentifier("setup-deepseek")
                NavigationLink {ServiceSettings(engine:.helium)} label:{
                    HStack {
                        Label("Helium",systemImage:"key")
                        Spacer()
                        Text("Google").font(.subheadline).foregroundStyle(.secondary)
                    }
                }.accessibilityIdentifier("setup-helium")
            } header:{ Text("翻译") } footer:{
                Text("点键盘上的模型名可只切换本句。在这里选择长期首选。中文输入在本机处理。联网时仅发送选定的正文。可在翻译偏好中查看 Helium 估算或改为按需请求。")
            }
            Section {
                NavigationLink { PilotSettings() } label:{
                    Label("快捷资料、词库、翻译与皮肤",systemImage:"rectangle.and.pencil.and.ellipsis")
                }.accessibilityIdentifier("quick-settings")
                NavigationLink { PatternSettings() } label:{
                    Label("个人表达",systemImage:"sparkles")
                }.accessibilityIdentifier("personal-voice")
            }
            TouchOptions()
            ChineseLearningSettings()
            Section {
                Picker("目标语言", selection: $language) {
                    ForEach(Language.allCases, id: \.self) { item in Text(item.rawValue).tag(item) }
                }.disabled(preparing).onChange(of: language) { info = "" }
                Button(preparing ? "正在准备…" : "准备中文和\(language.rawValue)语言包") {
                    #if targetEnvironment(simulator)
                    info = "模拟器不支持 Apple 翻译，请在 iPhone 上准备。"
                    #else
                    preparing = true
                    info = ""
                    if var existing = config, existing.target == language.locale {
                        existing.invalidate()
                        config = existing
                    } else {
                        config = .init(source: Language.source, target: language.locale)
                    }
                    #endif
                }.disabled(preparing)
                if !info.isEmpty { Text(info).font(.footnote).foregroundStyle(.secondary) }
            } header: { Text("本机翻译") } footer: {
                Text("下载由系统管理。准备好后，在本页选「本机」。内置短句无需下载，其他句子由 Apple 翻译处理。联网翻译需要自己的服务密钥。")
            }
            if let lex = PhoneDictionary.current {
                Section("本机个人词库") {
                    LabeledContent("搜狗全拼词条",value:lex.count.formatted())
                    LabeledContent("单字读音",value:lex.singles.formatted())
                    Text("按完整拼音和词频推荐。词库仅保存在这台 iPhone，不上传整份词库。").font(.footnote)
                }
            }
            Section {
                DisclosureGroup("输入技巧") {
                Text("全拼后按空格选首词，点候选可分段选字。正在拼音时点「ABC」可保留拼写并切换英文。「ABC」切英文，「123」切数字。")
                Text("可在翻译偏好中设置语气和发送时机。按需模式下先空格选词，再确认翻译，预览后填入。点模型名只切本句，修改首选会影响后续新句。")
                Text("每点一次「换个说法」，用本句和已有译文向当前模型请求新表达。左右滑译文或点箭头可免费翻看，空格确认当前版本。")
                Text("手指按偏时滑到正确字母再松开。ABC 模式可直接编辑正文，翻译草稿有内容时优先修改草稿。")
                Text("左右滑动空格键移动光标，优先改拼音，再改草稿。误清空时点「撤销清空」。短暂收起后，同一输入框可在 90 秒内恢复未完成的内容。若系统回收键盘或无法识别原输入框，草稿将不再保留。")
                }.font(.subheadline)
            }
            Section("关于") {
                Text("随译 · 社区版 " + (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")).font(.subheadline)
                LabeledContent("拼音引擎", value: RimeInput.version.map { "Rime " + $0 } ?? "基础拼音")
                Link("Rime 引擎", destination: URL(string:"https://github.com/rime/librime")!)
                Link("万象简体词库", destination: URL(string:"https://github.com/amzxyz/rime-wanxiang-data")!)
                Text("手机使用根据万象简体 LTS 语法数据筛选和量化的本地版本（CC BY 4.0）。").font(.footnote).foregroundStyle(.secondary)
                NavigationLink("词库许可") {
                    ScrollView {
                        Text(license).font(.caption.monospaced()).padding()
                    }.navigationTitle("词库许可")
                }
            }
        }
        .onAppear { preferred = Keys.preferred }
        .navigationTitle("启用与设置").navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .translationTask(config) { session in
            guard preparing else { return }
            do {
                try await session.prepareTranslation()
                info = "语言包已准备好，可回到键盘试用。"
            } catch { info = "尚未准备好，请检查网络及语言支持后重试。" }
            preparing = false
        }
    }

    private var license: String {
        let assets=Pinyin.keyboardResources
        let paths=["PhoneRime/Licenses/NOTICE.md","PhoneRime/Licenses/wanxiang-LICENSE.txt",
                   "PhoneRime/Licenses/wanxiang-scope.md","PhoneRime/Licenses/librime-LICENSE.txt","PhoneRime/Licenses/octagram-LICENSE.txt"]
        return paths.compactMap {try? String(contentsOf:assets.appendingPathComponent($0),encoding:.utf8)}
            .joined(separator:"\n\n")
    }
    private func guide(_ index: String, _ line: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(index).font(.caption.bold()).foregroundStyle(Color.jade)
                .frame(width: 23, height: 23).background(Color.mist, in: Circle())
            Text(line).font(.subheadline).fixedSize(horizontal: false, vertical: true)
        }.padding(.vertical, 4)
    }
}

private struct TouchOptions:View {
    @State private var automatic=true
    @State private var adaptive=true
    @State private var calibrated=false
    @State private var confirmReset=false
    @State private var note=""
    private let store = PhoneProfileStorage.personal
    private func load() {
        let options=store.options()
        automatic=options?.useAutomaticCorrection ?? true
        adaptive=options?.adaptiveTouch ?? true
        calibrated=options?.offsets?.valid == true
    }
    var body:some View {
        Section {
            Toggle("空格优先选用高可信纠错",isOn:Binding(get:{automatic},set:{next in
                if store.setAutomaticCorrection(next) { automatic=next;note="下次打开键盘生效" }
                else {note="设置未保存，请稍后重试"}
            })).accessibilityIdentifier("auto-correction")
            Toggle("跟随握姿调整边缘识别",isOn:Binding(get:{adaptive},set:{next in
                if store.setAdaptiveTouch(next) {adaptive=next;note="下次展开键盘生效"}
                else {note="设置未保存，请稍后重试"}
            })).disabled(!automatic).accessibilityIdentifier("adaptive-touch")
            NavigationLink {ThumbCalibrationView(didChange:load)} label:{
                HStack {
                    Label("手感校准",systemImage:"hand.tap")
                    Spacer()
                    Text(calibrated ? "已校准" : "默认").font(.subheadline).foregroundStyle(.secondary)
                }
            }.accessibilityIdentifier("tune-touch")
            if calibrated {
                Button("还原默认手感") {confirmReset=true}.accessibilityIdentifier("reset-touch")
            }
            if !note.isEmpty {Text(note).foregroundStyle(.secondary).font(.footnote)}
        } header: {Text("触控和纠错")} footer: {
            Text("键盘在本机学习平均落点和改按方向，不保存触点轨迹。同一纠错项手选两次后，21 天内可优先推荐。自动选词不计次数。关闭「跟随握姿调整边缘识别」会清除这些统计，保留手动校准。")
        }.onAppear(perform:load)
            .confirmationDialog("还原默认手感？",isPresented:$confirmReset,titleVisibility:.visible) {
                Button("还原",role:.destructive) {
                    if store.setTouchOffsets(nil) {load(); note="已还原，词库与学习记录保持不变"}
                    else {note="还原失败，请稍后重试"}
                }
            }
    }
}

private struct ChineseLearningSettings: View {
    @State private var enabled = false
    @State private var ready = false
    @State private var learned = 0
    @State private var askClear = false
    @State private var notice = ""
    private let store = PhoneProfileStorage.personal

    private func refresh() {
        let state = PhoneLearning(store:store,readOnly:true)
        enabled = state.enabled
        ready = state.writable
        learned = state.count
    }

    var body: some View {
        Section {
            Toggle("学习常用字词",isOn:Binding(get:{ enabled },set:{ next in
                if store.setEnabled(next) { enabled = next;notice = "下次打开键盘生效" }
                else { notice = "未能更改设置，请稍后重试" }
            })).disabled(!ready).accessibilityIdentifier("personal-learning")
            LabeledContent("已学会的偏好和搭配",value:learned.formatted())
            Button("清空学习记录",role:.destructive) { askClear = true }
                .disabled(!ready).accessibilityIdentifier("reset-learning")
            if !ready { Text("请解锁后重试，本次暂停学习。").font(.footnote) }
            else if !notice.isEmpty { Text(notice).font(.footnote).foregroundStyle(.secondary) }
        } header: { Text("中文输入") } footer: {
            Text("在本机学习你确认的中文短词和搭配。试打、翻译、英文、粘贴和未点选的建议不计入词频。关闭后暂停学习、个人排序和触控自适应，导入的词库仍可用。")
        }.onAppear(perform:refresh)
            .confirmationDialog("清空学习记录？",isPresented:$askClear,titleVisibility:.visible) {
                Button("清空学习记录",role:.destructive) {
                    notice = store.eraseLearning() ? "已清空，下次打开键盘生效" : "清空未完成，请重试"
                    refresh()
                }
                Button("取消",role:.cancel) { }
            } message: { Text("只清空随译学到的偏好和搭配，保留搜狗词库和翻译设置。") }
    }
}

private struct ServiceSettings: View {
    let engine: Engine
    @State private var key = ""
    @State private var saved = false
    @State private var status = ""
    @State private var confirmDelete = false

    var body: some View {
        Form {
            Section {
                LabeledContent("模型", value: engine.model)
                    .accessibilityIdentifier("service-model-"+engine.model)
                LabeledContent("密钥", value: saved ? "已存到本机" : "未设置")
                SecureField(saved ? "填写新密钥以替换" : "粘贴 API 密钥", text: $key)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .privacySensitive().accessibilityIdentifier("secret")
                Button("保存到钥匙串") {
                    if Keys.save(key, for: engine) {
                        saved = true
                        key = ""
                        Keys.preferred = engine
                        status = "已保存，\(engine.rawValue) 已设为首选。"
                    } else { status = "保存失败，请检查密钥格式和签名配置。" }
                }.disabled(key.isEmpty)
                if saved {
                    Button("删除本机密钥", role: .destructive) { confirmDelete = true }
                }
                if !status.isEmpty { Text(status).foregroundStyle(.secondary).font(.footnote) }
            } footer: {
                Text("仅限个人设备。密钥不写进代码，不通过 iCloud 同步。保存时不会发起请求，使用 AI 时会按服务商规则计费。")
            }
            if engine.isGoogle {
                Section("Google AI Studio") {
                    Link("管理 Google API 密钥",destination:URL(string:"https://aistudio.google.com/apikey")!)
                    Text("使用 Gemini Helium 标准通道，思考设为最低。用量计入对应的 Google API 项目。")
                }
            } else {
            Section("DeepSeek 开放平台") {
                Link("管理 DeepSeek API 密钥", destination: URL(string: "https://platform.deepseek.com/api_keys")!)
                Link("查看用量计费", destination: URL(string: "https://api-docs.deepseek.com/zh-cn/quick_start/pricing")!)
                Text("使用 DeepSeek Flash，关闭思考。仅使用你的开放平台余额。")
            }
            }
        }.navigationTitle(engine.rawValue)
            .onAppear { saved = Keys.read(engine) != nil }
            .onDisappear { key = "" }
            .confirmationDialog("删除本机保存的密钥？", isPresented: $confirmDelete) {
                Button("删除密钥", role: .destructive) {
                    if Keys.remove(engine) {
                        if Keys.preferred == engine {Keys.preferred = .apple}
                        saved = false; key = ""; status = "已删除。"
                    }
                    else { status = "删除失败，请重试。" }
                }
            }
    }
}


struct SystemKeyboardTest: View {
    @State private var report: PhoneKeyboardCheck.Result?
    @State private var attempt = 0
    @State private var verifyConnection = false
    @State private var service:Engine=Keys.preferred == .helium ? .helium:.deepSeek
    @State private var text = ""
    @FocusState private var focused: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("长按地球键，选择「随译」。这里没有发送按钮。")
                .font(.subheadline).foregroundStyle(Color.mutedInk)
            if let report {
                Label(report.rimeReady && report.firstCandidate ? "Rime 全拼正常" : "拼音引擎未就绪",
                      systemImage: report.rimeReady && report.firstCandidate ? "checkmark.circle.fill" : "exclamationmark.circle")
                Label(report.access && report.ready ? report.service.rawValue+" 密钥可读取" :
                      (report.access ? "请在随译中配置 "+report.service.rawValue : "需在系统设置中开启完全访问"),
                      systemImage: report.access && report.ready ? "checkmark.circle.fill" : "info.circle")
                if let answer = report.response {
                    Label("键盘联网成功 · " + answer, systemImage:"checkmark.circle.fill").foregroundStyle(Color.jade)
                } else if let issue = report.issue {
                    Text(issue).foregroundStyle(.red)
                } else if report.apiState == "running" {
                    Text("正在从键盘试译「我快到了」…")
                }
            } else {
                Text("等待切换到随译键盘…").foregroundStyle(.secondary)
            }
            Group {
                Picker("联网测试",selection:$service) {
                    ForEach([Engine.deepSeek,.helium]) { item in Text(item.rawValue).tag(item) }
                }.pickerStyle(.segmented).onChange(of:service) {
                    report=nil;focused=false;verifyConnection=false;attempt+=1
                }
                Button("用「我快到了」测试 "+service.rawValue) {
                    report = nil
                    focused = false
                    verifyConnection = true
                    attempt += 1
                }.font(.subheadline)
                Text("从随译键盘发出一次固定例句请求，按 API 用量计费。").font(.caption).foregroundStyle(.secondary)
            }
            TextEditor(text: $text).font(.title3).focused($focused)
                .accessibilityIdentifier("system-test-field")
                .padding(10).overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.jade.opacity(0.4)))
            HStack {
                Button("清空") { text = "" }
                Spacer()
                Button("重新检测") {
                    verifyConnection = false
                    report = nil
                    focused = false
                    attempt += 1
                }
            }
        }.padding().navigationTitle("测试系统键盘").navigationBarTitleDisplayMode(.inline).toolbar(.visible, for: .navigationBar)
            .task(id: attempt) {
                let ticket = PhoneKeyboardCheck.start(testAPI:verifyConnection,service:service)
                defer {
                    if PhoneKeyboardCheck.read()?.id == ticket { PhoneKeyboardCheck.clear() }
                }
                try? await Task.sleep(for:.milliseconds(200))
                guard !Task.isCancelled else { return }
                focused = true
                for _ in 0..<450 {
                    do { try await Task.sleep(for:.milliseconds(500)) } catch { break }
                    guard let state = PhoneKeyboardCheck.read(), state.id == ticket else { break }
                    if state.keyboardReady {
                        report = state
                        if state.rimeReady && state.firstCandidate && state.access && state.ready && (!state.testAPI || state.apiState == "ok" || state.apiState == "failed") { break }
                    }
                }
            }
            .onDisappear { text = "" }
    }
}
