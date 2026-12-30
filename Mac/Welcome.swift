import AppKit
import Carbon
import SwiftUI

@MainActor enum CommunityInput {
    static let bundleID="org.suiyi.inputmethod.SuiYiCommunity"
    static let source=Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/SuiYiCommunityInput.app")
    static let target=FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Input Methods/SuiYiCommunityInput.app")
    enum Failure:LocalizedError {
        case missing, unavailable, wrong, registration
        var errorDescription:String? {
            switch self {
            case .missing:return "安装包不完整，请重新获取原始安装包。"
            case .unavailable:return "请先把随译社区版拖到应用程序文件夹，重新打开后再安装。"
            case .wrong:return "安装位置已有不同的应用或较新版本，已保留原文件。"
            case .registration:return "输入法已复制。请到系统设置的键盘输入源中添加「随译社区版」，必要时重新登录。"
            }
        }
    }
    static func verify(_ file:URL)throws {
        guard let b=Bundle(url:file),b.bundleIdentifier==bundleID,
              let executable=b.executableURL,FileManager.default.isExecutableFile(atPath:executable.path),
              file.resolvingSymlinksInPath().standardizedFileURL.path==file.standardizedFileURL.path else {throw Failure.missing}
        var ref:SecStaticCode?
        guard SecStaticCodeCreateWithPath(file as CFURL,[],&ref)==errSecSuccess,let ref,
              SecStaticCodeCheckValidity(ref,SecCSFlags(rawValue:kSecCSCheckAllArchitectures),nil)==errSecSuccess else{throw Failure.missing}
    }
    static func copy(to url:URL)throws {
        try verify(source)
        let fs=FileManager.default
        let dir=url.deletingLastPathComponent()
        try fs.createDirectory(at:dir,withIntermediateDirectories:true)
        guard dir.resolvingSymlinksInPath().path==dir.standardizedFileURL.path else {throw Failure.wrong}
        let stage=dir.appendingPathComponent(".sy-"+UUID().uuidString+".app")
        defer {try? fs.removeItem(at:stage)}
        try fs.copyItem(at:source,to:stage)
        try verify(stage)
        if fs.fileExists(atPath:url.path) {
            guard (try? verify(url)) != nil,
                  let old=Bundle(url:url)?.object(forInfoDictionaryKey:"CFBundleVersion") as? String,
                  let new=Bundle(url:source)?.object(forInfoDictionaryKey:"CFBundleVersion") as? String,
                  new.compare(old,options:.numeric) != .orderedAscending else {throw Failure.wrong}
            _=try fs.replaceItemAt(url,withItemAt:stage)
        }else{try fs.moveItem(at:stage,to:url)}
        try verify(url)
    }
    static func install()throws {
        let root=Bundle.main.bundleURL.deletingLastPathComponent().resolvingSymlinksInPath().path
        guard ["/Applications",FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications").path].contains(root)
        else {throw Failure.unavailable}
        try copy(to:target)
        guard TISRegisterInputSource(target as CFURL)==noErr else{throw Failure.registration}
        let filter=[kTISPropertyBundleID:bundleID] as CFDictionary
        let sources=TISCreateInputSourceList(filter,true).takeRetainedValue() as! [TISInputSource]
        func id(_ s:TISInputSource)->String {
            guard let p=TISGetInputSourceProperty(s,kTISPropertyInputSourceID) else{return ""}
            return Unmanaged<CFString>.fromOpaque(p).takeUnretainedValue() as String
        }
        for s in sources where id(s)==bundleID || id(s)==bundleID+".pinyin" {
            if let ptr=TISGetInputSourceProperty(s,kTISPropertyInputSourceIsEnableCapable),
               Unmanaged<NSNumber>.fromOpaque(ptr).takeUnretainedValue().boolValue {_=TISEnableInputSource(s)}
        }
        guard let active=sources.first(where:{id($0)==bundleID+".pinyin"}),TISSelectInputSource(active)==noErr else{throw Failure.registration}
    }
    static func check() {
        guard CommandLine.arguments.contains("--verify-offline") else {return}
        do {
            let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
            let app=dir.appendingPathComponent("SuiYiCommunityInput.app")
            try copy(to:app)
            try copy(to:app)
            let model=Composer()
            guard model.usesRime else {throw Failure.missing}
            var typed=""
            model.insert={typed+=$0}
            for c in "nihao"{model.type(String(c))}
            model.space()
            guard typed=="你好" else {throw Failure.missing}
            let memory=PatternStore(origin:"mac")
            model.expressions=ExpressionSession(memory,writes:false)
            for c in "kuajingdianshang" {model.type(String(c))}
            model.space()
            guard typed=="你好跨境电商",WritingSettings().manual else {throw Failure.missing}
            try FileManager.default.removeItem(at:dir)
            print("PASS offline Chinese + trade vocabulary + copy, verify and replace in a temporary directory only")
            exit(0)
        }catch {print(error.localizedDescription);exit(1)}
    }
}

struct CommunityGuide:View {
    @Environment(\.dismiss) var dismiss
    @State private var confirm=false
    @State private var note=""
    @State private var installed=false
    private func line(_ icon:String,_ title:String,_ body:String)->some View {
        HStack(alignment:.top,spacing:16){
            Image(systemName:icon).font(.system(size:20,weight:.medium)).frame(width:36,height:36)
                .foregroundStyle(Color.jade).background(Color.mist,in:.rect(cornerRadius:10))
            VStack(alignment:.leading,spacing:5) {
                Text(title).font(.headline)
                Text(body).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true).lineSpacing(2)
            }
        }
    }
    var body:some View {
        VStack(alignment:.leading,spacing:19){
            HStack {
                Image(nsImage:NSApp.applicationIconImage).resizable().frame(width:55,height:55)
                VStack(alignment:.leading,spacing:3) {
                    Text("随译社区版").font(.title2.bold())
                    Text("用中文打字，选好译文再填入。").foregroundStyle(.secondary)
                }
                Spacer()
                Text("内测").foregroundStyle(Color.jade).fontWeight(.semibold)
            }
            Divider()
            line("keyboard","先试打，再添加输入法","试打窗口能直接用全拼。添加后用 Shift 切中英文，Shift 加空格进出翻译，Tab 接受续写。")
            line("character.bubble","翻译按需开始","默认使用苹果本机翻译。可以先准备语言包，也可用自己的 API 密钥。联网服务会收到本句，改写会额外计费。")
            line("person.text.rectangle","把常用的表达带过来","打开「输入与翻译 → 资料与偏好」导入词表或手填快捷资料。输入 yx 后选择邮箱标签。个人数据只保存在本机。")
            if !note.isEmpty {Text(note).font(.callout).foregroundStyle(installed ? Color.jade:.primary).fixedSize(horizontal:false,vertical:true)}
            HStack{
                Button("使用说明与许可"){if let path=Bundle.main.url(forResource:"CommunityGuide",withExtension:"html"){NSWorkspace.shared.open(path)}}
                Spacer()
                Button(installed ? "完成":"先试打"){dismiss()}
                if !installed {Button("添加随译输入法…"){confirm=true}.buttonStyle(.borderedProminent)}
            }
        }.padding(26).frame(width:510).tint(Color.jade)
        .confirmationDialog("添加并切换到随译社区版？",isPresented:$confirm,titleVisibility:.visible){
            Button("添加并切换"){
                do {try CommunityInput.install();installed=true;note="已添加。可从菜单栏或系统输入源快捷键切换。"}
                catch{note=error.localizedDescription}
            }
            Button("取消",role:.cancel){}
        } message:{Text("将输入法安装到你的用户资源库，注册并切换输入源。不会删除或读取其他输入法。")}
    }
}
