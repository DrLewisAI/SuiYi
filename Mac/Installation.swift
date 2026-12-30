import AppKit
import Carbon
import Security

enum InstallProblem: LocalizedError {
    case notInstalled, foreign, damaged, downgrade, registration, busy, noFallback, activation, selection, removeSource, locked, folder, relaunch, rollback, removedPartially
    var errorDescription:String? {
        switch self {
        case .notInstalled:return "请先把「随译社区版」拖到“应用程序”，推出磁盘映像后从那里打开。"
        case .foreign:return "目标位置已有其他程序、链接或无效的安装。未覆盖该位置。"
        case .damaged:return "安装包无法通过完整性检查。请从项目的 GitHub Releases 重新获取。"
        case .downgrade:return "已安装的版本更新，未降级。"
        case .registration:return "文件已安装，系统还没列出随译。请稍后点「继续启用」。"
        case .selection:return "已获准使用，但还没完成切换。请从菜单栏选择「随译社区版」。"
        case .busy:return "输入法仍在运行。请完成草稿并切换输入源后重试。"
        case .noFallback:return "请先启用并切换到另一个输入源，再移除随译。"
        case .activation:return "启用尚未完成，文件已保留。列表中没有「随译社区版」时，可在下次登录后点「继续启用」。"
        case .removeSource:return "系统仍保留「随译社区版」。请先在键盘设置中移除该输入源，再回来卸载。未删除文件或资料。"
        case .locked:return "当前没有写入权限。请使用自己账户的“应用程序”文件夹。"
        case .folder:return "无法验证社区版的安装位置，已停止。"
        case .relaunch:return "新版未能正常打开，已撤回替换。"
        case .rollback:return "系统未能还原原版本。请保留原安装目录并检查权限。"
        case .removedPartially:return "输入法已移除，但有资料未能清理。请检查社区版目录和钥匙串。"
        }
    }
}

struct MacBundleInfo: Equatable {
    let id:String
    let version:String
    let build:Int
    static let manager="org.suiyi.community.mac"
    static let ime="org.suiyi.inputmethod.SuiYiCommunity"
    static let mode=ime+".pinyin"  // Before 1.3.1 only, for upgrades and rollback.
    static let embedded="Contents/Helpers/SuiYiCommunityInput.app"

    static func safePath(_ file:URL)->Bool {
        let u=file.standardizedFileURL
        return u.path == u.resolvingSymlinksInPath().path &&
            (try? u.resourceValues(forKeys:[.isSymbolicLinkKey]).isSymbolicLink) != true
    }

    init(_ file:URL, expecting expected:String, verify:Bool=true) throws {
        // CFBundle caches stale versions across an in-place update. Read the plist on disk.
        let plist=file.appendingPathComponent("Contents/Info.plist")
        guard Self.safePath(file), Self.safePath(plist),
              let data=try? Data(contentsOf:plist),data.count<256*1024,
              let p=try? PropertyListSerialization.propertyList(from:data,format:nil) as? [String:Any],
              let id=p["CFBundleIdentifier"] as? String,id==expected,
              let exe=p["CFBundleExecutable"] as? String,!exe.contains("/"),!exe.isEmpty,
              let version=p["CFBundleShortVersionString"] as? String,
              let b=p["CFBundleVersion"] as? String,let build=Int(b), build>0
        else {throw InstallProblem.foreign}
        let binary=file.appendingPathComponent("Contents/MacOS/"+exe)
        guard Self.safePath(binary),FileManager.default.isExecutableFile(atPath:binary.path) else {throw InstallProblem.damaged}
        self.id=id; self.version=version; self.build=build
        if verify {
            var code:SecStaticCode?
            let options=SecCSFlags(rawValue:kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate)
            guard SecStaticCodeCreateWithPath(file as CFURL,[],&code)==errSecSuccess,let code,
                  SecStaticCodeCheckValidity(code,options,nil)==errSecSuccess else {throw InstallProblem.damaged}
        }
    }
}

/// A verified copy staged beside the destination. Commit only after the user-facing
/// operation succeeds. A rollback touches only the exact version placed by this run.
final class MacReplacement {
    private let fs=FileManager.default
    let destination:URL
    let incoming:MacBundleInfo
    let previous:MacBundleInfo?
    private let folder:URL
    private let staged:URL
    private var changed=false
    private var canClean=true
    private var fileID:UInt64?
    private var previousID:UInt64?

