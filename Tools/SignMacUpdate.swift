import CryptoKit
import Foundation

// This utility runs only on the release maintainer's machine, never in the app.
// The key file must be outside any source tree. Only the public key is printed.
enum SignError: Error { case usage, unsafeFile, mismatch }
let argv = CommandLine.arguments
guard argv.count >= 3 else { throw SignError.usage }
let url=URL(fileURLWithPath:argv[2]).standardizedFileURL
let fs=FileManager.default
guard url.path.hasPrefix("/"), !url.path.hasPrefix(fs.currentDirectoryPath + "/") else {throw SignError.unsafeFile}
if argv[1]=="init" {
    guard argv.count==3, !fs.fileExists(atPath:url.path) else {throw SignError.unsafeFile}
    let key=Curve25519.Signing.PrivateKey()
    umask(0o077)
    try key.rawRepresentation.write(to:url,options:.withoutOverwriting)
    print(key.publicKey.rawRepresentation.base64EncodedString())
} else {
    guard argv.count==5, argv[1]=="sign" else {throw SignError.usage}
    let meta=try fs.attributesOfItem(atPath:url.path)
    guard meta[.type] as? FileAttributeType == .typeRegular,
          (meta[.posixPermissions] as? NSNumber)?.intValue == 0o600,
          (meta[.ownerAccountID] as? NSNumber)?.uint32Value == getuid() else { throw SignError.unsafeFile }
    let key=try Curve25519.Signing.PrivateKey(rawRepresentation:Data(contentsOf:url))
    guard key.publicKey.rawRepresentation.base64EncodedString()==argv[3] else {throw SignError.mismatch}
    let file=URL(fileURLWithPath:argv[4])
    let digest=SHA256.hash(data:try Data(contentsOf:file,options:.mappedIfSafe)).map { String(format:"%02x",$0) }.joined()
    let data=Data("SuiYi macOS update 1\n\(file.lastPathComponent)\n\(digest)\n".utf8)
    let signature=try key.signature(for:data)
    guard key.publicKey.isValidSignature(signature,for:data) else {throw SignError.mismatch}
    try (signature.base64EncodedString()+"\n").write(to:file.appendingPathExtension("sig"),atomically:true,encoding:.utf8)
}
