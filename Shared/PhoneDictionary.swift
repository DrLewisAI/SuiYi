#if os(iOS)
import Foundation
import CryptoKit

/// The app and its keyboard have independent, private containers. Only a
/// verified pair of files delivered to that container may replace its list.
enum PhoneDictionary {
    static let current = load()
    static func load() -> SogouLexicon? {
        let fs = FileManager.default
        guard let caches = fs.urls(for:.cachesDirectory,in:.userDomainMask).first,
              let support = fs.urls(for:.applicationSupportDirectory,in:.userDomainMask).first else { return nil }
        return install(caches:caches,support:support)
    }

    static func install(caches:URL, support:URL) -> SogouLexicon? {
        let fs = FileManager.default
        let source = caches.appendingPathComponent("suiyi-personal-v1.incoming")
        let manifest = source.appendingPathExtension("sha256")
        var folder = support.appendingPathComponent("PersonalWords",isDirectory:true)
        let target = folder.appendingPathComponent(SogouLexicon.filename)
        if let wanted = try? String(contentsOf:manifest,encoding:.utf8).trimmingCharacters(in:.whitespacesAndNewlines),
           wanted.count == 64, SogouLexicon(url:source) != nil,
           let bytes = try? Data(contentsOf:source,options:.alwaysMapped),
           SHA256.hash(data:bytes).map({ String(format:"%02x",$0) }).joined() == wanted {
            do {
                try fs.createDirectory(at:folder,withIntermediateDirectories:true,attributes:[.protectionKey:FileProtectionType.complete])
                var values = URLResourceValues()
                values.isExcludedFromBackup = true
                try folder.setResourceValues(values)
                try bytes.write(to:target,options:[.atomic,.completeFileProtection])
                if SogouLexicon(url:target) != nil {
                    try? fs.removeItem(at:source)
                    try? fs.removeItem(at:manifest)
                }
            } catch { /* A failed replacement leaves the previous version intact. */ }
        }
        return SogouLexicon(url:target)
    }
}
#endif
