#if os(iOS)
import Foundation
import Security

/// A short, opt-in handshake between the containing app and its keyboard.
/// The record holds only fixed self-test status. No caller names or typed text.
enum PhoneKeyboardCheck {
    struct Result: Codable {
        var id = UUID()
        var expires = Date().addingTimeInterval(240)
        var keyboardReady = false
        var access = false
        var deepSeekReady = false
        var heliumReady:Bool?
        var requestedService:String?
        var service:Engine {requestedService == Engine.helium.rawValue ? .helium:.deepSeek}
        var ready:Bool {service == .helium ? heliumReady == true:deepSeekReady}
        var rimeReady = false
        var firstCandidate = false
        var testAPI = false
        var apiState: String?
        var response: String?
        var elapsedMs: Int?
        var issue: String?
    }
    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "SuiYi.PhoneCheck.v1",
         kSecAttrAccount as String: "extension-state"]
    }
    static func start(testAPI: Bool = false,service:Engine = .deepSeek) -> UUID {
        var ticket = Result()
        ticket.requestedService=service.rawValue
        ticket.testAPI = testAPI && service != .apple
        clear()
        guard let data = try? JSONEncoder().encode(ticket) else { return ticket.id }
        var entry = query
        entry[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        entry[kSecValueData as String] = data
        SecItemAdd(entry as CFDictionary,nil)
        return ticket.id
    }
    static func clear() { SecItemDelete(query as CFDictionary) }
    static func read() -> Result? {
        var q = query
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary,&item) == errSecSuccess, let data = item as? Data,
              let result = try? JSONDecoder().decode(Result.self,from:data) else { return nil }
        guard result.expires > Date() else { clear(); return nil }
        return result
    }
    @MainActor static func report(access: Bool, usesRime: Bool) {
        guard var report = read() else { return }
        report.keyboardReady = true
        report.access = access
        report.rimeReady = usesRime
        report.deepSeekReady = access && Keys.read(.deepSeek) != nil
        report.heliumReady = access && Keys.read(.helium) != nil
        if let engine = RimeInput() {
            for c in "nihao" { engine.append(String(c)) }
            report.firstCandidate = engine.candidates.first?.text == "你好"
        }
        let run = report.testAPI && report.apiState == nil && access && report.ready
        if run { report.apiState = "running" }
        save(report)
        guard run else { return }
        let id = report.id
        Task { @MainActor in
            guard read()?.id == id else { return }
            let sample = Composer()
            sample.enablePhoneTranslation()
            sample.networkAllowed = { access && read()?.id == id }
            sample.setEngine(report.service)
            sample.changeMode(.translate)
            for ch in "wokuaidaole" { sample.type(String(ch)) }
            sample.space()
            guard sample.draft == "我快到了" else {
                guard var result = read(), result.id == id else { return }
                result.apiState = "failed"
                result.issue = "自检拼音与预期不同"
                save(result)
                return
            }
            let start = Date()
            sample.refreshPhoneLive(force:true)
            for _ in 0..<Int((report.service.requestTimeout+2)*10) {
                guard read()?.id == id else { sample.reset(); return }
                if sample.phoneLive?.busy != true { break }
                try? await Task.sleep(for: .milliseconds(100))
            }
            guard let live = sample.phoneLive, var result = read(), result.id == id else { return }
            result.elapsedMs = Int(Date().timeIntervalSince(start) * 1000)
            if live.ready && live.source == report.service.rawValue && live.error == nil {
                result.apiState = "ok"
                result.response = live.text
            } else {
                result.apiState = "failed"
                result.issue = (live.error ?? .slow).rawValue
            }
            sample.reset()
            save(result)
        }
    }
    private static func save(_ report: Result) {
        guard let data = try? JSONEncoder().encode(report), read()?.id == report.id else { return }
        SecItemUpdate(query as CFDictionary,[kSecValueData as String:data] as CFDictionary)
    }
}
#endif
