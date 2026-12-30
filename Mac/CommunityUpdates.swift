import AppKit
import CoreServices
import CryptoKit
import Foundation

struct CommunityVersion:Comparable,CustomStringConvertible {
    let parts:[Int]
    init?(_ value:String) {
        let fields=value.split(separator:".",omittingEmptySubsequences:false)
        guard fields.count==3 else{return nil}
        let parts=fields.compactMap {Int(String($0))}
        guard parts.count==3,parts.allSatisfy({(0...999999).contains($0)}),
              parts.map(String.init).joined(separator:".")==value else{return nil}
        self.parts=parts
    }
    var description:String {parts.map(String.init).joined(separator:".")}
    static func < (lhs:Self,rhs:Self)->Bool {lhs.parts.lexicographicallyPrecedes(rhs.parts)}
}

enum UpdateFailure:LocalizedError {
    case network, metadata, signature, release, image
    var errorDescription:String? {
        switch self {
        case .network:return "无法连接 GitHub。当前输入法不受影响，请稍后重试。"
        case .metadata:return "新版缺少可验证的安装包或签名。已保留当前版本。"
        case .signature:return "安装包校验失败，未安装。请核对发布来源。"
        case .image:return "无法读取新版磁盘映像。请稍后重试。"
        case .release:return "版本或应用标识不一致，已停止更新。"
        }
    }
}

struct MacRelease {
    static let project="a632057588/SuiYi"
    static let page=URL(string:"https://github.com/\(project)/releases")!
    static let feed=URL(string:"https://api.github.com/repos/\(project)/releases?per_page=30")!
    let version:CommunityVersion
    let bytes:Int
    let digest:String
    var filename:String {"SuiYi-Community-Mac-\(version)-universal.dmg"}
    var diskURL:URL {Self.page.appendingPathComponent("download/mac-v\(version)/\(filename)")}
    var signatureURL:URL {diskURL.appendingPathExtension("sig")}
    private struct Release:Decodable {
        let tag_name:String
        let draft:Bool
        let prerelease:Bool
        struct Asset:Decodable {let name:String;let size:Int;let digest:String?;let state:String}
        let assets:[Asset]
    }
    static func latest(_ data:Data, after installed:String)throws -> MacRelease? {
        guard let local=CommunityVersion(installed), data.count<=2_000_000,
              let rows=try? JSONDecoder().decode([Release].self,from:data) else {throw UpdateFailure.metadata}
        let candidates=rows.compactMap { row -> (Release,CommunityVersion)? in
            guard !row.draft,!row.prerelease,row.tag_name.hasPrefix("mac-v"),
                  let v=CommunityVersion(String(row.tag_name.dropFirst(5))),v>local else {return nil}
            return (row,v)
        }
        guard let (row,v)=candidates.max(by:{$0.1<$1.1}) else {return nil}
        let name="SuiYi-Community-Mac-\(v)-universal.dmg"
        let files=row.assets.filter{$0.name==name && $0.state=="uploaded"}
        let proofs=row.assets.filter{$0.name==name+".sig" && $0.state=="uploaded"}
        guard files.count==1,proofs.count==1, let file=files.first,let sig=proofs.first,
              (1...512).contains(sig.size),(1...220_000_000).contains(file.size),
              let d=file.digest, d.hasPrefix("sha256:"),d.utf8.count==71,
              d.dropFirst(7).allSatisfy({"abcdef0123456789".contains($0)}) else {throw UpdateFailure.metadata}
        return MacRelease(version:v,bytes:file.size,digest:String(d.dropFirst(7)))
    }
    func check(_ file:URL,proof:Data,key:Data)throws {
        let props=try file.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey])
        guard props.isRegularFile==true, props.isSymbolicLink != true, props.fileSize==bytes,
              proof.count<=512,let signature=Data(base64Encoded:String(decoding:proof,as:UTF8.self).trimmingCharacters(in:.whitespacesAndNewlines)),
              let signer=try? Curve25519.Signing.PublicKey(rawRepresentation:key) else {throw UpdateFailure.signature}
        let handle=try FileHandle(forReadingFrom:file)
        defer {try? handle.close()}
        var hasher=SHA256()
        while let block=try handle.read(upToCount:1<<20),!block.isEmpty {
            try Task.checkCancellation()
            hasher.update(data:block)
        }
        let actual=hasher.finalize().map{String(format:"%02x",$0)}.joined()
        let message=Data("SuiYi macOS update 1\n\(filename)\n\(actual)\n".utf8)
        guard actual==digest, signer.isValidSignature(signature,for:message) else {throw UpdateFailure.signature}
    }
}

/// Ephemeral, unauthenticated GETs to one public repository. Do not use the
/// system's stored web credentials, cookies, drafts or API settings.
private final class ReleasePolicy:NSObject,URLSessionTaskDelegate,@unchecked Sendable {
    static func allowed(_ url:URL?)->Bool {
        guard let url,url.scheme=="https",url.user==nil,url.password==nil,
              url.port==nil || url.port==443,let host=url.host?.lowercased() else{return false}
        return ["api.github.com","github.com","release-assets.githubusercontent.com","objects.githubusercontent.com"].contains(host)
    }
    func urlSession(_ session:URLSession,task:URLSessionTask,willPerformHTTPRedirection response:HTTPURLResponse,
                    newRequest request:URLRequest,completionHandler:@escaping @Sendable (URLRequest?)->Void) {
        completionHandler(Self.allowed(request.url) ? request:nil)
    }
}

