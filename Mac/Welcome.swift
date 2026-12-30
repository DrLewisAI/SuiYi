import AppKit
import Carbon
import SwiftUI

@MainActor @Observable final class MacInstallCenter {
    enum Status:Equatable {case missing, conflict, upgrade, off, ready, selected}
    private(set) var status:Status = .missing
    private(set) var localVersion:String?
    private(set) var notice=""
    private(set) var warning=false
    // SwiftUI rejects termination while an interactive sheet is busy. Let
    // the presenting window dismiss it and quit only after the dismissal.
    private(set) var quitAfterDismissal=false
    private(set) var checking=false
    private(set) var removalPending=false
    private(set) var message="从 GitHub Releases 获取新版"
    private(set) var activity:String?
    private(set) var release:MacRelease?
    var busy:Bool {activity != nil}
    var canRemove:Bool {status != .conflict && CommunityInput.inApplications}
    var active:Bool {status == .selected}
    var preferChecks:Bool {
        didSet {UserDefaults.standard.set(preferChecks,forKey:"autoCheckGitHub")}
    }
    init() {
        preferChecks=UserDefaults.standard.object(forKey:"autoCheckGitHub") as? Bool ?? true
        refresh()
    }
    func refresh(){
        guard !busy else {return}
        let previous=status
        removalPending=InputSources.removalPending
        let info=CommunityInput.installedInfo
        localVersion=info?.version
        if !CommunityInput.installed {status = .missing}
        else if let info, let bundled=CommunityInput.bundledInfo {
            if info.build>bundled.build {status = .conflict}
            else if info.build<bundled.build {status = .upgrade}
            else if !InputSources.enabled {status = .off}
            else {status=InputSources.selected ? .selected:.ready}
        } else {status = .conflict}
        if previous == .off && (status == .selected || status == .ready) && warning {
            notice=""; warning=false
        }
    }
    var title:String {
        switch status {
        case .missing:return "尚未安装输入法"
        case .conflict:return "已有其他或更新的版本"
        case .upgrade:return "输入法有待安装的更新"
        case .off:return InputSources.registered ? "已安装，等待系统启用":"已安装，等待系统识别"
        case .ready:return "已启用，可随时切换"
        case .selected:return "已切换到随译社区版"
        }
    }
    var action:String {
        switch status {
        case .missing:return "安装并启用"
        case .conflict:return "查看安装位置"
        case .upgrade:return "更新输入法"
        case .off:return "继续启用"
        case .ready:return "切到随译"
        case .selected:return "重新安装"
        }
    }

    func check(automatic:Bool=false) async {
        guard !checking,!busy else{return}
        let defaults=UserDefaults.standard
        if automatic {
            let elapsed=Date().timeIntervalSince1970-defaults.double(forKey:"lastCommunityCheck")
            guard preferChecks, elapsed<0 || elapsed>=86400 else {return}
        }
        checking=true
        defer {checking=false}
        do {
            let incoming=try await CommunityUpdates.latest(current:CommunityInput.version)
            try Task.checkCancellation()
            release=incoming
            defaults.set(Date().timeIntervalSince1970,forKey:"lastCommunityCheck")
            message=incoming.map{"发现 \($0.version) · \(ByteCountFormatter.string(fromByteCount:Int64($0.bytes),countStyle:.file))"} ?? "没有更新的正式版"
        } catch is CancellationError {} catch {
            message=(error as? UpdateFailure)?.localizedDescription ?? UpdateFailure.network.localizedDescription
        }
    }

    private func start(_ label:String,body: @escaping @MainActor () async throws -> String) {
        guard !busy else{return}
        activity=label; notice="";warning=false
        Task { @MainActor in
            defer {self.activity=nil;self.refresh()}
            do {self.notice=try await body()}
            catch {self.warning=true; self.notice=error.localizedDescription}
        }
    }

    func installOrSelect() {
        guard !busy else{return}
        refresh()
        if status == .conflict {
            NSWorkspace.shared.activateFileViewerSelecting([CommunityInput.target]);return
        }
        let switchOnly=status == .ready || status == .off
        start(status == .ready ? "正在切换输入源…":"正在启用。若系统询问，请确认添加「随译社区版」。") {
            if switchOnly {try await CommunityInput.activate()} else {try await CommunityInput.install()}
            for _ in 0..<18 {
                if InputSources.selected && !InputSources.running.isEmpty {return "已启动。试打 nihao，按空格选择「你好」。"}
                try await Task.sleep(for:.milliseconds(150))
            }
            guard InputSources.selected else {throw InstallProblem.activation}
            return "已选中输入源。请点下方试打框，检查候选是否出现。"
        }
    }

    func openKeyboardSettings(removing:Bool=false) {
        if removing {try? InputSources.switchAway()}
        if let url=URL(string:"x-apple.systempreferences:com.apple.Keyboard-Settings.extension?InputSources") {
            NSWorkspace.shared.open(url)
        }
    }

    func uninstall(alsoManager:Bool,erase:Bool) {
        start("正在安全移除…") {
            try await CommunityInput.remove(alsoManager:alsoManager,erase:erase)
            if alsoManager || erase {self.quitAfterDismissal=true;return ""}
            return "输入法已移到废纸篓。词库和设置已保留。"
        }
    }

