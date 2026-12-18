<p align="center">
  <img src="assets/megumin.png" width="190" alt="Мегумин из KonoSuba">
</p>

---

<h1 align="center">
  <img src="assets/readme-wordmark.svg" width="600" alt="AniPad">
</h1>

<p align="center"><b>AnimeLib · iPadOS · Gecko</b></p>

<p align="center">
  <a href="https://github.com/er1nz/AniPad/stargazers"><img alt="Stars" src="https://custom-icon-badges.demolab.com/github/stars/er1nz/AniPad?color=c84660&amp;labelColor=782a45&amp;style=for-the-badge&amp;logo=star&amp;label=Stars&amp;logoColor=white"></a>
  <a href="https://github.com/er1nz?tab=followers"><img alt="Follow" src="https://custom-icon-badges.demolab.com/github/followers/er1nz?color=8652b0&amp;labelColor=4b2c68&amp;style=for-the-badge&amp;logo=person-add&amp;label=Follow&amp;logoColor=white"></a>
</p>

<p align="center">
  <a href="https://github.com/er1nz/AniPad/releases/latest"><img alt="Скачать IPA" src="https://img.shields.io/badge/Скачать-IPA-f4a45f?style=for-the-badge&amp;logo=apple&amp;logoColor=white&amp;labelColor=73334b"></a>
</p>

<p align="center">
  <a href="https://github.com/er1nz/AniPad/releases/download/v1.1.0/AniPad-Promo.mp4"><img src="assets/anipad-promo.jpg" width="640" alt="Смотреть ролик AniPad"></a><br>
  <a href="https://github.com/er1nz/AniPad/releases/download/v1.1.0/AniPad-Promo.mp4">Смотреть ролик AniPad</a>
</p>

---

AniPad открывает [AnimeLib](https://animelib.org/ru) на iPad в браузере на базе Reynard и Gecko. Каталог, плеер и ваш аккаунт остаются на сайте.

## 1.1.0 · Connectivity

Если сайт не открывается, зайдите в **«…» → Диагностика соединения** и нажмите **Проверить подключение**. AniPad покажет, удалось ли определить адрес сайта, какие зеркала отвечают и сколько времени заняла проверка. Отчёт можно скопировать. В него не попадают cookies, адрес вашего DoH-сервера и параметры открытой страницы.

[Что ещё изменилось в версии 1.1.0](docs/changes-1.1.0.md)

## Установка на iPad

Сборка 10100 рассчитана на iPad с ARM64 и iPadOS 15.0 или новее. Для установки нужен [TrollStore](https://github.com/opa334/TrollStore#supported-versions). Проверьте, поддерживает ли он вашу версию iPadOS.

1. Скачайте [AniPad.ipa](https://github.com/er1nz/AniPad/releases/download/v1.1.0/AniPad.ipa).
2. Откройте файл в TrollStore и нажмите **Install**.
3. Запустите AniPad с домашнего экрана.

**При обновлении оставьте старую версию установленной.** Установите новую поверх неё, чтобы сохранить профиль, закладки и историю. Если у старой сборки другой идентификатор пакета, TrollStore установит вторую копию. Идентификатор этой сборки - `com.er1nz.Anipad`.

Предыдущую версию проверяли на iPad Pro 11″ (2021, M1) с iPadOS 15.7, TrollStore и активным Dopamine rootless. Сборка 10100 прошла автоматические проверки. Запуск на физическом iPad пока не подтверждён.

## Как настроить подключение

В меню **«…»** откройте раздел **Подключение**.

- **DNS-over-HTTPS.** По умолчанию Gecko использует системный DNS. Чтобы включить DoH, выберите провайдера и режим. Если сервер недоступен, автоматический режим разрешает вернуться к системному DNS. В строгом режиме сайт в этом случае может не открыться.
- **Зеркала AnimeLib.** Нажмите **Проверить** и выберите доступный адрес. Можно включить автоподбор на случай сетевой ошибки. При смене домена может понадобиться повторный вход. Если идёт видео, сначала поставьте его на паузу.

## Обновления

В **«…» → Обновления** можно проверить стабильные релизы вручную или включить проверку при запуске раз в сутки. AniPad сверяет SHA-256 скачанного файла с данными релиза. Затем вы выбираете, открыть IPA в TrollStore или сохранить её в «Файлы».

## Меню «…»

Вверху меню можно вернуться на главную или добавить открытую страницу в закладки. AniPad хранит на устройстве до 500 закладок и 100 последних страниц истории.

В **Хранилище** можно очистить кэш и оставить данные входа, закладки и историю. Удаление cookies и данных сайтов - отдельное действие с подтверждением.

Чтобы установить блокировщик, выберите **uBlock Origin → Установить из Mozilla Add-ons** и проверьте запрашиваемые разрешения. После установки в том же меню можно отключить расширение или открыть «Списки фильтров». При первом запуске и после обновления списков фильтры могут загрузиться с задержкой.

## Просмотр видео

Видео открывается в плеере сайта. Доступность записи зависит от региона, видеосервиса и того, разрешает ли он встраивать плеер. Можно развернуть видео на весь экран. Если плеер поддерживает Now Playing, воспроизведением можно управлять и из Пункта управления iPad.

В разделе «Диагностика видео» видны состояние плеера, позиция в секундах и версия Gecko. Счётчики показывают, сколько раз процессы вкладок запускались с подтверждённым флагом `CS_DEBUGGED` и сколько раз подтверждения не было. По этим числам нельзя узнать, как долго работал JIT.

## Сборка из исходников

Версия 1.1.0 собрана на macOS с Xcode 16.4 (16F6) и SDK iPhoneOS 18.5. Команды для сборки из корня проекта в этой среде приведены ниже.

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

Основное приложение и Reynard Helper собраны для ARM64 с минимальной версией системы 15.0. У основного приложения она указана в `MinimumOSVersion` и `LC_BUILD_VERSION`. Для GeckoView и XUL минимум - 13.0.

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