enum CommunityUpdates {
    private static let session:URLSession = {
        let config=URLSessionConfiguration.ephemeral
        config.httpCookieStorage=nil;config.urlCache=nil;config.urlCredentialStorage=nil
        config.timeoutIntervalForRequest=25
        config.timeoutIntervalForResource=360
        return URLSession(configuration:config,delegate:ReleasePolicy(),delegateQueue:nil)
    }()
    private static func valid(_ response:URLResponse,limit:Int)throws {
        guard let http=response as? HTTPURLResponse,http.statusCode==200, ReleasePolicy.allowed(http.url),
              http.expectedContentLength<=limit else {throw UpdateFailure.network}
    }
    private static func fetch(_ url:URL,limit:Int) async throws -> Data {
        let (stream,response)=try await session.bytes(from:url)
        try valid(response,limit:limit)
        var result=Data()
        for try await byte in stream {
            guard result.count<limit else {throw UpdateFailure.metadata}
            result.append(byte)
        }
        return result
    }
    static func latest(current:String) async throws -> MacRelease? {
        try MacRelease.latest(await fetch(MacRelease.feed,limit:2_000_000),after:current)
    }
    static func key()throws -> Data {
        guard let url=Bundle.main.url(forResource:"UpdatePublicKey",withExtension:"txt"),
              let key=Data(base64Encoded:try String(contentsOf:url,encoding:.utf8).trimmingCharacters(in:.whitespacesAndNewlines)),
              key.count==32 else {throw UpdateFailure.signature}
        return key
    }

    static func download(_ item:MacRelease,to directory:URL) async throws -> URL {
        let proof=try await fetch(item.signatureURL,limit:512)
        let (tmp,response)=try await session.download(from:item.diskURL)
        try valid(response,limit:item.bytes)
        let image=directory.appendingPathComponent(item.filename)
        try FileManager.default.moveItem(at:tmp,to:image)
        try item.check(image,proof:proof,key:key())
        // Preserve browser-style provenance. A project signature cannot waive
        // any macOS checks for a newly downloaded version.
        let mark:[String:Any]=[kLSQuarantineTypeKey as String:kLSQuarantineTypeWebDownload,
            kLSQuarantineDataURLKey as String:item.diskURL,kLSQuarantineOriginURLKey as String:MacRelease.page]
        if try image.resourceValues(forKeys:[.quarantinePropertiesKey]).quarantineProperties==nil {
            try (image as NSURL).setResourceValue(mark,forKey:.quarantinePropertiesKey)
        }
        return image
    }

    private static func disk(_ args:[String]) throws {
        let task=Process()
        task.executableURL=URL(fileURLWithPath:"/usr/bin/hdiutil")
        task.arguments=args;task.standardInput=FileHandle.nullDevice
        task.standardOutput=FileHandle.nullDevice;task.standardError=FileHandle.nullDevice
        try task.run()
        task.waitUntilExit()
        if task.terminationStatus != 0 {throw UpdateFailure.image}
    }

    static func prepare(_ item:MacRelease, manager:URL, helper:URL, updateInput:Bool) async throws -> (MacReplacement,MacReplacement?) {
        let fs=FileManager.default
        let local=fs.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString,isDirectory:true)
        let mount=local.appendingPathComponent("disk",isDirectory:true)
        try fs.createDirectory(at:mount,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        var mounted=false
        defer {
            if mounted, (try? disk(["detach","-quiet",mount.path])) != nil {mounted=false}
            if !mounted {try? fs.removeItem(at:local)}
        }
        let image=try await download(item,to:local)
        try Task.checkCancellation()
        try disk(["attach","-readonly","-nobrowse","-noautoopen","-mountpoint",mount.path,image.path])
        mounted=true
        let from=mount.appendingPathComponent("随译社区版.app")
        return try stage(from:from, version:item.version,manager:manager,helper:helper,updateInput:updateInput)
    }
    static func stage(from:URL,version:CommunityVersion,manager:URL,helper:URL,updateInput:Bool)throws -> (MacReplacement,MacReplacement?) {
        let main=try MacReplacement(from:from,to:manager,id:MacBundleInfo.manager)
        let sub=from.appendingPathComponent(MacBundleInfo.embedded)
        let info=try MacBundleInfo(sub,expecting:MacBundleInfo.ime)
        guard let old=main.previous,let installed=CommunityVersion(old.version),version>installed,
              main.incoming.version==version.description,main.incoming.build>old.build,info.version==version.description else {throw UpdateFailure.release}
        let input=updateInput ? try MacReplacement(from:sub,to:helper,id:MacBundleInfo.ime) : nil
        return (main,input)
    }
}