    func update() {
        guard let release,!checking else{return}
        start("正在下载并验证 \(release.version)…") {
            try CommunityInput.ensureManager()
            let hadInput=CommunityInput.installed
            let (manager,helper)=try await CommunityUpdates.prepare(release,manager:CommunityInput.manager,
                                                                  helper:CommunityInput.target,updateInput:hadInput)
            guard hadInput==CommunityInput.installed else {throw InstallProblem.busy}
            self.activity="正在更新程序，请稍候…"
            let wasSelected=InputSources.selected, wasEnabled=InputSources.enabled
            do {
                if hadInput {try await InputSources.stopHelper()}
                try manager.apply()
                try helper?.apply()
                if wasEnabled && hadInput {try await InputSources.enable(CommunityInput.target, select:wasSelected)}
                let config=NSWorkspace.OpenConfiguration()
                config.createsNewApplicationInstance=true
                config.activates=true
                let next=try await NSWorkspace.shared.openApplication(at:CommunityInput.manager,configuration:config)
                guard next.processIdentifier != getpid(),next.bundleIdentifier==MacBundleInfo.manager else {throw InstallProblem.relaunch}
                for _ in 0..<60 where !next.isFinishedLaunching && !next.isTerminated {try await Task.sleep(for:.milliseconds(100))}
                guard !next.isTerminated,next.isFinishedLaunching else {throw InstallProblem.relaunch}
                helper?.finish();manager.finish()
            } catch {
                if hadInput {try? await InputSources.stopHelper()}
                let inputOK=(try? helper?.rollback()) != nil || helper==nil
                let appOK=(try? manager.rollback()) != nil
                if wasEnabled && hadInput {try? await InputSources.enable(CommunityInput.target,select:wasSelected)}
                guard appOK && inputOK else {throw InstallProblem.rollback}
                throw error
            }
            self.quitAfterDismissal=true
            return "已更新"
        }
    }
}

