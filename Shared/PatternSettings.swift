import SwiftUI

struct PatternSettings:View {
    @State private var options=PatternOptions()
    @State private var state=PatternSummary()
    @State private var error=""
    @State private var reset=false
    @State private var ready=false
    @State private var topics=false
    @Environment(\.dismiss) private var dismiss
    private func load(){
        do {
            options=try PatternOptions.get()
            state=PatternSummary.load()
            ready=true
        }catch{ready=false;self.error="设备解锁后再试"}
    }
    private func apply(_ next:PatternOptions){
        do {
            try next.save()
            options=next
            error="下次打开随译键盘时生效"
            #if os(macOS)
            PatternExchange.notifyWriter()
            #endif
        }catch{self.error="设置未完成，请解锁后重试";load()}
    }
    private func flag(_ path:WritableKeyPath<PatternOptions,Bool>)->Binding<Bool>{
        Binding(get:{options[keyPath:path]},set:{new in
            var next=options
            next[keyPath:path]=new
            apply(next)
        })
    }
    private func group(_ name:String)->Binding<Bool>{
        Binding(get:{!options.disabledGroups.contains(name)},set:{enabled in
            var value=options
            if enabled {value.disabledGroups.remove(name)} else {value.disabledGroups.insert(name)}
            apply(value)
        })
    }
    private var headline:some View {
        HStack(spacing:14){
            ForEach([("本机偏好",state.personal),("英文选择",state.samples)],id:\.0){ title,n in
                VStack(alignment:.leading,spacing:4) {
                    Text(title).font(.caption).foregroundStyle(Color.mutedInk)
                    Text(n.formatted()).font(.title2.weight(.semibold)).foregroundStyle(Color.jade)
                }.frame(maxWidth:.infinity,alignment:.leading)
            }
        }.padding(13).background(Color.mist,in:.rect(cornerRadius:13))
    }
    @ViewBuilder private var panels:some View {
        headline
        Toggle("学习常用表达",isOn:flag(\.learn)).accessibilityIdentifier("patterns-learn")
        Toggle("推荐下一个词和半句",isOn:flag(\.predict)).accessibilityIdentifier("patterns-suggest")
        Toggle("从最终填入的英文学习语气",isOn:flag(\.english)).accessibilityIdentifier("patterns-english")
        Text("中文学习反复确认的短词和搭配。英文在对比过多个版本后，才参考你反复选用的缩合形式。工作和聊天分开统计，不保存英文原句。")
            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
        Divider()
        Toggle("工作领域词与术语翻译",isOn:flag(\.domains)).accessibilityIdentifier("patterns-domain")
        DisclosureGroup("领域词表 · \(WorkVocabulary.terms.count) 个",isExpanded:$topics) {
            ForEach(WorkVocabulary.groups,id:\.self){ name in
                Toggle(isOn:group(name)){
                    VStack(alignment:.leading,spacing:2){
                        Text(name)
                        Text(WorkVocabulary.terms.filter{$0.group==name}.prefix(3).map(\.word).joined(separator:" · "))
                            .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    }
                }.padding(.vertical,4).disabled(!options.domains)
            }
        }
        Divider()
        if !error.isEmpty {Text(error).font(.footnote).foregroundStyle(.secondary)}
        HStack {
            Button("刷新统计"){load()}
            Spacer()
            Button("清除个人表达",role:.destructive){reset=true}
        }
    }
    var body:some View {
        VStack(spacing:8){
            ScrollView {
                VStack(alignment:.leading,spacing:14){panels}
                    .disabled(!ready).padding(.horizontal,4).padding(.vertical,8)
            }
            #if os(macOS)
            HStack { Spacer();Button("完成"){dismiss()}.keyboardShortcut(.defaultAction) }
            #endif
        }
        #if os(iOS)
        .padding(.horizontal,16).navigationTitle("个人表达").navigationBarTitleDisplayMode(.inline)
        #endif
        .onAppear{load()}
        .confirmationDialog("清除本机的个人表达？",isPresented:$reset,titleVisibility:.visible) {
            Button("清除",role:.destructive){
                var next=options;next.reset=UUID()
                apply(next)
                state.personal=0;state.imported=0;state.samples=0
            }
            Button("取消",role:.cancel){}
        } message:{
            Text("清除学到的续写、词序和英文语气。保留原有本地选词学习、搜狗词库和校准。")
        }
    }
}
