<p align="center">
  <img src="assets/megumin.png" width="190" alt="Мегумин из KonoSuba">
</p>

---

<h1 align="center">
  <img src="assets/readme-wordmark.svg" width="600" alt="AniPad">
</h1>

<p align="center"><b>AnimeLib/Lib.social · iPadOS · Gecko</b></p>

<p align="center">
  <a href="https://github.com/er1nz/AniPad/stargazers"><img alt="Stars" src="https://custom-icon-badges.demolab.com/github/stars/er1nz/AniPad?color=c84660&amp;labelColor=782a45&amp;style=for-the-badge&amp;logo=star&amp;label=Stars&amp;logoColor=white"></a>
  <a href="https://github.com/er1nz?tab=followers"><img alt="Follow" src="https://custom-icon-badges.demolab.com/github/followers/er1nz?color=8652b0&amp;labelColor=4b2c68&amp;style=for-the-badge&amp;logo=person-add&amp;label=Follow&amp;logoColor=white"></a>
</p>

<p align="center">
  <a href="https://github.com/er1nz/AniPad/releases/latest"><img alt="Скачать IPA" src="https://img.shields.io/badge/Скачать-IPA-f4a45f?style=for-the-badge&amp;logo=apple&amp;logoColor=white&amp;labelColor=73334b"></a>
</p>

https://github.com/user-attachments/assets/e69bb8b3-498f-4b41-9a54-cffd5c38f741
<p align="center">
  <b>Залетайте в наш <a href="https://t.me/anipad1">Telegram!</a></b>
</p>

---