struct CommunityGuide:View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var center:MacInstallCenter
    @State private var sample=""
    @State private var confirmRemoval=false
    @State private var confirmUpdate=false
    @State private var confirmRepair=false
    @State private var removeApp=true
    @State private var erase=false
    @FocusState private var testing:Bool
    private var installed:Bool { center.status != .missing && center.status != .conflict }
    private var headline:some View {
        HStack(spacing:14) {
            Image(nsImage:NSApp.applicationIconImage).resizable().frame(width:56,height:56)
            VStack(alignment:.leading,spacing:4) {
                Text("随译社区版").font(.system(size:21,weight:.bold))
                Text("Mac · "+CommunityInput.version).foregroundStyle(.secondary)
            }
            Spacer()
            Button("完成"){dismiss()}.keyboardShortcut(.cancelAction).disabled(center.busy)
        }
    }

    private var inputCard:some View {
        VStack(alignment:.leading,spacing:12) {
            HStack(spacing:10) {
                Image(systemName:center.active ? "checkmark.circle.fill":"keyboard")
                    .font(.system(size:23)).foregroundStyle(Color.jade)
                VStack(alignment:.leading,spacing:4) {
                    Text(center.title).font(.system(size:16,weight:.semibold))
                    Text(center.localVersion.map{"输入法 "+$0+"   ·   仅当前用户"} ?? "添加到系统输入源，保留其他输入法")
                        .font(.callout).foregroundStyle(Color.mutedInk)
                }
                Spacer()
                if CommunityInput.inApplications {
                    Button(center.action){
                        if center.active {confirmRepair=true}
                        else {center.installOrSelect()}
                    }.buttonStyle(.borderedProminent).accessibilityIdentifier("install-input").disabled(center.busy)
                }
            }
            if !CommunityInput.inApplications {
                Text("请先把「随译社区版」拖到“应用程序”，推出磁盘映像后从那里打开。").font(.callout)
            } else if center.status == .conflict {
                Text("请先核对现有程序。随译不会覆盖不同程序或降级。").font(.callout)
            } else if center.status == .off {
                Text("在「键盘 → 输入法 → 编辑」点＋，只添加「随译社区版」。找不到时，保留已安装的程序，下次登录 Mac 后点「继续启用」。")
                    .font(.callout).foregroundStyle(Color.mutedInk).fixedSize(horizontal:false,vertical:true)
                Button("打开键盘设置") {center.openKeyboardSettings()}.disabled(center.busy)
            } else if installed {
                TextField("点此试打 nihao，空格选词",text:$sample)
                    .textFieldStyle(.roundedBorder).font(.title3).focused($testing)
                    .accessibilityIdentifier("test-system-ime")
                Text("Shift 切换中英文   ·   ⇧ 空格进出翻译   ·   Esc 取消").font(.callout).foregroundStyle(Color.mutedInk)
            } else {
                Text("安装后可在任意普通文本框用全拼选词。翻译默认按需确认。").font(.callout).foregroundStyle(Color.mutedInk)
            }
        }.padding(18).frame(maxWidth:.infinity,alignment:.leading)
            .background(Color.mist,in:RoundedRectangle(cornerRadius:15))
    }

    private var updateCard:some View {
        VStack(alignment:.leading,spacing:12) {
            HStack(spacing:12) {
                Image(systemName:"arrow.triangle.2.circlepath").font(.title3).foregroundStyle(Color.jade)
                VStack(alignment:.leading,spacing:4) {
                    Text("版本更新").font(.headline)
                    Text(center.checking ? "正在检查…":center.message).font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                if center.checking { ProgressView().controlSize(.small) }
                if let update=center.release {
                    Button("更新到 \(update.version.description)"){confirmUpdate=true}.buttonStyle(.borderedProminent)
                        .disabled(center.busy || center.checking || !CommunityInput.inApplications)
                } else {
                    Button("检查更新"){Task {await center.check()}}.disabled(center.checking || center.busy)
                }
            }
            Toggle("打开管理应用时自动检查更新",isOn:$center.preferChecks).toggleStyle(.switch).controlSize(.small)
            Text("每天最多自动检查一次。只向 GitHub 查询公开版本，不发送输入内容。下载和安装前会请你确认。")
                .font(.callout).foregroundStyle(.secondary)
        }.padding(.horizontal,4)
    }

    var body:some View {
        VStack(alignment:.leading,spacing:18) {
            headline
            inputCard
            if let progress=center.activity {
                HStack(spacing:10){ProgressView().controlSize(.small);Text(progress).font(.callout)}
            } else if !center.notice.isEmpty {
                Text(center.notice).font(.callout).foregroundStyle(center.warning ? .orange:Color.jade)
                    .fixedSize(horizontal:false,vertical:true)
            }
            updateCard
            Divider()
            HStack {
                Button("使用说明") {if let url=Bundle.main.url(forResource:"CommunityGuide",withExtension:"html"){NSWorkspace.shared.open(url)}}
                Button("版本记录"){NSWorkspace.shared.open(MacRelease.page)}
                Spacer()
                if center.canRemove {
                    Button("卸载…",role:.destructive){center.refresh();erase=false;removeApp=true;confirmRemoval=true}
                        .accessibilityIdentifier("uninstall-input")
                }
            }.disabled(center.busy)
        }.padding(24).frame(width:536).tint(Color.jade)
        .interactiveDismissDisabled(center.busy)
        .onAppear { center.refresh() }
        .onReceive(NotificationCenter.default.publisher(for:NSApplication.didBecomeActiveNotification)){_ in center.refresh()}
        .onReceive(DistributedNotificationCenter.default().publisher(for:Notification.Name(kTISNotifyEnabledKeyboardInputSourcesChanged as String))){ _ in center.refresh() }
        .onReceive(DistributedNotificationCenter.default().publisher(for:Notification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String))){ _ in center.refresh() }
        .onChange(of:center.busy) {if !center.busy && center.active {testing=true}}
        .alert("重新安装当前输入法？",isPresented:$confirmRepair){
            Button("取消",role:.cancel){}
            Button("重新安装"){center.installOrSelect()}
        }message:{ Text("输入法会短暂退出。请先完成草稿，词库和设置将保留。") }
        .alert("更新随译社区版？",isPresented:$confirmUpdate){
            Button("取消",role:.cancel){}
            Button("下载并更新"){center.update()}
        }message:{Text("请先完成草稿。更新将校验发布签名、保留资料并重新打开随译。macOS 可能要求重新确认。")}
        .sheet(isPresented:$confirmRemoval){removal}
    }

    private var removal:some View {
        VStack(alignment:.leading,spacing:16) {
            Text("卸载随译社区版").font(.title2.bold())
            if center.removalPending {
                Text("先保存草稿。请在「键盘 → 输入法 → 编辑」只选「随译社区版」，点减号移除，再回到这里。保留其他输入法。")
                    .fixedSize(horizontal:false,vertical:true)
                Text("系统确认移除后，才能卸载文件。").font(.callout).foregroundStyle(.secondary)
            } else {
                Text("确认后把选中的社区版程序移到废纸篓。")
            }
            Toggle("同时移除管理应用",isOn:$removeApp)
            Toggle("清除社区版词库、设置和本机密钥",isOn:$erase)
            Text(erase ? "资料文件将移到废纸篓。钥匙串项目删除后不可恢复。第三方工具及其登录不受影响。":"默认保留个人资料，重装后继续使用。")
                .font(.callout).foregroundStyle(erase ? Color.orange:Color.secondary)
            HStack {
                Spacer()
                Button("取消",role:.cancel){confirmRemoval=false}.keyboardShortcut(.cancelAction)
                if center.removalPending {
                    Button("重新检查"){center.refresh()}
                    Button("打开键盘设置"){center.openKeyboardSettings(removing:true)}.buttonStyle(.borderedProminent)
                } else {
                    Button("确认卸载",role:.destructive){
                        confirmRemoval=false
                        center.uninstall(alsoManager:removeApp,erase:erase)
                    }.disabled(!removeApp && !erase && !installed)
                }
            }
        }.padding(24).frame(width:420)
    }
}