    private static func identity(_ url:URL)throws->UInt64 {
        guard let n=try FileManager.default.attributesOfItem(atPath:url.path)[.systemFileNumber] as? NSNumber else {throw InstallProblem.folder}
        return n.uint64Value
    }

    init(from source:URL,to target:URL,id:String)throws {
        let parent=target.deletingLastPathComponent()
        guard MacBundleInfo.safePath(parent), MacBundleInfo.safePath(target) else {throw InstallProblem.folder}
        try fs.createDirectory(at:parent,withIntermediateDirectories:true)
        guard MacBundleInfo.safePath(parent),fs.isWritableFile(atPath:parent.path) else {throw InstallProblem.locked}
        incoming=try MacBundleInfo(source,expecting:id)
        destination=target
        previous=fs.fileExists(atPath:target.path) ? try MacBundleInfo(target,expecting:id) : nil
        if let previous, previous.build>incoming.build {throw InstallProblem.downgrade}
        folder=parent.appendingPathComponent(".suiyi-stage-"+UUID().uuidString,isDirectory:true)
        staged=folder.appendingPathComponent(target.lastPathComponent,isDirectory:true)
        if previous != nil {previousID=try Self.identity(target)}
        try fs.createDirectory(at:folder,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        do {
            try fs.copyItem(at:source,to:staged)
            guard try MacBundleInfo(staged,expecting:id)==incoming else {throw InstallProblem.damaged}
            fileID=try Self.identity(staged)
        } catch {try? fs.removeItem(at:folder); throw error}
    }

    func apply()throws {
        guard !changed,MacBundleInfo.safePath(destination), MacBundleInfo.safePath(staged),
              try Self.identity(staged)==fileID else {throw InstallProblem.foreign}
        if previous != nil {
            guard try Self.identity(destination)==previousID,
                  try MacBundleInfo(destination,expecting:incoming.id)==previous,
                  renamex_np(staged.path,destination.path,UInt32(RENAME_SWAP))==0 else {throw InstallProblem.locked}
        } else {
            guard renamex_np(staged.path,destination.path,UInt32(RENAME_EXCL))==0 else {throw InstallProblem.foreign}
        }
        changed=true; canClean=false
        guard try MacBundleInfo(destination,expecting:incoming.id)==incoming else {throw InstallProblem.damaged}
    }
    func rollback() throws {
        guard changed else {return}
        guard MacBundleInfo.safePath(destination), try Self.identity(destination)==fileID else {throw InstallProblem.rollback}
        if previous != nil {
            guard MacBundleInfo.safePath(staged),try Self.identity(staged)==previousID,
                  renamex_np(staged.path,destination.path,UInt32(RENAME_SWAP))==0 else {throw InstallProblem.rollback}
        } else {
            guard renamex_np(destination.path,staged.path,UInt32(RENAME_EXCL))==0 else {throw InstallProblem.rollback}
        }
        canClean=true; changed=false
    }
    func finish() { if changed {canClean=true; changed=false} }
    deinit { if canClean && MacBundleInfo.safePath(folder) {try? fs.removeItem(at:folder)} }
}

/// Rime, Latin input and translation are internal states of one source.
/// Also handle the two-record layout of previously installed builds.
struct InputSourceSnapshot:Equatable {
    struct Entry:Equatable {
        let enabled:Bool
        let selectable:Bool
    }
    let parent:Entry?
    let legacyMode:Entry?
    // A disabled parent and a default-enabled child are not a usable source.
    // On some systems the process-local flag can change before Settings confirms.
    var systemApproval:Bool? = nil
    var removalPending:Bool {parent?.enabled==true || systemApproval==true}
    var direct:Bool {parent?.selectable == true}
    var registered:Bool {parent != nil && (direct || legacyMode?.selectable == true)}
    var selectedID:String? {
        guard registered, systemApproval != false, parent?.enabled==true else {return nil}
        if direct {return MacBundleInfo.ime}
        return legacyMode?.enabled==true ? MacBundleInfo.mode:nil
    }
    var needsEnabling:String? {
        guard registered else {return nil}
        if parent?.enabled != true || systemApproval==false {return MacBundleInfo.ime}
        if !direct && legacyMode?.enabled != true {return MacBundleInfo.mode}
        return nil
    }
}

@MainActor enum InputSources {
    static func value(_ source:TISInputSource,_ prop:CFString)->String {
        guard let p=TISGetInputSourceProperty(source,prop) else {return ""}
        return Unmanaged<CFString>.fromOpaque(p).takeUnretainedValue() as String
    }
    static func flag(_ source:TISInputSource,_ prop:CFString)->Bool {
        guard let p=TISGetInputSourceProperty(source,prop) else {return false}
        return Unmanaged<NSNumber>.fromOpaque(p).takeUnretainedValue().boolValue
    }
    static var current:String {
        guard let s=TISCopyCurrentKeyboardInputSource()?.takeRetainedValue() else{return ""}
        return value(s,kTISPropertyInputSourceID)
    }
    static func all(_ includeDisabled:Bool)->[TISInputSource] {
        let filter=[kTISPropertyInputSourceCategory:kTISCategoryKeyboardInputSource] as CFDictionary
        return TISCreateInputSourceList(filter,includeDisabled)?.takeRetainedValue() as? [TISInputSource] ?? []
    }
    static func mine(_ s:TISInputSource)->Bool {
        let id=value(s,kTISPropertyInputSourceID)
        return value(s,kTISPropertyBundleID)==MacBundleInfo.ime && (id==MacBundleInfo.ime || id==MacBundleInfo.mode)
    }
    static func entry(_ id:String)->TISInputSource? {
        all(true).first{mine($0) && value($0,kTISPropertyInputSourceID)==id}
    }
    // Optional, read-only corroboration. Never create or change approval records.
    // Fall back to the public TIS views if the OS does not expose this list.
    static func hasApproval(_ list:Any?)->Bool? {
        guard let rows=list as? [[String:Any]],
              rows.allSatisfy({$0["Bundle ID"] is String}) else {return nil}
        return rows.contains {($0["Bundle ID"] as? String)==MacBundleInfo.ime}
    }
    static var systemApproval:Bool? {
        hasApproval(CFPreferencesCopyAppValue("AppleEnabledThirdPartyInputSources" as CFString,
                                              "com.apple.inputsources" as CFString))
    }
    static var snapshot:InputSourceSnapshot {
        let items=all(true).filter(mine)
        func read(_ id:String)->InputSourceSnapshot.Entry? {
            guard let item=items.first(where:{value($0,kTISPropertyInputSourceID)==id}) else {return nil}
            return .init(enabled:flag(item,kTISPropertyInputSourceIsEnabled),
                         selectable:flag(item,kTISPropertyInputSourceIsSelectCapable))
        }
        return .init(parent:read(MacBundleInfo.ime),legacyMode:read(MacBundleInfo.mode),systemApproval:systemApproval)
    }
    static var registered:Bool {snapshot.registered}
    static var enabled:Bool {snapshot.selectedID != nil}
    static var selected:Bool {current==MacBundleInfo.mode || current==MacBundleInfo.ime}
    static func switchAway()throws {
        if !selected {return}
        let candidates=all(false).filter{!mine($0) && flag($0,kTISPropertyInputSourceIsSelectCapable) && flag($0,kTISPropertyInputSourceIsEnabled)}
        let previous=UserDefaults.standard.string(forKey:"previousInputSource")
        for id in [previous,"com.apple.keylayout.ABC",nil] {
            if let next=candidates.first(where:{id == nil || value($0,kTISPropertyInputSourceID)==id}),
               TISSelectInputSource(next)==noErr && !selected {return}
        }
        throw InstallProblem.noFallback
    }
    static func enable(_ url:URL, select:Bool) async throws {
        let before=current
        // Keep the validated bundle in place while macOS displays its own
        // permission UI. TISEnableInputSource can succeed before consent.
        guard TISRegisterInputSource(url as CFURL)==noErr || registered else {throw InstallProblem.registration}
        for _ in 0..<24 where !registered { try await Task.sleep(for:.milliseconds(125)) }
        guard registered else {throw InstallProblem.registration}
        var asked=Set<String>()
        let end=ContinuousClock.now.advanced(by:.seconds(35))
        while let id=snapshot.needsEnabling {
            try Task.checkCancellation()
            if asked.insert(id).inserted {
                guard let source=entry(id), flag(source,kTISPropertyInputSourceIsEnableCapable),
                      TISEnableInputSource(source)==noErr else {throw InstallProblem.activation}
            }
            guard ContinuousClock.now < end else {throw InstallProblem.activation}
            try await Task.sleep(for:.milliseconds(250))
        }
        guard let id=snapshot.selectedID else {throw InstallProblem.activation}
        guard select else {return}
        if current != id {
            for _ in 0..<3 {
                try Task.checkCancellation()
                if let item=entry(id), flag(item,kTISPropertyInputSourceIsSelectCapable),
                   flag(item,kTISPropertyInputSourceIsEnabled),TISSelectInputSource(item)==noErr {
                    for _ in 0..<8 where current != id {try await Task.sleep(for:.milliseconds(100))}
                }
                if current==id {break}
                try await Task.sleep(for:.milliseconds(250))
            }
            guard current==id else {throw InstallProblem.selection}
            if !before.isEmpty && before != MacBundleInfo.mode && before != MacBundleInfo.ime {
                UserDefaults.standard.set(before,forKey:"previousInputSource")
            }
        }
    }
    // Third-party enablement lives in Settings. A successful TISDisableInputSource
    // can change only this process's view. Keep the host until removal is observed.
    static var removalPending:Bool {
        selected || snapshot.removalPending || all(false).contains(where:{ mine($0) &&
            value($0,kTISPropertyInputSourceID)==MacBundleInfo.ime && flag($0,kTISPropertyInputSourceIsEnabled) })
    }
    static func requireRemoved()throws{
        if removalPending {throw InstallProblem.removeSource}
    }
    static var running:[NSRunningApplication] {
        NSRunningApplication.runningApplications(withBundleIdentifier:MacBundleInfo.ime).filter {
            !$0.isTerminated && $0.bundleURL?.standardizedFileURL.path==CommunityInput.target.standardizedFileURL.path
        }
    }
    static func stopHelper() async throws {
        try switchAway()
        for app in running { _=app.terminate() }
        for _ in 0..<30 {
            if running.isEmpty {return}
            try await Task.sleep(for:.milliseconds(100))
        }
        throw InstallProblem.busy
    }
}

@MainActor enum CommunityInput {
    static let fs=FileManager.default
    static var home:URL {fs.homeDirectoryForCurrentUser}
    static var manager:URL {Bundle.main.bundleURL.standardizedFileURL}
    static var source:URL {manager.appendingPathComponent(MacBundleInfo.embedded)}
    static var target:URL {home.appendingPathComponent("Library/Input Methods/SuiYiCommunityInput.app",isDirectory:true)}
    static var installed:Bool {fs.fileExists(atPath:target.path)}
    static var inApplications:Bool {
        let parent=manager.deletingLastPathComponent().path
        return ["/Applications",home.appendingPathComponent("Applications").path].contains(parent) &&
            MacBundleInfo.safePath(manager)
    }
    static var version:String {Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "—"}
    static var installedInfo:MacBundleInfo? {try? MacBundleInfo(target,expecting:MacBundleInfo.ime,verify:false)}
    static var bundledInfo:MacBundleInfo? {try? MacBundleInfo(source,expecting:MacBundleInfo.ime,verify:false)}
    static func ensureManager()throws {
        guard inApplications else {throw InstallProblem.notInstalled}
        let onDisk=try MacBundleInfo(manager,expecting:MacBundleInfo.manager)
        guard onDisk.version==version else {throw InstallProblem.relaunch}
    }

