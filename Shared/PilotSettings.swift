import SwiftUI
import UniformTypeIdentifiers

struct PilotSettings:View {
    @State private var page=0
    @State private var profile=StarterProfile()
    @State private var writing=WritingSettings()
    @State private var notice=""
    @State private var enabled=false
    @State private var loading=false
    @State private var editing:QuickEntry?
    @State private var remove:QuickEntry?
    @State private var askClear=false
    @State private var importing=false
    @State private var preview:LexiconImport?
    @State private var suggest=true
    @Environment(\.dismiss) private var dismiss
    var body:some View {
        VStack(spacing:8) {
            Picker("设置页面",selection:$page){
                Text("快捷资料").tag(0)
                Text("导入词库").tag(1)
                Text("翻译偏好").tag(2)
                Text("皮肤表情").tag(3)
            }.pickerStyle(.segmented).labelsHidden().padding(.horizontal,12)
            if loading {ProgressView().controlSize(.small)}
            if !notice.isEmpty {Text(notice).font(.footnote).foregroundStyle(.secondary).padding(.horizontal,12)}
            Form {
                if page==0 {quick}
                else if page==1 {migration}
                else if page==2 {translation}
                else {LookSettings()}
            }.formStyle(.grouped).disabled(!enabled || loading)
            #if os(macOS)
            HStack {Spacer();Button("完成"){dismiss()}.keyboardShortcut(.defaultAction)}
            #endif
        }
        #if os(iOS)
        .navigationTitle("快捷资料与翻译").navigationBarTitleDisplayMode(.inline)
        #endif
        .task {
            loading=true
            defer {loading=false}
            do {
                writing=try PatternOptions.get().writing ?? WritingSettings()
                profile=try await Task.detached(priority:.userInitiated){try StarterDisk.read()}.value
                enabled=true
            }catch{notice="本机资料暂时不可用，请解锁后重新打开。"}
        }
        .onChange(of:page){notice=""}
        .sheet(item:$editing){item in
            QuickEditor(item:item,others:profile.clips){ next in
                var value=profile
                if let i=value.clips.firstIndex(where:{$0.id==next.id}) {value.clips[i]=next}
                else {value.clips.append(next)}
                persist(value)
            }
        }
        .fileImporter(isPresented:$importing,allowedContentTypes:[.data],allowsMultipleSelection:false){ result in
            guard let file=try? result.get().first else{return}
            loading=true;notice="正在本机检查词表…";preview=nil
            Task{
                do {
                    preview=try await Task.detached(priority:.userInitiated){try LexiconImport.open(file)}.value
                    suggest=true;notice="未写入，确认下面的预览后再导入。"
                }catch {notice=(error as? LexiconImport.Problem)?.errorDescription ?? "读取失败，请选择可访问的导出文件。"}
                loading=false
            }
        }
        .confirmationDialog("移除这条快捷资料？",isPresented:Binding(get:{remove != nil},set:{if !$0{remove=nil}}),presenting:remove){ item in
            Button("移除",role:.destructive){var copy=profile;copy.clips.removeAll{$0.id==item.id};persist(copy)}
            Button("取消",role:.cancel){}
        }
        .confirmationDialog("移除本页导入的词和领域推荐？",isPresented:$askClear){
            Button("移除导入",role:.destructive){
                var copy=profile;copy.words=[];copy.topics=[];persist(copy)
            }
            Button("取消",role:.cancel){}
        }
    }
    @ViewBuilder private var quick:some View {
        Section {
            Button {editing=QuickEntry(kind:.email,label:"邮箱",code:"yx",value:"")}label:{
                Label("添加快捷资料", systemImage:"plus.circle.fill")
            }.disabled(profile.clips.count>=40).accessibilityIdentifier("quick-add")
            ForEach(profile.clips){item in
                HStack {
                    Button {editing=item}label:{
                        HStack(spacing:12) {
                            Text(item.code).font(.system(.body,design:.monospaced).weight(.semibold))
                                .padding(.horizontal,9).padding(.vertical,4)
                                .background(Color.mist,in:.rect(cornerRadius:6)).foregroundStyle(Color.jade)
                            Text(item.label).lineLimit(1)
                            Spacer()
                            Text(item.kind.rawValue).foregroundStyle(.secondary).font(.caption)
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain)
                    Button(role:.destructive){remove=item}label:{Image(systemName:"trash")}.buttonStyle(.borderless)
                }
            }
        }header:{Text("只在本机使用  ·  \(profile.clips.count)/40")}footer:{
            Text("中文模式输入快捷码，再点带 ✦ 的标签。空格不填私人资料。相同快捷码下常选的排在前面。仅手动保存，不读取通讯录，不同步到另一台设备。")
        }
        Section("推荐用法"){
            ForEach(QuickEntry.Kind.allCases,id:\.self){k in
                LabeledContent(k.rawValue,value:k.code+"  ·  "+k.full)
            }
        }
    }
    @ViewBuilder private var migration:some View {
        Section{
            Button {importing=true}label:{Label("选择导出的词库文件",systemImage:"square.and.arrow.down")}.accessibilityIdentifier("select-word-file")
            #if os(macOS)
            Button("预览 macOS 中文文字替换") {
                do {preview=try LexiconImport.selectedSystemPhrases();suggest=true;notice="仅预览用户文字替换中的中文短语，确认后才保存。"}
                catch {preview=nil;notice="没有可用的中文文字替换，亦可选择导出的词表文件。"}
            }
            #endif
            Text("支持 Apple 文字替换 plist、搜狗 SGPU 用户词库，以及 UTF-8 的 TXT、TSV、简单 CSV。每行一个中文词，可附全拼与词频。缺拼音时将自动推断，请留意多音字。").font(.callout)
            Text("跨境电商    kua jing dian shang    28").font(.system(.footnote,design:.monospaced)).foregroundStyle(Color.jade)
        }header:{Text("从其他输入法迁移")}footer:{
            Text("只读取你主动选择的来源。保留高频词，最多 \(StarterProfile.limit.formatted()) 条。忽略数字、邮箱、符号和部分敏感词。只选择自己的中文词表，请勿选择聊天或客户资料。")
        }
        if let report=preview {
            Section("导入预览 · "+report.format) {
                LabeledContent("可用",value:"\(report.words.count) / \(report.records)")
                LabeledContent("合并重复 · 跳过 · 超出容量",value:"\(report.merged) · \(report.skipped) · \(report.trimmed)")
                Text(report.words.prefix(6).map(\.word).joined(separator:"  ·  ")).privacySensitive()
                if !report.topics.isEmpty {
                    Toggle("优先推荐匹配领域",isOn:$suggest)
                    Text(report.topics.joined(separator:" · ")).foregroundStyle(.secondary)
                }
                Button(profile.words.isEmpty ? "确认导入":"替换本页上次导入的词库"){
                    var copy=profile;copy.words=report.words;copy.topics=report.topics
                    copy.suggestTopics=suggest
                    persist(copy)
                }.buttonStyle(.borderedProminent)
                Button("取消"){preview=nil;notice=""}
            }
        }
        if !profile.words.isEmpty {
            Section("本页已导入"){
                LabeledContent("词条",value:profile.words.count.formatted())
                if !profile.topics.isEmpty {
                    Toggle("优先推荐 "+profile.topics.joined(separator:"、"),isOn:Binding(get:{profile.suggestTopics},set:{
                        var copy=profile;copy.suggestTopics=$0;persist(copy)
                    }))
                }
                Button("移除导入",role:.destructive){askClear=true}
            }
        }
    }
    private func setting<T>(_ path:WritableKeyPath<WritingSettings,T>)->Binding<T> {
        Binding(get:{writing[keyPath:path]},set:{input in
            var next=writing;next[keyPath:path]=input
            do {
                var options=try PatternOptions.get()
                options.writing=next;try options.save();writing=next;changed()
            }catch{notice="没有保存，请解锁后重试。"}
        })
    }
    @ViewBuilder private var translation:some View {
        Section {
            Picker("译成",selection:setting(\.target)){
                ForEach(Language.allCases,id:\.self){lang in Text(lang.rawValue).tag(lang.rawValue)}
            }.accessibilityIdentifier("translation-target")
            Picker("联网表达",selection:setting(\.style)){
                ForEach(WritingStyle.allCases,id:\.self){style in Text(style.rawValue).tag(style)}
            }.accessibilityIdentifier("writing-style")
            Text(writing.style.hint).font(.footnote).foregroundStyle(.secondary)
            Toggle("尽量用短句",isOn:setting(\.compact))
            Toggle("避免网络俚语和短信缩写",isOn:setting(\.avoidSlang))
        }header:{Text("表达偏好")}footer:{Text("表达偏好用于联网翻译。苹果本机翻译不使用模型提示词。")}
        Section {
            Toggle("只在确认时开始翻译",isOn:setting(\.manual)).accessibilityIdentifier("translation-on-demand")
            #if os(macOS)
            Text(writing.manual ? "选好中文，按回车或空格请求翻译。预览后可以换个说法，再按一次填入。":"拼音候选留在本机，选定中文并停顿后翻译。空格或回车可以立即确认。")
            #else
            Text(writing.manual ? "先选好中文，点翻译请求本句。查看后再确认填入。":"拼音候选留在本机，选定中文并停顿后翻译。点填入可以立即确认。")
            #endif
        }header:{Text("发送时机")}
        HeliumUsageSection()
    }
    private func changed(){
        #if os(macOS)
        PatternExchange.notifyWriter()
        #endif
        PersonalShelf.shared.load()
        PatternStore.shared.refreshPracticeSettings()
        notice="已保存，下次打开键盘或开始新句时生效。"
    }
    private func persist(_ value:StarterProfile) {
        loading=true
        Task {
            defer {loading=false}
            do {
                try await Task.detached(priority:.userInitiated){try StarterDisk.save(value)}.value
                profile=value;preview=nil;changed()
            }catch {notice="未能写入，原有资料保留。请检查设备状态和可用空间。"}
        }
    }
}

private struct QuickEditor:View {
    @Environment(\.dismiss) private var dismiss
    @State var item:QuickEntry
    let others:[QuickEntry]
    let save:(QuickEntry)->Void
    private var duplicate:Bool {others.contains{$0.id != item.id && $0.label==item.label && $0.code==item.code}}
    private var ready:Bool {item.valid && !duplicate}
    var body:some View {
        VStack(spacing:14) {
            Text("编辑快捷资料").font(.headline)
            Form {
                Picker("类型",selection:$item.kind){
                    ForEach(QuickEntry.Kind.allCases,id:\.self){ k in Text(k.rawValue).tag(k) }
                }.onChange(of:item.kind){old,new in
                    if item.label==old.rawValue {item.label=new.rawValue}
                    if item.code==old.code {item.code=new.code}
                }
                TextField("候选标签，如工作邮箱",text:$item.label).accessibilityIdentifier("quick-title")
                TextField("快捷码，2–16 个小写字母",text:$item.code).accessibilityIdentifier("quick-code")
                    .onChange(of:item.code){_,value in item.code=value.lowercased()}
                TextField("要填入的内容",text:$item.value,axis:.vertical).lineLimit(1...4)
                    .privacySensitive().accessibilityIdentifier("quick-content")
                Text(duplicate ? "同一快捷码需使用不同的标签。" : "候选栏只显示标签，标签限 1–10 个汉字或字母。内容限一行、300 字以内。请勿存入密码、密钥或验证码。").font(.footnote).foregroundStyle(.secondary)
            }.autocorrectionDisabled()
            #if os(iOS)
            .textInputAutocapitalization(.never)
            #endif
            HStack {
                Button("取消"){dismiss()}
                Spacer()
                Button("保存"){save(item);dismiss()}.buttonStyle(.borderedProminent).disabled(!ready).accessibilityIdentifier("quick-save")
            }
        }.padding(20)
        #if os(macOS)
        .frame(width:442,height:340)
        #else
        .presentationDetents([.medium,.large])
        #endif
    }
}

/// The app reads aggregate usage only on demand, never during a keystroke.
private struct HeliumUsageSection:View {
    @State private var totals:HeliumMeter.Totals?
    @State private var unavailable=false
    private func load() async {
        let amount=await Task.detached(priority:.utility) {try? HeliumMeter.shared.current()}.value
        if !Task.isCancelled {totals=amount;unavailable=amount==nil}
    }
    private func usd(_ n:Int)->String {
        String(format:"$%.3f",Double(n)/Double(HeliumMeter.unitsPerDollar))
    }
    var body:some View {
        Section {
            if let totals {
                LabeledContent("本机估算",value:usd(totals.used)+(totals.limit.map{" / " + usd($0)} ?? ""))
                    .monospacedDigit().accessibilityIdentifier("helium-cost")
                if let limit=totals.limit,limit>0 {
                    ProgressView(value:min(1,Double(totals.used)/Double(limit)))
                        .tint(totals.used*10>=limit*9 ? .orange:Color.jade)
                        .accessibilityLabel("已用预算")
                }
                LabeledContent("发起请求", value:"共 \(totals.starts) 次 · 自动 \(totals.automatics) · 改写 \(totals.rewrites)")
                    .font(.footnote).foregroundStyle(.secondary)
                if totals.held>0 {
                    Text("含 \(usd(totals.held)) 预留。没有收到用量回执的请求按预留额计入本月。")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            } else if unavailable {
                Text("用量暂不可读，请解锁后刷新。").font(.footnote)
            }
        } header: {
            HStack {
                Text("Helium · 本月")
                Spacer()
                Button {Task {await load()}} label:{ Image(systemName:"arrow.clockwise") }
                    .buttonStyle(.borderless).accessibilityLabel("刷新用量")
            }
        } footer: {
            VStack(alignment:.leading,spacing:4) {
                if let cents=HeliumMeter.deviceCents {
                    Text("本机每月限额 \(usd(cents*(HeliumMeter.unitsPerDollar/100)))，首次请求当月按剩余天数折算。用完可手动选本机翻译。")
                }
                Text("从本版首次使用起，按美国太平洋时间统计标准价。仅含本机随译，不代表 Google 账单或可用赠金。")
            }
        }.task {await load()}
    }
}
