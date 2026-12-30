import Foundation
import Security

/// Both targets have the same first Keychain access group. Never put keys in defaults, URLs or logs.
enum Keys {
    #if os(macOS)
    private static let directory = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/SuiYiCommunity", isDirectory: true)
    private static let preferenceURL = directory.appendingPathComponent("preferred-engine")
    #endif
    static var preferred: Engine {
        get {
            #if os(macOS)
            if let text = try? String(contentsOf: preferenceURL, encoding: .utf8),
               let engine = Engine(rawValue: text) { return engine }
            return .apple
            #else
            var q = query(.apple)
            q[kSecReturnData as String] = true
            q[kSecMatchLimit as String] = kSecMatchLimitOne
            var item: CFTypeRef?
            guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess,
                  let data = item as? Data, let value = String(data: data, encoding: .utf8),
                  let engine = Engine(rawValue: value) else { return .apple }
            return engine
            #endif
        }
        set {
            #if os(macOS)
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try? newValue.rawValue.write(to: preferenceURL, atomically: true, encoding: .utf8)
            #else
            if newValue == .apple { _ = remove(.apple) }
            else { _ = store(newValue.rawValue, account: .apple) }
            #endif
        }
    }
    #if os(macOS)
    // The login keychain on an ad-hoc macOS build is file based. The
    // LocalAuthentication context flag alone only covers the data-protection
    // keychain. Serialize the scoped, process-local file-keychain UI option.
    private static let queryLock = NSLock()
    private static let credentials = MacCredentials()
    static func discardCachedCredentials() { credentials.clear() }

    // A presence check never requests the secret and never asks for a password.
    static func isConfigured(_ service: Engine) -> Bool {
        guard service != .apple else { return false }
        var metadata = query(service)
        metadata[kSecMatchLimit as String] = kSecMatchLimitOne
        metadata[kSecUseAuthenticationUI as String] = kSecUseAuthenticationUIFail
        let status = SecItemCopyMatching(metadata as CFDictionary, nil)
        return status == errSecSuccess || status == errSecInteractionNotAllowed
    }
    #endif
    private static func query(_ engine: Engine) -> [String: Any] {
        #if os(macOS)
        let account = engine.credentialAccount.rawValue
        #else
        let account = engine.rawValue
        #endif
        return [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "SuiYi.CommunityTranslation.v1",
         kSecAttrAccount as String: engine == .apple ? "preferredEngine" : account]
    }
    static func read(_ engine: Engine) -> String? {
        try? credential(engine, interactive: true)
    }

    // The input method cannot safely open a modal authentication sheet while
    // processing keystrokes. A user may explicitly retry with UI enabled.
    static func credential(_ engine: Engine, interactive: Bool) throws -> String {
        guard engine != .apple else { throw TranslationIssue.missingKey }
        #if os(macOS)
        return try credentials.authorized(engine.credentialAccount, interactive: interactive) {
            try loadKey(engine, interactive: interactive)
        }
        #else
        return try loadKey(engine, interactive: interactive)
        #endif
    }

    private static func loadKey(_ engine: Engine, interactive: Bool) throws -> String {
        var q = query(engine)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        #if os(macOS)
        if interactive { queryLock.lock() }
        else if !queryLock.try() { throw TranslationIssue.lockedKey }
        defer { queryLock.unlock() }
        var previous = DarwinBoolean(false)
        if !interactive {
            guard SecKeychainGetUserInteractionAllowed(&previous) == errSecSuccess,
                  SecKeychainSetUserInteractionAllowed(false) == errSecSuccess
            else { throw TranslationIssue.lockedKey }
            q[kSecUseAuthenticationUI as String] = kSecUseAuthenticationUIFail
        }
        defer {
            if !interactive { _ = SecKeychainSetUserInteractionAllowed(previous.boolValue) }
        }
        #endif
        var item: CFTypeRef?
        let result = SecItemCopyMatching(q as CFDictionary, &item)
        if (!interactive && result != errSecSuccess && result != errSecItemNotFound)
            || result == errSecInteractionNotAllowed || result == errSecAuthFailed || result == errSecUserCanceled {
            throw TranslationIssue.lockedKey
        }
        guard result == errSecSuccess, let data = item as? Data,
              let key = String(data: data, encoding: .utf8) else { throw TranslationIssue.missingKey }
        return key
    }

