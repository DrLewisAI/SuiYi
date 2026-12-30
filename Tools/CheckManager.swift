import AppKit
import CryptoKit
import Foundation

/// Dev-only integration checks. Supply a read-only older app, the new app, DMG,
/// detached signature and a temporary workspace. Never register a live IME.
@main @MainActor enum CheckManager {
    static func reject(_ action:() throws->Void) {
        do {try action();preconditionFailure("Accepted an invalid update")} catch {}
    }
    static func inputReadiness() {
        typealias State = InputSourceSnapshot
        let direct = State.Entry(enabled:true,selectable:true)
        let blocked = State.Entry(enabled:false,selectable:true)
        let group = State.Entry(enabled:true,selectable:false)
        let inactive = State.Entry(enabled:false,selectable:false)
        let missing=State(parent:nil,legacyMode:nil)
        precondition(!missing.registered && missing.selectedID==nil)
        let orphan=State(parent:nil,legacyMode:direct)
        precondition(!orphan.registered && orphan.selectedID==nil)
        let fresh=State(parent:blocked,legacyMode:nil)
        precondition(fresh.registered && fresh.selectedID==nil && fresh.needsEnabling==MacBundleInfo.ime)
        let enabled=State(parent:direct,legacyMode:nil)
        precondition(enabled.selectedID==MacBundleInfo.ime && enabled.needsEnabling==nil)
        let pending=State(parent:inactive,legacyMode:direct)
        precondition(pending.registered && pending.selectedID==nil && pending.needsEnabling==MacBundleInfo.ime)
        let partial=State(parent:group,legacyMode:blocked)
        precondition(partial.selectedID==nil && partial.needsEnabling==MacBundleInfo.mode)
        precondition(State(parent:group,legacyMode:direct).selectedID==MacBundleInfo.mode)
        precondition(State(parent:direct,legacyMode:blocked).selectedID==MacBundleInfo.ime)
        let notApproved=State(parent:direct,legacyMode:nil,systemApproval:false)
        precondition(notApproved.selectedID==nil && notApproved.needsEnabling==MacBundleInfo.ime)
        precondition(notApproved.removalPending && pending.removalPending==false)
        let stale=State(parent:blocked,legacyMode:nil,systemApproval:true)
        precondition(stale.removalPending && stale.selectedID==nil)
        precondition(State(parent:nil,legacyMode:nil,systemApproval:true).removalPending)
        precondition(!missing.removalPending && !fresh.removalPending)
        precondition(InputSources.hasApproval(nil)==nil)
        precondition(InputSources.hasApproval([["changedKey":"unknown"]])==nil)
        precondition(InputSources.hasApproval([["Bundle ID":"other.fixture"]])==false)
        precondition(InputSources.hasApproval([["Bundle ID":MacBundleInfo.ime]])==true)
        print("PASS direct registration, consent pending, orphaned mode, disabled parent, legacy upgrade and removal guards")
    }
    static func main() async throws {
        inputReadiness()
        let fs=FileManager.default
        let args=CommandLine.arguments.dropFirst().map{URL(fileURLWithPath:$0).resolvingSymlinksInPath()}
        guard args.count==5 else {exit(2)}
        let old=args[0], new=args[1], disk=args[2], proof=args[3]
        let root=args[4].appendingPathComponent(UUID().uuidString)
        try fs.createDirectory(at:root,withIntermediateDirectories:true)
        defer {try? fs.removeItem(at:root)}
        let app=root.appendingPathComponent("Test.app"),helper=root.appendingPathComponent("IME.app")
        try fs.copyItem(at:old,to:app)
        try fs.copyItem(at:old.appendingPathComponent(MacBundleInfo.embedded),to:helper)
        let file=disk.lastPathComponent
        let i1=try MacBundleInfo(app,expecting:MacBundleInfo.manager)
        let h1=try MacBundleInfo(helper,expecting:MacBundleInfo.ime)
        let i2=try MacBundleInfo(new,expecting:MacBundleInfo.manager)
        let h2=try MacBundleInfo(new.appendingPathComponent(MacBundleInfo.embedded),expecting:MacBundleInfo.ime)
        let version=CommunityVersion(i2.version)!
        let raw=try Data(contentsOf:disk,options:.mappedIfSafe)
        let hash=SHA256.hash(data:raw).map{String(format:"%02x",$0)}.joined()
        let signature=try Data(contentsOf:proof)
        let bundleKey=new.appendingPathComponent("Contents/Resources/UpdatePublicKey.txt")
        let publicKey=Data(base64Encoded:try String(contentsOf:bundleKey,encoding:.utf8).trimmingCharacters(in:.whitespacesAndNewlines))!
        func release(tag:String,proof:Bool=true,draft:Bool=false,pre:Bool=false)->[String:Any] {
            var assets=[[String:Any]]()
            assets.append(["name":file,"state":"uploaded","size":raw.count,"digest":"sha256:"+hash])
            if proof {assets.append(["name":file+".sig","state":"uploaded","size":signature.count])}
            return ["draft":draft,"prerelease":pre,"tag_name":tag,"assets":assets]
        }
        func list(_ arr:[[String:Any]],installed:String=i1.version)throws->MacRelease? {
            try MacRelease.latest(JSONSerialization.data(withJSONObject:arr),after:installed)
        }
        let payload=release(tag:"mac-v"+i2.version)
        let chosen=try list([payload,release(tag:"ios-v8.0.0")])!
        let empty=try list([release(tag:"mac-v3.0.0",draft:true),release(tag:"mac-v4.2.0",pre:true),release(tag:"mac-v../../tmp")])
        let current=try list([payload],installed:i2.version)
        precondition(current==nil && empty==nil && chosen.version==version)
        precondition(CommunityVersion("1.10.1")!>CommunityVersion("1.9.99")!)
        for s in ["1", "01.2.3", "1.2.3/evil", "1.2.-1", "..", "1.2.3+4"] {precondition(CommunityVersion(s)==nil)}
        reject {_=try list([release(tag:"mac-v"+i2.version,proof:false)])}
        try chosen.check(disk,proof:signature,key:publicKey)
        // Existing installations must also be able to verify the new DMG.
        // Older builds from before the updater may not include this file.
        let currentKey=old.appendingPathComponent("Contents/Resources/UpdatePublicKey.txt")
        if fs.fileExists(atPath:currentKey.path) {
            let encoded=try String(contentsOf:currentKey,encoding:.utf8).trimmingCharacters(in:.whitespacesAndNewlines)
            let installedKey=Data(base64Encoded:encoded)!
            try chosen.check(disk,proof:signature,key:installedKey)
            print("PASS signed update verified by the previously installed public key")
        }
        reject {try chosen.check(disk,proof:Data(repeating:0,count:64),key:publicKey)}
        reject {try chosen.check(disk,proof:signature,key:Data(repeating:0,count:32))}
        reject {try chosen.check(proof,proof:signature,key:publicKey)}
        print("PASS version ordering, draft/prerelease exclusion, signature, size and corruption checks")
        let data=root.appendingPathComponent("Library/Application Support/SuiYiCommunity/Typing")
        try fs.createDirectory(at:data,withIntermediateDirectories:true)
        let seed=data.appendingPathComponent("fixture")
        try Data("saved".utf8).write(to:seed)
        let personal=root.appendingPathComponent("Library/Application Support/OtherInputFixture")
        try fs.createDirectory(at:personal,withIntermediateDirectories:true)
        let personalFile=personal.appendingPathComponent("unrelated")
        try Data("not community".utf8).write(to:personalFile)
        func validate(_ main:MacBundleInfo,_ kb:MacBundleInfo) throws {
            let a=try MacBundleInfo(app,expecting:MacBundleInfo.manager)
            let k=try MacBundleInfo(helper,expecting:MacBundleInfo.ime)
            let b=try Data(contentsOf:seed)
            precondition(a==main && k==kb && b==Data("saved".utf8))
        }
        for shouldRollBack in [true,false] {
            let (a,k)=try CommunityUpdates.stage(from:new,version:version,manager:app,helper:helper,updateInput:true)
            try a.apply();try k!.apply();try validate(i2,h2)
            if shouldRollBack {
                try k!.rollback();try a.rollback();try validate(i1,h1)
            } else {a.finish();k!.finish()}
        }
        reject {_=try MacReplacement(from:old,to:app,id:MacBundleInfo.manager)}
        reject {_=try MacReplacement(from:app,to:helper,id:MacBundleInfo.ime)}
        let link=root.appendingPathComponent("link.app")
        try fs.createSymbolicLink(at:link,withDestinationURL:app)
        reject {_=try MacReplacement(from:new,to:link,id:MacBundleInfo.manager)}
        try validate(i2,h2)
        try fs.removeItem(at:helper)
        precondition(fs.fileExists(atPath:seed.path))
        let obstacle=data.deletingLastPathComponent().appendingPathComponent("Patterns")
        try fs.createSymbolicLink(at:obstacle,withDestinationURL:personal)
        reject {try CommunityInput.moveUserFiles(home:root)}
        try fs.removeItem(at:obstacle)
        try CommunityInput.moveUserFiles(home:root)
        precondition(!fs.fileExists(atPath:seed.path) && fs.fileExists(atPath:personalFile.path))
        print("PASS \(i1.version)/\(h1.version) → \(version), paired rollback, downgrade/foreign/link refusal, keep/purge and personal edition isolation")
    }
}
