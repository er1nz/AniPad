import Foundation

@main struct ConnectivityTests {
    static func main() throws {
        for kind in ["netTimeout", "unknownHost", "netReset"] { assert(ConnectionIssue.canRetry(kind)) }
        for kind in ["securitySSL", "noInternet", "phishing", "unknown"] { assert(!ConnectionIssue.canRetry(kind)) }
        assert(Set(["unknownHost", "securitySSL", "noInternet", "netTimeout", "contentCrashed", "unknown"].map(ConnectionIssue.message)).count == 6)
        assert(Set(["unknownProxyHost", "proxyConnectionRefused", "netTimeout", "securitySSL", "offline", "unknown"].map(ConnectionIssue.proxyMessage)).count == 6)
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: folder) }
        let cutoff = Date().addingTimeInterval(-86400)
        for name in ["CFNetworkDownload_old.tmp", "CFNetworkDownload_new.tmp", "cookies.sqlite", "history", "profile.tmp", "AniPad.ipa"] {
            let file = folder.appendingPathComponent(name)
            try Data().write(to: file)
            if !name.contains("new") { try fm.setAttributes([.modificationDate: cutoff.addingTimeInterval(-60)], ofItemAtPath: file.path) }
        }
        let count = try StorageFiles.removeTemporary(in: folder, before: cutoff)
        let remaining = try fm.contentsOfDirectory(atPath: folder.path)
        assert(count == 1 && remaining.count == 5 && !remaining.contains("CFNetworkDownload_old.tmp"))
        print("Network errors and scoped temporary cleanup passed")
    }
}
