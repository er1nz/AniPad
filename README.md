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

---

AniPad - неофициальная оболочка для [AnimeLib](https://animelib.org/ru) на iPad. Приложение открывает сам сайт в браузере на базе Reynard и Gecko. Если на AnimeLib меняется каталог или интерфейс, вы увидите изменения без обновления IPA.

## На каких устройствах работает AniPad

AniPad проверяли на **iPad Pro 11″ (2021, M1) с iPadOS 15.7**, TrollStore и активным джейлбрейком Dopamine (rootless). Запуск без джейлбрейка и работу на iPhone не проверяли. Сборка рассчитана на iPad.

На других iPad с ARM64 установка через [TrollStore](https://github.com/opa334/TrollStore#supported-versions) возможна на iPadOS 15.x–16.6.1, 16.7 RC (20H18) и 17.0. Финальная 16.7 и версии начиная с 17.0.1 для этого способа не подходят. Даже если IPA установится, запуск Gecko и работа JIT на других конфигурациях не гарантированы.

## Установка и обновление

1. Скачайте `AniPad.ipa` со [страницы версии 1.0.1](https://github.com/er1nz/AniPad/releases/tag/v1.0.1).
2. Откройте файл в TrollStore и нажмите **Install**.
3. Запустите AniPad с домашнего экрана.

Если у вас версия 1.0.0, **не удаляйте её перед обновлением**. Установите 1.0.1 (сборка 10003) поверх неё, чтобы сохранить профиль. У обеих версий один идентификатор пакета - `com.er1nz.Anipad`.

Если у старой сборки другой идентификатор, TrollStore установит вторую копию AniPad. Закладки и данные входа останутся в старой копии.

## Меню «…»

В меню можно вернуться на главную, добавить открытую страницу в закладки или очистить историю. AniPad хранит на устройстве до 500 закладок и 100 последних страниц истории.

Чтобы установить блокировщик, выберите **uBlock Origin → Установить из Mozilla Add-ons** и проверьте запрашиваемые разрешения. После установки в том же меню можно отключить расширение или открыть «Списки фильтров». При первом запуске и после обновления списков фильтры могут загрузиться с задержкой.

## Просмотр видео

Видео открывается в плеере сайта. Доступность записи зависит от региона, видеосервиса и того, разрешает ли он встраивать плеер. Можно развернуть видео на весь экран. Если плеер поддерживает Now Playing, воспроизведением можно управлять и из Пункта управления iPad.

В разделе «Диагностика видео» видны состояние плеера, позиция в секундах и версия Gecko. Счётчики показывают, сколько раз процессы вкладок запускались с подтверждённым флагом `CS_DEBUGGED` и сколько раз подтверждения не было. По этим числам нельзя узнать, как долго работал JIT.

## Сборка из исходников

Для сборки на iPad с rootless-джейлбрейком установите [Reynard 0.25.1](https://github.com/minh-ton/reynard-browser/releases/tag/0.25.1). Понадобятся Swift 5.9.2 для iOS, SDK iPhoneOS 15.6, clang/LLVM, ldid, zip и unzip. SDK и готовых бинарных файлов в репозитории нет.

Выполните команды из корня AniPad, подставив свои пути к инструментам и SDK.

```sh
git clone https://github.com/minh-ton/reynard-browser.git vendor/reynard-browser
git -C vendor/reynard-browser checkout b23e5bec6bf3e140294009400d06b2bcedaaa1b8

export ANIPAD_TOOLS_ROOT=/путь/к/инструментам/usr
export ANIPAD_SWIFT_ROOT=/путь/к/swift/usr/lib/llvm-16
export ANIPAD_SDK_ROOT=/путь/к/iPhoneOS15.6.sdk
# При необходимости задайте ANIPAD_REYNARD_APP с путём к Reynard.app.
sh scripts/build
```

Скрипт создаёт `dist/AniPad.ipa`, распаковывает его и сверяет исполняемые файлы AniPad и XUL с исходной сборкой. Затем он создаёт сессию GeckoView и запрашивает версию движка.

Дополнительные проверки можно запустить отдельно.

- `sh scripts/media-test` проверяет обработку системных команд плеера.
- `sh scripts/status-test` проверяет приём одноразовых сообщений от Helper.

<details>
<summary>Версии системы для компонентов и проверка JIT</summary>

Основное приложение и Reynard Helper собраны для ARM64 с минимальной версией системы 15.0. У основного приложения она указана в `MinimumOSVersion` и `LC_BUILD_VERSION`. Для XUL минимум - 13.0.

На iPadOS 15 каждый процесс Helper проверяет у себя флаг `CS_DEBUGGED`. Если флаг установлен, Helper один раз отправляет подтверждение через группу `group.com.er1nz.Anipad.runtime`. Без подтверждения Gecko получает статус «без JIT».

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
