import AppKit
import InputMethodKit
import Carbon

let application = NSApplication.shared
application.setActivationPolicy(.accessory)
let connection = Bundle.main.object(forInfoDictionaryKey: "InputMethodConnectionName") as! String
let server = IMKServer(name: connection, bundleIdentifier: Bundle.main.bundleIdentifier!)!
@MainActor private func checkCompanionIfSelected() {
    let current=TISCopyCurrentKeyboardInputSource().takeRetainedValue()
    guard let pointer=TISGetInputSourceProperty(current,kTISPropertyBundleID),
          Unmanaged<CFString>.fromOpaque(pointer).takeUnretainedValue() as String == Bundle.main.bundleIdentifier else {return}
    PatternStore.shared.activate()
}
let activationMonitor = NSWorkspace.shared.notificationCenter.addObserver(
    forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
) { _ in MainActor.assumeIsolated {
    InputSession.frontApplicationChanged()
    checkCompanionIfSelected()
} }
let wakeMonitor = NSWorkspace.shared.notificationCenter.addObserver(
    forName: NSWorkspace.didWakeNotification, object:nil, queue:.main
) { _ in MainActor.assumeIsolated {checkCompanionIfSelected()} }
Task { @MainActor in KeyboardLook.current.reload();PersonalShelf.shared.load();PatternStore.shared.activate(force:true) }
let patternMonitor=DistributedNotificationCenter.default().addObserver(
    forName:PatternExchange.controls,object:nil,queue:.main
) { _ in MainActor.assumeIsolated {KeyboardLook.current.reload();PersonalShelf.shared.load();PatternStore.shared.activate(force:true)} }
withExtendedLifetime(server) { application.run() }
