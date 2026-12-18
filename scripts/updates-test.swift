import Foundation

@main struct UpdatesTests {
    static func main() {
        assert(UpdateVersion("1.10.0")! > UpdateVersion("1.9.9")!)
        assert(UpdateVersion("1.1.0")! > UpdateVersion("1.0.1")!)
        assert(UpdateVersion("1.1.0")! == UpdateVersion("v1.1.0+10100")!)
        assert(UpdateVersion("1.1.0-rc.2")! < UpdateVersion("1.1.0-rc.10")!)
        assert(UpdateVersion("1.1.0-rc.10")! < UpdateVersion("1.1.0")!)
        for bad in ["1.1", "1.01.0", "1.1.0-", "1.1.0+", "1.1.0-01", "1.1.0/evil"] { assert(UpdateVersion(bad) == nil) }
        assert(UpdateAsset.isReleaseURL(URL(string: "https://github.com/er1nz/AniPad/releases/download/v1.1.0/AniPad.ipa")!))
        for bad in ["http://github.com/er1nz/AniPad/releases/download/v1/x", "https://evil.com/er1nz/AniPad/releases/download/v1/x", "https://github.com/er1nz/OtherProject/releases/download/v1/x", "https://user@github.com/er1nz/AniPad/releases/download/v1/x"] { assert(!UpdateAsset.isReleaseURL(URL(string: bad)!)) }
        let hash = String(repeating: "a", count: 64)
        assert(UpdateAsset.checksum(in: hash + "  AniPad.ipa\n", filename: "AniPad.ipa") == hash)
        assert(UpdateAsset.checksum(in: hash + " *AniPad.ipa", filename: "AniPad.ipa") == hash)
        assert(UpdateAsset.checksum(in: hash + "  Other.ipa", filename: "AniPad.ipa") == nil)
        assert(UpdateAsset.sha256("xyz") == nil)
        print("Updates semantic-version, release URL and checksum tests passed")
    }
}
