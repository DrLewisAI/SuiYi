import SwiftUI
import Observation

enum Skin:String,CaseIterable,Codable {
    case jade="青瓷",blue="海盐",violet="暮紫",rose="莓果",orange="日落",mono="石墨",custom="自选"
    var color:Int {
        switch self {
        case .jade:return 0x00766B
        case .blue:return 0x176AC9
        case .violet:return 0x7346D4
        case .rose:return 0xC3376B
        case .orange:return 0xC4541C
        case .mono:return 0x43515D
        case .custom:return 0x3460E4
        }
    }
}
enum KeyForm:String,CaseIterable,Codable {
    case soft="圆角",square="方角",pill="圆润"
    func radius(_ normal:CGFloat)->CGFloat {self == .soft ? normal:self == .square ? 3:17}
}
struct LookPreferences:Codable,Equatable {
    var skin=Skin.jade
    var custom=Skin.custom.color
    var form=KeyForm.soft
    var favorites=[String]()
    var remember=true
    var revision=0
    static let symbols=Array("😂🤣🥹😅😊🥰😍😘😭😳🙃🤔😎🥳🫠😴😮😱😤🤯🙄😏🤗🫡👍🙏👏🤝👌✌️🙌💪❤️🔥✨🎉💯✅🚀🌹🥲😆🤩😉😋😬🫶🤦😄😇😜🥺🤭😔🤫🤓😌😢🤷😵‍💫👀👋✋👊🤞🤌👇👉☝️💬💡💸💰📦🚚✈️📍📧📎📢🛍️🛒🏷️🔗🥇🤍🧡💚💙💜🖤💔💕🎁🍻☕️🍕🌞🌙🌏🙇🙂‍↕️🧾📈📅⏰⏳⚠️❌❓✔️🆗⭐️🌟🎯").map(String.init)
    static func emoji(_ s:String)->Bool {
        guard s.count==1,s.utf8.count<=64,let first=s.unicodeScalars.first,first.properties.isEmoji else{return false}
        return first.properties.isEmojiPresentation || s.unicodeScalars.contains{ $0.value==0xfe0f || $0.value==0x20e3 }
    }
    var valid:Bool {(0...0xffffff).contains(custom) && favorites.count<=12 && Set(favorites).count==favorites.count && favorites.allSatisfy(Self.emoji)}
    var tone:Int {skin == .custom ? custom:skin.color}
    static func mix(_ a:Int,_ b:Int,_ opacity:Int)->Int {
        var result=0
        for shift in [0,8,16] {
            let x=(a>>shift)&255,y=(b>>shift)&255
            result |= ((x*(100-opacity)+y*opacity+50)/100)<<shift
        }
        return result
    }
    static func luminance(_ rgb:Int)->Double {
        func c(_ shift:Int)->Double {
            let v=Double((rgb>>shift)&255)/255
            return v<=0.04045 ? v/12.92:pow((v+0.055)/1.055,2.4)
        }
        return c(16)*0.2126+c(8)*0.7152+c(0)*0.0722
    }
    func accent(_ dark:Bool)->Int {
        var v=tone
        while dark ? Self.luminance(v)<0.61:Self.luminance(v)>0.134 {
            v=Self.mix(v,dark ? 0xffffff:0,11)
        }
        return v
    }
    func palette(_ light:Int,_ dark:Int,amount:Int)->Color {
        guard skin != .jade else {return Color.adaptive(light,dark)}
        if amount==100 {return Color.adaptive(accent(false),accent(true))}
        return Color.adaptive(Self.mix(light,tone,amount),Self.mix(dark,tone,amount*2/3))
    }
    static func read() throws ->Self {
        #if os(iOS)
        let bytes=try WordVault.readItem("look-v1")
        #else
        let file=WordVault.directory.appendingPathComponent("look-v1.json")
        let bytes=FileManager.default.fileExists(atPath:file.path) ? try WordVault.bounded(file,limit:4096):nil
        #endif
        guard let bytes else{return Self()}
        let value=try JSONDecoder().decode(Self.self,from:bytes)
        guard value.valid else {throw StarterDisk.Problem.invalid}
        return value
    }
    func save()throws {
        guard valid else {throw StarterDisk.Problem.invalid}
        let data=try JSONEncoder().encode(self)
        #if os(iOS)
        try WordVault.storeItem(data,key:"look-v1")
        #else
        try WordVault.prepareDirectory()
        try WordVault.put(data,at:WordVault.directory.appendingPathComponent("look-v1.json"))
        #endif
    }
}