    static func install() async throws {
        try ensureManager()
        let swap=try MacReplacement(from:source,to:target,id:MacBundleInfo.ime)
        let wasEnabled=InputSources.enabled,wasSelected=InputSources.selected
        do {
            if installed {try await InputSources.stopHelper()}
            try swap.apply()
            if !wasEnabled {
                // Never undo a valid installation while the user is looking at
                // the OS confirmation. The next click reuses the verified copy.
                swap.finish()
            }
            try await InputSources.enable(target, select:true)
            swap.finish()
        } catch {
            try swap.rollback()
            if wasEnabled && installed {try? await InputSources.enable(target,select:wasSelected)}
            throw error
        }
    }

    static func activate() async throws {
        try ensureManager()
        _=try MacBundleInfo(target,expecting:MacBundleInfo.ime)
        try await InputSources.enable(target,select:true)
    }

    static func remove(alsoManager:Bool,erase:Bool) async throws {
        try ensureManager()
        try InputSources.requireRemoved()
        if installed {
            let original=try MacBundleInfo(target,expecting:MacBundleInfo.ime)
            try await InputSources.stopHelper()
            guard try MacBundleInfo(target,expecting:MacBundleInfo.ime)==original else {throw InstallProblem.foreign}
            try InputSources.requireRemoved()
            try fs.trashItem(at:target,resultingItemURL:nil)
        }
        if erase {try removeUserContent()}
        if alsoManager {
            try ensureManager()
            try fs.trashItem(at:manager,resultingItemURL:nil)
        }
    }