    #if os(iOS)
    static func addGoogleIfAbsent(_ data:Data) -> Bool {
        guard let value=String(data:data,encoding:.utf8), valid(value), !value.hasPrefix("sk-") else {return false}
        var attributes=query(.helium)
        attributes[kSecValueData as String]=data
        attributes[kSecAttrAccessible as String]=kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        guard SecItemAdd(attributes as CFDictionary,nil)==errSecSuccess else {return false}
        return read(.helium)==value
    }
    #endif
    static func save(_ key: String, for engine: Engine) -> Bool {
        let value = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard engine != .apple, Self.valid(value) else { return false }
        // Catch a paste into the wrong service before saving it.
        if engine.isGoogle && value.hasPrefix("sk-") { return false }
        if engine == .deepSeek && (value.hasPrefix("AIza") || value.hasPrefix("AQ.")) { return false }
        let saved = store(value, account: engine)
        #if os(macOS)
        if saved { credentials.notifyChange() }
        #endif
        return saved
    }
    private static func store(_ value: String, account engine: Engine) -> Bool {
        let q = query(engine)
        var attributes: [String: Any] = [
            kSecValueData as String: Data(value.utf8)
        ]
        #if os(iOS)
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        #else
        attributes[kSecAttrLabel as String] = "随译 · " + (engine == .apple ? "键盘偏好" : (engine.isGoogle ? "Google" : engine.rawValue))
        #endif
        let status = SecItemUpdate(q as CFDictionary, attributes as CFDictionary)
        guard status == errSecItemNotFound else { return status == errSecSuccess }
        return SecItemAdd(q.merging(attributes) { $1 } as CFDictionary, nil) == errSecSuccess
    }
    static func valid(_ key: String) -> Bool {
        (10...500).contains(key.utf8.count) && key.utf8.allSatisfy { (33...126).contains($0) }
    }
    static func remove(_ engine: Engine) -> Bool {
        let status = SecItemDelete(query(engine) as CFDictionary)
        let removed = status == errSecSuccess || status == errSecItemNotFound
        #if os(macOS)
        if removed { credentials.notifyChange() }
        #endif
        return removed
    }
}

private final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

#if os(macOS)
/// Just enough traffic to overlap DNS/TLS with the existing composition
/// delay. No provider credentials, prompt, text, cookies or keep-alive timer.
final class HeliumWarmup: @unchecked Sendable {
    private let lock = NSLock()
    private var lastActivity: TimeInterval?
    private let now: () -> TimeInterval
    init(now: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) { self.now = now }

    func noteRequest() {
        lock.lock()
        defer { lock.unlock() }
        lastActivity = now()
    }

    func takeRequest() -> URLRequest? {
        lock.lock()
        defer { lock.unlock() }
        let time = now()
        if let lastActivity, time - lastActivity < 60 { return nil }
        lastActivity = time
        var head = URLRequest(url: URL(string:"https://generativelanguage.googleapis.com/")!,
                              cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:2)
        head.httpMethod = "HEAD"
        head.httpShouldHandleCookies = false
        return head
    }
}
#endif