@Observable final class KeyboardLook {
    static let current=KeyboardLook()
    private(set) var prefs=LookPreferences()
    private(set) var recent=[String]()
    private var recentURL:URL {WordVault.directory.appendingPathComponent("emoji-v1.json")}
    private struct History:Codable {let generation:Int;let items:[String]}
    private let queue=DispatchQueue(label:"suiyi.emoji",qos:.utility)
    var frequent:[String] {Self.ordered(prefs.favorites,recent,[])}
    var available:[String] {Self.ordered(prefs.favorites,recent,LookPreferences.symbols)}
    static func ordered(_ pinned:[String],_ recent:[String],_ normal:[String])->[String]{
        var seen=Set<String>()
        return (pinned+recent+normal).filter{seen.insert($0).inserted}
    }
    func reload(){
        guard let new=try? LookPreferences.read() else {return}
        if prefs != new {prefs=new}
        if new.remember,let raw=try? WordVault.bounded(recentURL,limit:4096),
           let data=try? JSONDecoder().decode(History.self,from:raw),data.generation==new.revision {
            recent=Array(data.items.filter(LookPreferences.emoji).prefix(12))
        }else{
            recent=[]
            let url=recentURL
            queue.async{try? FileManager.default.removeItem(at:url)}
        }
    }
    func remember(_ symbol:String) {
        guard prefs.remember,LookPreferences.emoji(symbol) else{return}
        recent=Array(Self.ordered([symbol],recent,[]).prefix(12))
        let data=History(generation:prefs.revision,items:recent)
        let url=recentURL
        queue.async {
            do {try WordVault.prepareDirectory();try WordVault.put(JSONEncoder().encode(data),at:url)}
            catch {}
        }
    }
}

