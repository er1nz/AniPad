import Foundation

struct UpdateVersion: Comparable {
    let numbers: [Int]
    let prerelease: [String]
    init?(_ text: String) {
        let value = text.hasPrefix("v") ? String(text.dropFirst()) : text
        let core = value.split(separator: "+", maxSplits: 1, omittingEmptySubsequences: false)
        guard core.count == 1 || Self.identifiers(String(core[1])) != nil else { return nil }
        let parts = core[0].split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
        let components = parts[0].split(separator: ".", omittingEmptySubsequences: false)
        guard components.count == 3 else { return nil }
        var parsed: [Int] = []
        for component in components {
            guard !component.isEmpty, component.allSatisfy({ $0.isASCII && $0.isNumber }),
                  component.count == 1 || component.first != "0", let number = Int(component) else { return nil }
            parsed.append(number)
        }
        var identifiers: [String] = []
        if parts.count == 2 {
            guard let result = Self.identifiers(String(parts[1])) else { return nil }
            for item in result where item.allSatisfy({ $0.isNumber }) {
                guard item.count == 1 || item.first != "0" else { return nil }
            }
            identifiers = result
        }
        numbers = parsed
        prerelease = identifiers
    }
    private static func identifiers(_ value: String) -> [String]? {
        let parts = value.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        guard parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }) }) else { return nil }
        return parts
    }
    static func < (lhs: Self, rhs: Self) -> Bool {
        if lhs.numbers != rhs.numbers { return lhs.numbers.lexicographicallyPrecedes(rhs.numbers) }
        if lhs.prerelease.isEmpty { return false }
        if rhs.prerelease.isEmpty { return true }
        for (left, right) in zip(lhs.prerelease, rhs.prerelease) where left != right {
            let ln = left.allSatisfy { $0.isNumber }, rn = right.allSatisfy { $0.isNumber }
            if ln && rn { return left.count == right.count ? left < right : left.count < right.count }
            if ln != rn { return ln }
            return left < right
        }
        return lhs.prerelease.count < rhs.prerelease.count
    }
}

struct UpdateAsset: Decodable {
    let name: String
    let size: Int64
    let browser_download_url: URL
    let digest: String?
    var trustedURL: Bool {
        Self.isReleaseURL(browser_download_url)
    }
    static func isReleaseURL(_ url: URL) -> Bool {
        url.scheme == "https" && url.host == "github.com" && url.user == nil && url.password == nil &&
        (url.port == nil || url.port == 443) && url.path.hasPrefix("/er1nz/AniPad/releases/download/")
    }
    static func sha256(_ text: String) -> String? {
        let value = text.lowercased()
        guard value.count == 64, value.allSatisfy({ "0123456789abcdef".contains($0) }) else { return nil }
        return value
    }
    static func checksum(in text: String, filename: String) -> String? {
        for line in text.split(whereSeparator: { $0.isNewline }) {
            let parts = line.split(maxSplits: 1, whereSeparator: { $0.isWhitespace })
            guard parts.count == 2 else { continue }
            let name = parts[1].trimmingCharacters(in: .whitespaces).drop(while: { $0 == "*" })
            if name == filename || name == "./" + filename { return sha256(String(parts[0])) }
        }
        return nil
    }
}

struct UpdateRelease: Decodable {
    let tag_name: String
    let body: String?
    let published_at: String?
    let draft: Bool
    let prerelease: Bool
    let assets: [UpdateAsset]
    var ipa: UpdateAsset? { assets.first { $0.name == "AniPad.ipa" && $0.size > 0 && $0.trustedURL } }
}