    static func moveUserFiles(home:URL) throws {
        let support=home.appendingPathComponent("Library/Application Support/SuiYiCommunity")
        let entries=["Patterns","Typing","preferred-engine"].map{support.appendingPathComponent($0)} +
            [home.appendingPathComponent("Library/Caches/SuiYiCommunity")]
        guard MacBundleInfo.safePath(support), entries.allSatisfy({MacBundleInfo.safePath($0)}) else {throw InstallProblem.folder}
        for path in entries where fs.fileExists(atPath:path.path) {
            try fs.trashItem(at:path,resultingItemURL:nil)
        }
    }

    private static func removeUserContent() throws {
        guard !installed, InputSources.running.isEmpty else {throw InstallProblem.busy}
        do { try moveUserFiles(home:home) } catch {throw InstallProblem.removedPartially}
        UserDefaults.standard.removePersistentDomain(forName:MacBundleInfo.ime)
        UserDefaults.standard.removePersistentDomain(forName:MacBundleInfo.manager)
        Keys.discardCachedCredentials()
        var complete=true
        for (service,account) in [("SuiYi.CommunityTranslation.v1",Engine.helium.credentialAccount.rawValue),
                                  ("SuiYi.CommunityTranslation.v1",Engine.deepSeek.rawValue),
                                  ("org.suiyi.community.patterns.1","private")] {
            let q=[kSecClass as String:kSecClassGenericPassword as Any,kSecAttrService as String:service,kSecAttrAccount as String:account]
            let status=SecItemDelete(q as CFDictionary)
            if status != errSecSuccess && status != errSecItemNotFound {complete=false}
        }
        if !complete {throw InstallProblem.removedPartially}
    }