enum Cloud {
    #if os(macOS)
    private static let heliumWarmup = HeliumWarmup()
    static func warmHelium() {
        guard let head = heliumWarmup.takeRequest() else { return }
        // Keychain metadata can take a few ms. Never block the IME on it.
        DispatchQueue.global(qos:.userInitiated).async {
            guard Keys.isConfigured(.helium) else { return }
            // The HEAD's response (including a non-2xx) never gates translation.
            session.dataTask(with:head) { _,_,_ in }.resume()
        }
    }
    #endif

    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.urlCache = nil
        config.urlCredentialStorage = nil
        config.timeoutIntervalForRequest = 22
        config.timeoutIntervalForResource = 30
        return URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
    }()

    static func outputLimit(_ job:Job)->Int {
        if job.usesCompactEnglish && job.draft.utf8.count <= 180 {
            return job.previousTranslation == nil ? 384:448
        }
        return min(4096,max(1024, job.draft.utf8.count * 2 + 512))
    }
    static func request(_ job: Job, key: String) throws -> URLRequest {
        guard Keys.valid(key) else { throw TranslationIssue.invalidKey }
        var request: URLRequest
        let body: [String: Any]
        guard job.engine != .apple else {throw TranslationIssue.localError}
        if job.engine.isGoogle {
            // Credentials for Google never travel in a URL or a DeepSeek header.
            request = URLRequest(url: URL(string:"https://generativelanguage.googleapis.com/v1beta/models/\(job.engine.model):generateContent")!)
            request.setValue(key, forHTTPHeaderField:"x-goog-api-key")
            let item:[String:Any] = [
                "type":"object","properties":["text":["type":"string"]],"required":["text"]
            ]
            let schema:[String:Any] = [
                "type":"object", "required":["items"],
                "properties":["items":["type":"array","items":item,"minItems":1,"maxItems":job.canIncludeFallback ? 2 : 1]]
            ]
            var config:[String:Any] = [
                "responseMimeType":"application/json",
                "thinkingConfig":["thinkingLevel":job.engine.googleThinking,"includeThoughts":false],
                "maxOutputTokens":outputLimit(job)
            ]
            if !job.usesCompactEnglish {config["responseJsonSchema"]=schema}
            body = [
                "systemInstruction":["parts":[["text":job.transportInstruction]]],
                "contents":[["role":"user","parts":[["text":job.payload]]]],
                "generationConfig":config
            ]
        } else {
            request = URLRequest(url: URL(string: "https://api.deepseek.com/chat/completions")!)
            request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
            body = [
                "model": job.engine.model, "temperature": job.previousTranslation == nil ? 0.35 : 0.78,
                "messages": [["role": "system", "content": job.instruction],
                             ["role": "user", "content": job.payload]],
                "thinking": ["type": "disabled"], "response_format": ["type": "json_object"],
                "max_tokens": min(4096, max(256, job.draft.utf8.count * 2 + 128)), "stream": false
            ]
        }
        request.timeoutInterval = job.engine.requestTimeout
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return request
    }

    // Only the translated text is required. Older responses may also contain a gloss.
    private struct WireItem: Decodable { let text: String }
    private struct Output: Decodable { let items: [WireItem] }
    private struct DeepSeek: Decodable {
        struct Choice: Decodable {
            struct Message: Decodable { let content: String }
            let message: Message
            let finish_reason: String?
        }
        let choices: [Choice]
    }

    private struct Gemini: Decodable {
        struct Candidate: Decodable {
            struct Content: Decodable {
                struct Part: Decodable {
                    let text: String?
                    let thought: Bool?
                }
                let parts: [Part]
            }
            let content: Content
            let finishReason: String
        }
        let candidates: [Candidate]
    }

    static func decode(_ data: Data, status: Int, for job: Job) throws -> [Suggestion] {
        if job.engine.isGoogle, status != 200 {
            let error = (try? JSONSerialization.jsonObject(with:data) as? [String:Any])?["error"] as? [String:Any]
            let details = error?["details"] as? [[String:Any]] ?? []
            let reasons = details.compactMap { $0["reason"] as? String }
            let message = (error?["message"] as? String ?? "").lowercased()
            if reasons.contains("API_KEY_INVALID") || status == 401 { throw TranslationIssue.invalidKey }
            if status == 402 || reasons.contains("BILLING_DISABLED") ||
               ["billing","prepay","insufficient credits","available balance"].contains(where:message.contains) {
                throw TranslationIssue.googleBilling
            }
            if status == 403 || status == 404 { throw TranslationIssue.googleAccess }
        }
        switch status {
        case 200: break
        case 401, 403: throw TranslationIssue.invalidKey
        case 402: throw TranslationIssue.billing
        case 429: throw TranslationIssue.busy
        default: throw TranslationIssue.service
        }
        let decoder = JSONDecoder()
        let raw: String
        guard job.engine != .apple else {throw TranslationIssue.localError}
        if job.engine.isGoogle {
            guard let result = try? decoder.decode(Gemini.self,from:data), result.candidates.count == 1,
                  let first = result.candidates.first, first.finishReason == "STOP" else {
                throw TranslationIssue.badResponse
            }
            raw = first.content.parts.filter { $0.thought != true }.compactMap(\.text).joined()
            guard !raw.isEmpty else { throw TranslationIssue.badResponse }
        } else {
            guard let result = try? decoder.decode(DeepSeek.self, from: data).choices.first,
                  result.finish_reason == nil || result.finish_reason == "stop" else { throw TranslationIssue.badResponse }
            raw = result.message.content
        }
        return try parse(Data(raw.utf8), for: job)
    }

    static func parse(_ data: Data, for job: Job) throws -> [Suggestion] {
        let decoder = JSONDecoder()
        let items: [WireItem]
        if job.usesCompactEnglish, let line=try? decoder.decode(String.self,from:data) {
            items=[WireItem(text:line)]
        } else if job.usesCompactEnglish, let lines=try? decoder.decode([String].self,from:data) {
            items=lines.map{WireItem(text:$0)}
        } else if job.usesCompactEnglish,
                  let object=try? decoder.decode([String:String].self,from:data),
                  object.count==1,let line=object["en"] ?? object["translation"] {
            items=[WireItem(text:line)]
        } else if job.usesCompactEnglish && job.canIncludeFallback,
                  let object=try? decoder.decode([String:[String]].self,from:data),
                  object.count==1, let lines=object["translations"] ?? object["items"] {
            items=lines.map{WireItem(text:$0)}
        } else if let output = try? decoder.decode(Output.self, from: data) {
            items = output.items
        } else if let array = try? decoder.decode([WireItem].self, from: data) {
            items = array
        } else { throw TranslationIssue.badResponse }
        guard items.count == 1 || (job.canIncludeFallback && items.count == 2) else {
            throw TranslationIssue.badResponse
        }
        let suggestions = items.compactMap { item -> Suggestion? in
            let text = item.text.trimmingCharacters(in:.whitespacesAndNewlines)
            guard !text.isEmpty, text.count <= 6000 else { return nil }
            return Suggestion(text:text,meaning:"")
        }
        guard !suggestions.isEmpty else { throw TranslationIssue.badResponse }
        guard job.mode == .translate, job.language == .english, job.engine != .apple else {return suggestions}
        let original=EnglishDetails(job.draft)
        guard original.protected else {return suggestions}
        let valid=suggestions.filter{original.matches($0.text)}
        guard !valid.isEmpty else {throw TranslationIssue.changedDetails}
        return valid
    }

    /// Once a metered POST has actually started, an edit detaches its UI
    /// but we can still settle its usage. Never start a cancelled job or a
    /// second HTTP request to retrieve the receipt.
    static func meteredPost(_ request:URLRequest,via client:URLSession,
                            meter:HeliumMeter.Storage,ticket:HeliumMeter.Ticket) async throws -> (Data,URLResponse) {
        try await withCheckedThrowingContinuation { continuation in
            guard !Task.isCancelled else {
                meter.finish(ticket,usage:nil,unbilled:true)
                continuation.resume(throwing:CancellationError())
                return
            }
            client.dataTask(with:request) { data,response,error in
                let status=(response as? HTTPURLResponse)?.statusCode ?? 0
                let free=(400...599).contains(status)
                let receipt=free ? nil:data.flatMap{HeliumMeter.Receipt(from:$0)}
                meter.finish(ticket,usage:receipt,unbilled:free)
                if let error {continuation.resume(throwing:error)}
                else if let data,let response {continuation.resume(returning:(data,response))}
                else {continuation.resume(throwing:TranslationIssue.badResponse)}
            }.resume()
        }
    }

    static func translate(_ job: Job, interactive: Bool = true, preferences:PatternStore?=nil) async throws -> [Suggestion] {
        let key = try Keys.credential(job.engine, interactive: interactive)
        try Task.checkCancellation()
        let actual=await MainActor.run {(preferences ?? PatternStore.shared).prepare(job)}
        try Task.checkCancellation()
        let request = try request(actual, key: key)
        #if os(macOS)
        if job.engine == .helium { heliumWarmup.noteRequest() }
        #endif
        try Task.checkCancellation()
        do {
            let (data,response):(Data,URLResponse)
            if job.engine == .helium {
                let meter=HeliumMeter.shared
                let ticket=try meter.begin(bytes:request.httpBody?.count ?? 0,
                    maxOutput:outputLimit(actual),auto:HeliumMeter.automatic,rewrite:actual.previousTranslation != nil)
                (data,response)=try await meteredPost(request,via:session,meter:meter,ticket:ticket)
            } else {
                (data,response)=try await session.data(for:request)
            }
            try Task.checkCancellation()
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            #if os(macOS)
            if status == 401 || status == 403 { Keys.discardCachedCredentials() }
            #endif
            return try decode(data, status: status, for: job)
        } catch let error as URLError {
            throw error.code == .timedOut ? TranslationIssue.slow : TranslationIssue.offline
        }
    }
}
