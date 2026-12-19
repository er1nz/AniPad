// GPL-3.0. Preference mapping follows Reynard 0.25.1 DNSOverHTTPSPolicyController.
import Foundation
#if canImport(GeckoView)
import GeckoView
#endif

enum DNSMode: Int, CaseIterable {
    case system = 5, automatic = 2, strict = 3
    var title: String {
        switch self {
        case .system: return "Системный DNS"
        case .automatic: return "DoH с возвратом к системному DNS"
        case .strict: return "Строгий DoH"
        }
    }
}

enum DNSProvider: String, CaseIterable {
    case cloudflare, google, quad9, adguard, custom
    var title: String {
        switch self {
        case .cloudflare: return "Cloudflare"
        case .google: return "Google Public DNS"
        case .quad9: return "Quad9"
        case .adguard: return "AdGuard DNS"
        case .custom: return "Свой сервер"
        }
    }
    var endpoint: String {
        switch self {
        case .cloudflare: return "https://cloudflare-dns.com/dns-query"
        case .google: return "https://dns.google/dns-query"
        case .quad9: return "https://dns.quad9.net/dns-query"
        case .adguard: return "https://dns.adguard-dns.com/dns-query"
        case .custom: return ""
        }
    }
}

enum DNSSettings {
    static var store = UserDefaults.standard
    static var mode: DNSMode {
        get { DNSMode(rawValue: store.object(forKey: "connectivity.dns.mode") as? Int ?? 5) ?? .system }
        set { store.set(newValue.rawValue, forKey: "connectivity.dns.mode") }
    }
    static var provider: DNSProvider {
        get { DNSProvider(rawValue: store.string(forKey: "connectivity.dns.provider") ?? "") ?? .cloudflare }
        set { store.set(newValue.rawValue, forKey: "connectivity.dns.provider") }
    }
    static var customURL: String {
        get { store.string(forKey: "connectivity.dns.custom") ?? "" }
        set { store.set(newValue, forKey: "connectivity.dns.custom") }
    }
    static func validatedURL(_ value: String) -> URL? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.contains(where: { $0.isWhitespace }),
              let parts = URLComponents(string: trimmed), parts.scheme?.lowercased() == "https",
              let host = parts.host, !host.isEmpty, parts.user == nil, parts.password == nil,
              parts.fragment == nil, parts.port.map({ (1...65535).contains($0) }) ?? true, let url = parts.url else { return nil }
        return url
    }
    static var endpoint: String { provider == .custom ? customURL : provider.endpoint }
    static var summary: String { mode == .system ? mode.title : "\(provider.title) · \(mode.title)" }
    static var preferences: [String: Any] {
        let valid = validatedURL(endpoint) != nil
        return ["doh-rollout.enabled": true, "network.trr.mode": valid ? mode.rawValue : DNSMode.system.rawValue,
                "network.trr.uri": valid ? endpoint : DNSProvider.cloudflare.endpoint,
                "network.trr.default_provider_uri": DNSProvider.cloudflare.endpoint,
                "network.trr.excluded-domains": ""]
    }
    static func reset() {
        for key in ["mode", "provider", "custom"] { store.removeObject(forKey: "connectivity.dns." + key) }
        apply()
    }
    static func apply() {
        #if canImport(GeckoView)
        GeckoRuntime.setDefaultPrefs(preferences)
        #endif
    }
    #if canImport(GeckoView)
    @MainActor static func check(host: String = HomeSite.selected.host) async -> String {
        apply()
        return await DNSProbe().run(host: host)
    }
    #endif
}

