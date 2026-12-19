import Foundation

enum ConnectionIssue {
    static func proxyMessage(_ kind: String) -> String {
        switch kind {
        case "unknownProxyHost": return "Не удалось определить IP-адрес прокси. Проверьте адрес сервера и DNS."
        case "proxyConnectionRefused": return "Прокси отклонил подключение. Проверьте адрес и порт."
        case "netTimeout": return "Время ожидания истекло. Прокси или сайт не ответил."
        case "unknown", "netInterrupt", "netReset", "connectionRefused":
            return "Не удалось установить соединение. Проверьте адрес, порт и данные для входа. Причина может быть и на стороне сайта."
        default: return message(kind)
        }
    }
    static func canRetry(_ kind: String) -> Bool {
        ["unknownHost", "netInterrupt", "netTimeout", "connectionRefused", "netReset"].contains(kind)
    }
    static func message(_ kind: String) -> String {
        switch kind {
        case "unknownHost": return "DNS не смог определить адрес сайта."
        case "securitySSL", "securityBadCertificate", "badHSTSCertificate": return "Ошибка TLS. Проверьте дату и время на iPad."
        case "offline", "noInternet": return "Нет подключения к интернету."
        case "netTimeout": return "Сайт не ответил вовремя."
        case "netInterrupt", "netReset", "connectionRefused": return "Соединение с сайтом прервалось."
        case "contentCrashed": return "Процесс страницы завершился. Перезагрузите страницу."
        case "redirectLoop": return "Сайт зациклил перенаправления."
        default: return "Gecko не смог открыть страницу. Причина неизвестна."
        }
    }
}
