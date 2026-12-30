import Foundation
import CryptoKit
import Security

/// Per-device identity. The public parts travel over the same paired,
/// signed container channel as the iPhone build. No API credential is used.
enum WordVault {
    enum Issue: Error {case identity, noPeer, wrongPeer, malformed, storage}
    #if os(macOS)
    static let origin="mac"
    static let peer="iphone"
    static let directory=FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/SuiYiCommunity/Patterns",isDirectory:true)
    #else
    static let origin="iphone"
    static let peer="mac"
    static let directory=FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0]
        .appendingPathComponent("Patterns",isDirectory:true)
    #endif
    typealias Secret=Curve25519.KeyAgreement.PrivateKey
    private static func query(_ key:String)->[String:Any] {
        var q:[String:Any]=[kSecClass as String:kSecClassGenericPassword,
         kSecAttrService as String:"org.suiyi.community.patterns.1",
         kSecAttrAccount as String:key]
        #if os(iOS)
        q[kSecAttrSynchronizable as String]=false
        #endif
        return q
    }
    #if os(iOS)
    static func removeStarterChunk(_ name:String) {
        guard name.hasPrefix("starter-"),name != "starter-v1" else {return}
        SecItemDelete(query(name) as CFDictionary)
    }
    #endif
    static func readItem(_ key:String)throws->Data? {
        var q=query(key)
        q[kSecReturnData as String]=true
        q[kSecMatchLimit as String]=kSecMatchLimitOne
        #if os(macOS)
        q[kSecUseAuthenticationUI as String]=kSecUseAuthenticationUIFail
        #endif
        var item:CFTypeRef?
        let status=SecItemCopyMatching(q as CFDictionary,&item)
        if status==errSecItemNotFound {return nil}
        guard status==errSecSuccess,let bytes=item as? Data else {throw Issue.identity}
        return bytes
    }
    static func storeItem(_ data:Data,key:String,onlyNew:Bool=false)throws {
        let q=query(key)
        var values:[String:Any]=[kSecValueData as String:data]
        #if os(iOS)
        values[kSecAttrAccessible as String]=kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        #endif
        if !onlyNew {
            let status=SecItemUpdate(q as CFDictionary,values as CFDictionary)
            if status==errSecSuccess {return}
            guard status==errSecItemNotFound else {throw Issue.storage}
        }
        #if os(macOS)
        // Create a *new* item restricted to the user's two signed products.
        // Never edit existing Keychain permissions or prompt during typing.
        let home=FileManager.default.homeDirectoryForCurrentUser
        let macName="随译社区版.app"
        let dirs=[URL(fileURLWithPath:"/Applications"),home.appendingPathComponent("Applications")]
        let expected="org.suiyi.community.mac"
        let main=Bundle.main.bundleIdentifier==expected ? Bundle.main.bundleURL :
            dirs.map{$0.appendingPathComponent(macName)}.first(where:{Bundle(url:$0)?.bundleIdentifier==expected})
        guard let main else {throw Issue.identity}
        let helper=main.appendingPathComponent("Contents/Helpers/SuiYiCommunityInput.app")
        var trusted=[SecTrustedApplication]()
        for (path,bid) in [(main,expected),(helper,"org.suiyi.inputmethod.SuiYiCommunity")] {
            guard let bundle=Bundle(url:path),bundle.bundleIdentifier==bid,
                  let executable=bundle.executableURL else {throw Issue.identity}
            var app:SecTrustedApplication?
            guard SecTrustedApplicationCreateFromPath(executable.path,&app)==errSecSuccess,
                  let app else {throw Issue.identity}
            trusted.append(app)
        }
        var access:SecAccess?
        guard SecAccessCreate("随译 · 个人表达" as CFString,trusted as CFArray,&access)==errSecSuccess,
              let access else {throw Issue.identity}
        values[kSecAttrAccess as String]=access
        values[kSecAttrLabel as String]="随译 · 个人表达"
        #endif
        let status=SecItemAdd(q.merging(values){$1} as CFDictionary,nil)
        guard status==errSecSuccess else {throw Issue.storage}
    }
    static func prepareDirectory()throws {
        let fs=FileManager.default
        try fs.createDirectory(at:directory,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        guard try directory.resourceValues(forKeys:[.isSymbolicLinkKey]).isSymbolicLink != true else {
            throw Issue.storage
        }
        var url=directory
        var flags=URLResourceValues()
        flags.isExcludedFromBackup=true
        try? url.setResourceValues(flags)
    }
    static func put(_ data:Data,at url:URL)throws {
        #if os(iOS)
        try data.write(to:url,options:[.atomic,.completeFileProtection])
        #else
        try data.write(to:url,options:[.atomic])
        try FileManager.default.setAttributes([.posixPermissions:0o600],ofItemAtPath:url.path)
        #endif
    }
    static func bounded(_ file:URL,limit:Int=786432)throws->Data {
        let meta=try file.resourceValues(forKeys:[.fileSizeKey,.isRegularFileKey,.isSymbolicLinkKey])
        guard meta.isRegularFile==true,meta.isSymbolicLink != true,
              let n=meta.fileSize,n>0,n<=limit else {throw Issue.malformed}
        let bytes=try Data(contentsOf:file)
        guard bytes.count<=limit else {throw Issue.malformed}
        return bytes
    }
    static func identity()throws->Secret {
        if let saved=try readItem("private") {return try Secret(rawRepresentation:saved)}
        guard !FileManager.default.fileExists(atPath:directory.appendingPathComponent("own.sealed").path),
              try peerKey()==nil else {throw Issue.identity}
        let fresh=Secret()
        do {try storeItem(fresh.rawRepresentation,key:"private",onlyNew:true)}
        catch {if let other=try readItem("private") {return try Secret(rawRepresentation:other)};throw error}
        return fresh
    }
    static func publicKey()throws->Data {
        let key=try identity().publicKey.rawRepresentation
        #if os(macOS)
        try prepareDirectory()
        try publish(key)
        #endif
        return key
    }
    #if os(macOS)
    static func publish(_ key:Data)throws {
        let path=directory.appendingPathComponent("identity.pub")
        if FileManager.default.fileExists(atPath:path.path) {
            guard try bounded(path,limit:32)==key else {throw Issue.wrongPeer}
        } else {try put(key,at:path)}
    }
    #endif
    static func peerKey()throws->Data? {nil}
    struct Keys: Sendable {
        let local:SymmetricKey
        let transport:SymmetricKey?
        init(secret:Secret,peerBytes:Data?)throws {
            local=HKDF<SHA256>.deriveKey(inputKeyMaterial:SymmetricKey(data:secret.rawRepresentation),
                                       info:Data("SuiYi/local-patterns/1".utf8),outputByteCount:32)
            if let peerBytes {
                guard peerBytes.count==32,peerBytes != secret.publicKey.rawRepresentation else {throw Issue.wrongPeer}
                let peer=try Curve25519.KeyAgreement.PublicKey(rawRepresentation:peerBytes)
                let exchange=try secret.sharedSecretFromKeyAgreement(with:peer)
                transport=exchange.hkdfDerivedSymmetricKey(using:SHA256.self,salt:Data("SuiYi/paired/1".utf8),
                                            sharedInfo:Data("word-and-tone".utf8),outputByteCount:32)
            } else {transport=nil}
        }
        static func active()throws ->Self {try Self(secret:identity(),peerBytes:peerKey())}
        private func scope(_ source:String,remote:Bool,fixture:UUID?)->Data {
            let purpose=fixture.map{"/check/"+$0.uuidString} ?? ""
            return Data(("SuiYi/patterns/v1/"+source+(remote ? "/peer":"/local")+purpose).utf8)
        }
        func seal(_ model:ExpressionBook,remote:Bool,fixture:UUID?=nil)throws->Data {
            guard let key=remote ? transport:local else {throw Issue.noPeer}
            let encoder=PropertyListEncoder()
            encoder.outputFormat = .binary
            let data=try encoder.encode(model)
            guard data.count<786400,let combined=try AES.GCM.seal(data,using:key,
                       authenticating:scope(model.origin,remote:remote,fixture:fixture)).combined else {throw Issue.malformed}
            return combined
        }
        func open(_ data:Data,source:String,remote:Bool,fixture:UUID?=nil)throws->ExpressionBook {
            guard let key=remote ? transport:local else {throw Issue.noPeer}
            guard data.count<=786432 else {throw Issue.malformed}
            let raw=try AES.GCM.open(AES.GCM.SealedBox(combined:data),using:key,
                                   authenticating:scope(source,remote:remote,fixture:fixture))
            let model=try PropertyListDecoder().decode(ExpressionBook.self,from:raw)
            guard model.origin==source,model.valid else {throw Issue.malformed}
            return model
        }
    }
}