#if canImport(GeckoView)
@MainActor private final class DNSProbe {
    private var completion: CheckedContinuation<String, Never>?
    private var timeout: Task<Void, Never>?
    func run(host: String) async -> String {
        await withCheckedContinuation { continuation in
            completion = continuation
            timeout = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 12_000_000_000)
                guard !Task.isCancelled else { return }
                self?.finish("DNS не ответил за 12 секунд. Причина неизвестна.")
            }
            Task {
                let start = ProcessInfo.processInfo.systemUptime
                do {
                    var providerResult = ""
                    if DNSSettings.mode != .system {
                        guard let endpoint = DNSSettings.validatedURL(DNSSettings.endpoint),
                              var parts = URLComponents(url: endpoint, resolvingAgainstBaseURL: false) else {
                            finish("Проверьте HTTPS-адрес DoH-сервера.")
                            return
                        }
                        // RFC 8484 wire query for example.com A, transaction ID zero.
                        let query = "AAABAAABAAAAAAAAB2V4YW1wbGUDY29tAAABAAE"
                        var items = parts.queryItems ?? []
                        items.removeAll { $0.name == "dns" }
                        items.append(URLQueryItem(name: "dns", value: query))
                        parts.queryItems = items
                        var request = WebRequest(uri: parts.url!.absoluteString)
                        request.cacheMode = .noStore
                        request.header("Accept", "application/dns-message")
                        request.header("Cache-Control", "no-cache, no-store")
                        let response = try await GeckoWebExecutor.fetch(request, flags: [.anonymous, .noRedirects])
                        guard response.statusCode == 200, !response.redirected,
                              response.header("Content-Type")?.lowercased().hasPrefix("application/dns-message") == true,
                              let body = response.body else {
                            response.body?.close()
                            finish("DoH-сервер вернул неожиданный ответ HTTPS (HTTP \(response.statusCode)).")
                            return
                        }
                        response.setReadTimeout(8)
                        let valid = await Task.detached {
                            body.open()
                            defer { body.close() }
                            var header = [UInt8](repeating: 0, count: 12)
                            var offset = 0
                            while offset < header.count {
                                let count = header.withUnsafeMutableBytes { bytes in
                                    body.read(bytes.baseAddress!.assumingMemoryBound(to: UInt8.self).advanced(by: offset), maxLength: 12 - offset)
                                }
                                if count <= 0 { return false }
                                offset += count
                            }
                            return header[0] == 0 && header[1] == 0 && header[2] & 0x80 != 0 && header[3] & 0x0f == 0 && (header[6] != 0 || header[7] != 0)
                        }.value
                        guard valid else { finish("DoH-сервер не вернул ожидаемый ответ DNS."); return }
                        providerResult = "DoH-сервер ответил через HTTPS Gecko за \(Int((ProcessInfo.processInfo.systemUptime - start) * 1000)) мс. "
                    }
                    guard completion != nil else { return }
                    let addresses = try await GeckoWebExecutor.resolve(host)
                    guard !addresses.isEmpty else {
                        finish("Gecko вернул пустой ответ DNS.")
                        return
                    }
                    let elapsed = Int((ProcessInfo.processInfo.systemUptime - start) * 1000)
                    let detail = DNSSettings.mode == .system ? "Выбран системный DNS." : "Настройки DoH переданы Gecko. Режим и записи TRR можно сверить в таблице DNS Gecko."
                    finish("\(providerResult)Gecko разрешил имя \(host). Вся проверка заняла \(elapsed) мс. Возможен ответ из кэша. \(detail)")
                } catch {
                    let kind = (error as? WebRequestError)?.kind
                    let reason: String
                    switch kind {
                    case .unknownHost: reason = "Gecko не смог разрешить имя DNS."
                    case .offline, .noInternet: reason = "Нет подключения к сети."
                    case .netTimeout: reason = "Истекло время ожидания DNS."
                    case .securitySSL, .securityBadCertificate: reason = "Ошибка защищённого соединения DNS."
                    default: reason = "Проверка DNS в Gecko завершилась ошибкой. Причина неизвестна."
                    }
                    finish(reason)
                }
            }
        }
    }
    private func finish(_ result: String) {
        timeout?.cancel()
        timeout = nil
        completion?.resume(returning: result)
        completion = nil
    }
}
#endif