    static func check() {
        guard CommandLine.arguments.contains("--verify-offline") else {return}
        do {
            let folder=fs.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
            try fs.createDirectory(at:folder,withIntermediateDirectories:false)
            defer {try? fs.removeItem(at:folder)}
            let path=folder.appendingPathComponent("SuiYiCommunityInput.app")
            func cycle(_ commit:Bool) throws {
                let tx=try MacReplacement(from:source,to:path,id:MacBundleInfo.ime)
                try tx.apply()
                if commit {tx.finish()} else {try tx.rollback()}
            }
            try cycle(false)
            guard !fs.fileExists(atPath:path.path) else {throw InstallProblem.rollback}
            try cycle(true)
            let before=try fs.attributesOfItem(atPath:path.path)[.systemFileNumber] as? NSNumber
            try cycle(false)
            guard let before,try fs.attributesOfItem(atPath:path.path)[.systemFileNumber] as? NSNumber == before else {throw InstallProblem.rollback}
            try cycle(true)
            let model=Composer()
            guard model.usesRime else {throw InstallProblem.damaged}
            var typed=""
            model.insert={typed+=$0}
            for c in "nihao"{model.type(String(c))}
            model.space()
            guard typed=="你好" else {throw InstallProblem.damaged}
            let memory=PatternStore(origin:"mac")
            model.expressions=ExpressionSession(memory,writes:false)
            for c in "kuajingdianshang" {model.type(String(c))}
            model.space()
            guard typed=="你好跨境电商",WritingSettings().manual else {throw InstallProblem.damaged}
            print("PASS offline typing, staged install, atomic update and rollback")
        } catch {print(error.localizedDescription); exit(1)}
        exit(0)
    }
}