#if os(macOS) || os(iOS)
struct LookSettings:View {
    @State private var local=LookPreferences()
    @State private var message=""
    @State private var symbol=""
    private var swatch:Binding<Color> {
        Binding(get:{Color.adaptive(local.custom,local.custom)},set:{value in
            var r=CGFloat(0),g=CGFloat(0),b=CGFloat(0),a=CGFloat(0)
            #if os(iOS)
            guard UIColor(value).getRed(&r,green:&g,blue:&b,alpha:&a) else{return}
            #else
            guard let c=NSColor(value).usingColorSpace(.sRGB) else{return}
            c.getRed(&r,green:&g,blue:&b,alpha:&a)
            #endif
            func clamp(_ x:CGFloat)->Int {Int((max(0,min(1,x))*255).rounded())}
            local.custom=(clamp(r)<<16)+(clamp(g)<<8)+clamp(b)
            local.skin = .custom
        })
    }
    private func favorite(_ value:String){
        if local.favorites.contains(value){local.favorites.removeAll{$0==value}}
        else if local.favorites.count<12 && LookPreferences.emoji(value){local.favorites.append(value)}
        else {message="最多置顶 12 个表情。自定义时请只填一个表情。"}
    }
    var body:some View {
        Group {
        Section {
            VStack(spacing:8){
                HStack(spacing:16){
                    Text("发货").foregroundStyle(Color.jade).bold()
                    Text("发货时间").foregroundStyle(Color.ink)
                    Text("📦")
                    Spacer()
                }
                HStack(spacing:5){
                    ForEach(Array("QWERTY"),id:\.self){ l in
                        Text(String(l)).frame(maxWidth:.infinity,minHeight:38)
                            .foregroundStyle(Color.ink).background(Color.cap,in:.rect(cornerRadius:local.form.radius(8)))
                    }
                    Text("译").frame(width:41,height:38).foregroundStyle(Color.accentInk)
                        .background(Color.jade,in:.rect(cornerRadius:local.form.radius(8)))
                }
            }.font(.system(size:16,weight:.medium)).padding(10).background(Color.board,in:.rect(cornerRadius:13))
            HStack(spacing:4){
                ForEach(Skin.allCases.filter{$0 != .custom},id:\.self){theme in
                    Button {local.skin=theme}label:{
                        VStack(spacing:5){
                            Circle().fill(Color.adaptive(theme.color,theme.color)).frame(width:30,height:30)
                                .overlay {if local.skin==theme {Image(systemName:"checkmark").foregroundStyle(.white).font(.headline)}}
                            Text(theme.rawValue).font(.caption).foregroundStyle(Color.primary)
                        }.frame(maxWidth:.infinity,minHeight:49)
                    }.buttonStyle(.plain).accessibilityIdentifier("skin-"+theme.rawValue)
                }
            }
            ColorPicker("自选强调色",selection:swatch,supportsOpacity:false)
            Picker("按键形状",selection:$local.form) {
                ForEach(KeyForm.allCases,id:\.self){Text($0.rawValue).tag($0)}
            }.pickerStyle(.segmented)
        }header:{Text("键盘皮肤 · "+local.skin.rawValue)}footer:{Text("跟随系统深浅模式，亮度会自动调整。按键触控范围保持不变。")}
        Section {
            if !local.favorites.isEmpty {
                ScrollView(.horizontal){
                    HStack{ForEach(local.favorites,id:\.self){s in
                        Button(s){favorite(s)}.buttonStyle(.plain).font(.title2).frame(minWidth:35,minHeight:38)
                    }}
                }
            }
            HStack{
                TextField("输入一个表情",text:$symbol)
                Button("置顶"){favorite(symbol);symbol=""}.disabled(!LookPreferences.emoji(symbol) || local.favorites.contains(symbol))
            }
            LazyVGrid(columns:[GridItem(.adaptive(minimum:37),spacing:3)],spacing:4){
                ForEach(LookPreferences.symbols,id:\.self){s in
                    Button{favorite(s)}label:{
                        Text(s).font(.system(size:24)).frame(width:38,height:38)
                            .background(local.favorites.contains(s) ? Color.mist:Color.clear,in:.rect(cornerRadius:9))
                    }.buttonStyle(.plain).accessibilityIdentifier("pin-"+s)
                }
            }
            Toggle("记住最近使用的表情",isOn:$local.remember)
            Button("清除最近使用"){local.revision &+= 1}
            Button("恢复默认皮肤"){local.skin = .jade;local.form = .soft;local.custom=Skin.custom.color}
        }header:{Text("常用表情 · "+String(local.favorites.count)+"/12")}footer:{
            Text("按点击顺序置顶，重复点击移除。中文输入 bq 或 biaoqing，或点键盘笑脸。最近使用只限本机。")
        }
        if !message.isEmpty {Text(message).font(.footnote)}
        }
    .onAppear {local=KeyboardLook.current.prefs}
    .onChange(of:local){old,next in
        if old.remember && !next.remember && old.revision==next.revision {local.revision &+= 1;return}
        guard next != KeyboardLook.current.prefs else{return}
        do{
            try next.save()
            KeyboardLook.current.reload()
            #if os(macOS)
            PatternExchange.notifyWriter()
            #endif
            message="已保存"
        }catch{message="无法保存，请解锁后重试。"}
    }
    }
}
#endif
