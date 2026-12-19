import Foundation
import Network

// A draft uses its own TCP connection so other Gecko windows keep their current route.
final class ProxyProbe {
    private let connection: NWConnection
    private var completion: ((String) -> Void)?
    private var deadline: DispatchWorkItem?

    init(profile: NetworkProfile) {
        connection = NWConnection(host: NWEndpoint.Host(profile.host),
                                  port: NWEndpoint.Port(rawValue: UInt16(profile.port))!, using: .tcp)
    }

    func run(kind: String, login: ProxyLogin?, site: String, completion: @escaping (String) -> Void) {
        self.completion = completion
        let start = ProcessInfo.processInfo.systemUptime
        let timeout = DispatchWorkItem { [weak self] in self?.finish("Прокси не ответил за 15 секунд.") }
        deadline = timeout
        DispatchQueue.main.asyncAfter(deadline: .now() + 15, execute: timeout)
        connection.stateUpdateHandler = { [weak self] state in
            guard let self = self, self.completion != nil else { return }
            switch state {
            case .ready:
                let success = {
                    let ms = Int((ProcessInfo.processInfo.systemUptime - start) * 1000)
                    self.finish("Прокси открыл соединение с \(site):443 за \(ms) мс.")
                }
                if kind == "http" {
                    self.http(site, login: login, success: success)
                } else {
                    self.socks(site, login: login, success: success)
                }
            case .failed, .waiting:
                self.finish("Не удалось подключиться к прокси. Проверьте сеть, адрес и порт.")
            default: break
            }
        }
        connection.start(queue: .main)
    }

    func cancel() {
        deadline?.cancel()
        completion = nil
        connection.cancel()
    }
    private func finish(_ message: String) {
        let callback = completion
        cancel()
        callback?(message)
    }
    private func send(_ bytes: [UInt8], then: @escaping () -> Void) {
        connection.send(content: Data(bytes), completion: .contentProcessed { error in
            guard self.completion != nil else { return }
            if error == nil { then() } else { self.finish("Прокси прервал соединение.") }
        })
    }
    private func read(_ count: Int, maximum: Int? = nil, then: @escaping ([UInt8]) -> Void) {
        connection.receive(minimumIncompleteLength: count, maximumLength: maximum ?? count) { data, _, _, error in
            guard self.completion != nil else { return }
            guard error == nil, let data = data, data.count >= count else {
                self.finish("Прокси закрыл соединение. Проверьте тип прокси и данные для входа.")
                return
            }
            then(Array(data))
        }
    }

    private func http(_ site: String, login: ProxyLogin?, success: @escaping () -> Void) {
        var request = "CONNECT \(site):443 HTTP/1.1\r\nHost: \(site):443\r\n"
        if let login = login {
            let token = Data("\(login.username):\(login.password)".utf8).base64EncodedString()
            request += "Proxy-Authorization: Basic \(token)\r\n"
        }
        var header = Data()
        func receiveHeader() {
            read(1, maximum: 4096) { chunk in
                header.append(contentsOf: chunk)
                if header.count > 16384 { self.finish("Слишком большой ответ прокси."); return }
                guard header.range(of: Data([13, 10, 13, 10])) != nil else { receiveHeader(); return }
                let parts = String(decoding: header.prefix { $0 != 13 }, as: UTF8.self).split(separator: " ")
                guard parts.count >= 2, ["HTTP/1.0", "HTTP/1.1"].contains(String(parts[0])),
                      let status = Int(parts[1]) else { self.finish("Некорректный ответ HTTP-прокси."); return }
                switch status {
                case 200...299: success()
                case 407: self.finish("Прокси требует авторизацию. Проверьте логин и пароль. Проверка поддерживает HTTP Basic.")
                default: self.finish("Прокси вернул HTTP \(status) при подключении к \(site).")
                }
            }
        }
        send(Array((request + "\r\n").utf8), then: receiveHeader)
    }

    private func socks(_ site: String, login: ProxyLogin?, success: @escaping () -> Void) {
        func connect() {
            let host = Array(site.utf8)
            send([5, 1, 0, 3, UInt8(host.count)] + host + [1, 187]) {
                self.read(4) { reply in
                    guard reply[0] == 5, reply[1] == 0, reply[2] == 0 else {
                        self.finish("SOCKS5 отклонил подключение к \(site). Код \(reply[1]).")
                        return
                    }
                    switch reply[3] {
                    case 1: self.read(6) { _ in success() }
                    case 4: self.read(18) { _ in success() }
                    case 3: self.read(1) { size in self.read(Int(size[0]) + 2) { _ in success() } }
                    default: self.finish("Некорректный ответ SOCKS5.")
                    }
                }
            }
        }
        let method: UInt8 = login == nil ? 0 : 2
        send([5, 1, method]) {
            self.read(2) { reply in
                guard reply == [5, method] else { self.finish("Проверьте тип прокси и способ входа в SOCKS5."); return }
                guard let login = login else { connect(); return }
                let user = Array(login.username.utf8)
                let password = Array(login.password.utf8)
                var auth: [UInt8] = [1, UInt8(user.count)]
                auth += user
                auth.append(UInt8(password.count))
                auth += password
                self.send(auth) {
                    self.read(2) { response in
                        guard response == [1, 0] else { self.finish("SOCKS5 отклонил логин или пароль."); return }
                        connect()
                    }
                }
            }
        }
    }
}
