# Сторонние компоненты

AniPad использует библиотеки, Gecko Helper и Swift-интерфейсы из [Reynard и GeckoView 0.25.1](https://github.com/minh-ton/reynard-browser/tree/b23e5bec6bf3e140294009400d06b2bcedaaa1b8). Авторы — Minh Ton и участники Reynard. Лицензия — [GPL-3.0](../LICENSE).

Gecko 162.0 разработали Mozilla и участники проекта Firefox. В этой версии Reynard используется [Firefox e1faf9f](https://github.com/mozilla-firefox/firefox/tree/e1faf9f52600559fe0ac1366c4f05c58cf746cd7) с [патчами Reynard](https://github.com/minh-ton/reynard-browser/tree/b23e5bec6bf3e140294009400d06b2bcedaaa1b8/patches). См. [MPL 2.0](LICENSE.firefox).

В IPA также входят уведомления для [BlurUIKit](BlurUIKit-LICENSE), [ZIPFoundation](ZipFoundation-LICENSE) и [idevice](idevice-LICENSE).

## Подключение и обновления

В AniPad 1.1.0 настройки DNS-over-HTTPS основаны на [реализации Reynard](https://github.com/minh-ton/reynard-browser/tree/b23e5bec6bf3e140294009400d06b2bcedaaa1b8/browser/Reynard/Client/Interface/Library/Settings/Sections/Privacy/DNSOverHTTPS). Запросы DNS выполняет Gecko. Список провайдеров и ссылки на их документацию приведены в [описании версии](../docs/changes-1.1.0.md).

Для проверки обновлений AniPad запрашивает [публичные релизы проекта](https://github.com/er1nz/AniPad/releases). Контрольную сумму IPA приложение вычисляет с помощью CryptoKit из iPadOS.

## Что устанавливается отдельно

[uBlock Origin](https://github.com/gorhill/uBlock) устанавливается отдельно из Mozilla Add-ons.

[GPT-13](https://github.com/JKleissJL/GPT-13) служил примером при разработке оболочки.

## Иконка

На иконке — сгенерированное изображение Мегумин из KonoSuba. Лицензии на код не распространяются на изображение и персонажа. [Уведомление об использовании иконки](Icon.txt).