AniPad открывает [AnimeLib](https://animelib.org/ru) и любой другой сайт Lib.social на iPad в браузере на базе Reynard и Gecko. Каталог, плеер и ваш аккаунт остаются на сайте.

## 1.2.0 · Что нового

AniPad запоминает, где вы остановились в каждой серии. С экрана блокировки можно поставить видео на паузу или перемотать на 15 секунд. Если смотрите перед сном, включите таймер в меню «…».

В закладках появились обложки, папки и поиск. Теперь можно открыть два окна рядом, выбрать цвет панели и увеличить текст на странице. А если для доступа к сайту нужен прокси, вставьте его одной строкой и проверьте до сохранения.

[Что ещё изменилось в версии 1.2.0](https://github.com/er1nz/AniPad/releases/tag/v1.2.0)

[![Что нового в AniPad 1.2.0 - открыть ролик со звуком](docs/anipad-1.2.0.webp)](https://er1nz.github.io/AniPad/)

[Смотреть ролик со звуком · 56 секунд](https://er1nz.github.io/AniPad/)

## Совместимость с iPadOS

Для AniPad 1.2.0 (сборка 10200) нужен iPad с процессором ARM64 и установленным [TrollStore](https://github.com/opa334/TrollStore#supported-versions). **Активный джейлбрейк не нужен.**

| iPadOS | Подходящие версии |
| --- | --- |
| 15 | Все версии 15.x, начиная с 15.0 |
| 16 | С 16.0 по 16.6.1 включительно, а также 16.7 RC (сборка 20H18) |
| 17 | Только 17.0 |

Выпуск 16.7 и обновления 16.7.x не подходят. Последняя версия с поддержкой TrollStore - **iPadOS 17.0**. На 17.0.1 и новее установить AniPad через TrollStore нельзя.

## Установка на iPad

1. Скачайте [AniPad.ipa](https://github.com/er1nz/AniPad/releases/download/v1.2.0/AniPad.ipa).
2. Откройте файл в TrollStore и нажмите **Install**.
3. Запустите AniPad с домашнего экрана.

**При обновлении оставьте старую версию установленной.** Установите новую поверх неё, чтобы сохранить профиль, закладки и историю. Если у старой сборки другой идентификатор пакета, TrollStore установит вторую копию. Идентификатор этой сборки - `com.er1nz.Anipad`.

Версию проверяли на iPad Pro 11″ (2021, M1) с iPadOS 15.7, TrollStore и активным Dopamine rootless.

## Как настроить подключение

В меню **«…»** откройте раздел **Подключение**.

- **Сетевые профили и прокси.** Выберите HTTP или SOCKS5 и нажмите «Вставить из буфера». Подойдут строки `IPv4:порт` и `IPv4:порт:логин:пароль`. Нажмите «Проверить прокси» перед сохранением. Профиль запоминает и настройки DNS. Он действует во всех окнах Gecko. Для обновлений приложения используется системная сеть.
- **Экономия трафика.** Ограничивает предзагрузку и отключает автоматическую проверку обновлений. Чтобы применить все изменения, перезагрузите страницу.
- **DNS-over-HTTPS.** По умолчанию Gecko использует системный DNS. Чтобы включить DoH, выберите провайдера и режим. Если сервер недоступен, автоматический режим разрешает вернуться к системному DNS. В строгом режиме сайт в этом случае может не открыться.
- **Зеркала AnimeLib.** Нажмите **Проверить** и выберите доступный адрес. Можно включить автоподбор на случай сетевой ошибки. При смене домена может понадобиться повторный вход. Если идёт видео, сначала поставьте его на паузу.

## Обновления

В **«…» → Обновления** можно проверить стабильные релизы вручную или включить проверку при запуске раз в сутки. AniPad сверяет SHA-256 скачанного файла с данными релиза. Затем вы выбираете, открыть IPA в TrollStore или сохранить её в «Файлы».

## Меню «…»

Вверху меню можно вернуться на главную, скопировать ссылку, добавить страницу в закладки или открыть новое окно. AniPad хранит на устройстве до 500 закладок и 100 последних страниц истории.

В **Хранилище** можно очистить кэш и оставить данные входа, закладки и историю. Удаление cookies и данных сайтов - отдельное действие с подтверждением.

Чтобы установить блокировщик, выберите **uBlock Origin → Установить из Mozilla Add-ons** и проверьте запрашиваемые разрешения. После установки в том же меню можно отключить расширение или открыть «Списки фильтров». При первом запуске и после обновления списков фильтры могут загрузиться с задержкой.

## Просмотр видео

Видео открывается в плеере сайта. Доступность записи зависит от региона, видеосервиса и того, разрешает ли он встраивать плеер. Можно развернуть видео на весь экран. Если плеер поддерживает Now Playing, управлять воспроизведением можно с экрана блокировки и из Пункта управления iPad.

В разделе «Диагностика видео» видны состояние плеера, позиция в секундах и версия Gecko. Счётчики показывают, сколько раз процессы вкладок запускались с подтверждённым флагом `CS_DEBUGGED` и сколько раз подтверждения не было. По этим числам нельзя узнать, как долго работал JIT.

## Сборка из исходников

Версия 1.2.0 собрана на macOS с Xcode 16.4 (16F6) и SDK iPhoneOS 18.5. Команды для сборки из корня проекта в этой среде приведены ниже.

```sh
export DEVELOPER_DIR=/Applications/Xcode_16.4.app/Contents/Developer
sh scripts/prepare
sh scripts/ldid-macos
sh scripts/build
python3 -B scripts/verify_ipa.py dist/AniPad.ipa
shasum -a 256 -c dist/AniPad.ipa.sha256
```

Скрипты загружают Reynard 0.25.1 и ldid, проверяют контрольные суммы и собирают `dist/AniPad.ipa`. Состав пакета и лицензии описаны в [списке компонентов](licenses/README.md).

<details>
<summary>Версии системы для компонентов и проверка JIT</summary>

Основное приложение, Reynard Helper и расширение «Поделиться» собраны для ARM64 с минимальной версией системы 15.0. У основного приложения она указана в `MinimumOSVersion` и `LC_BUILD_VERSION`. Для GeckoView и XUL минимум - 13.0.

На iPadOS 15 каждый процесс Helper проверяет у себя флаг `CS_DEBUGGED`. Если флаг установлен, Helper один раз отправляет подтверждение через группу `group.com.er1nz.Anipad.runtime`. AniPad также может проверить флаг у процесса вкладки напрямую. Если оба способа не подтвердили флаг, Gecko получает статус «без JIT».

</details>

## Авторы и лицензии

AniPad - независимый проект. Он не связан с AnimeLib, Mozilla или командой Reynard. Аккаунты и каталог обслуживает AnimeLib.

Спасибо [Minh Ton](https://github.com/minh-ton) и [участникам Reynard](https://github.com/minh-ton/reynard-browser/graphs/contributors) за браузер, [Mozilla](https://www.mozilla.org/) за Gecko, а Raymond Hill и [участникам uBlock Origin](https://github.com/gorhill/uBlock) за блокировщик. Примером для оболочки послужил [GPT-13](https://github.com/JKleissJL/GPT-13).

Код оболочки и производный код Reynard распространяются по [GPL-3.0](LICENSE). Gecko и патчи Firefox распространяются по [MPL 2.0](licenses/LICENSE.firefox) и лицензиям соответствующих компонентов. [Исходники и уведомления компонентов](licenses/README.md).

[Изображение Мегумин из KonoSuba в шапке](https://github.com/rl404/MyAnimeList/blob/v1.3.4/Expander/images/megumin.png) взято из проекта MyAnimeList. Лицензия на код не распространяется на иллюстрацию.

---

<h2 align="center">История звёзд</h2>

<p align="center">
  <a href="https://repostars.dev/?repos=er1nz/AniPad&amp;theme=8-bit">
    <img alt="История звёзд AniPad - RepoStars" width="640" src="https://repostars.dev/api/embed?repo=er1nz/AniPad&amp;theme=8-bit">
  </a>
</p>
