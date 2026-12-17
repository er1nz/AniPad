<p align="center">
  <a href="https://www.pngaaa.com/detail/8409656">
    <img src="https://image.pngaaa.com/656/8409656-middle.png" width="190" alt="Мегумин из KonoSuba">
  </a>
</p>

<h1 align="center">
  <img src="assets/readme-wordmark.svg" width="600" alt="AniPad">
</h1>

<p align="center"><b>AnimeLib · iOS &amp; iPadOS · Gecko</b></p>

<p align="center">
  <a href="https://github.com/er1nz/AniPad/stargazers"><img alt="Stars" src="https://custom-icon-badges.demolab.com/github/stars/er1nz/AniPad?color=c84660&amp;labelColor=782a45&amp;style=for-the-badge&amp;logo=star&amp;label=Stars&amp;logoColor=white"></a>
  <a href="https://github.com/er1nz?tab=followers"><img alt="Follow" src="https://custom-icon-badges.demolab.com/github/followers/er1nz?color=8652b0&amp;labelColor=4b2c68&amp;style=for-the-badge&amp;logo=person-add&amp;label=Follow&amp;logoColor=white"></a>
</p>

<p align="center">
  <a href="https://github.com/er1nz/AniPad/releases/latest"><img alt="Скачать IPA" src="https://img.shields.io/badge/Скачать-IPA-f4a45f?style=for-the-badge&amp;logo=apple&amp;logoColor=white&amp;labelColor=73334b"></a>
</p>

---

AniPad — неофициальная браузерная оболочка [AnimeLib](https://animelib.org/) для iOS и iPadOS на базе Reynard и Gecko. Она открывает оригинальный сайт с компактной панелью навигации. Обновления сайта появляются в приложении автоматически.

AniPad не связан с AnimeLib, Mozilla или Reynard. Каталог, аккаунты и видео обслуживаются сайтом и его видеоплеерами.

## Возможности

- Оригинальные страницы AnimeLib, вход в аккаунт и сохранение сессии.
- Локальные история и закладки.
- Видеоплееры сайта, полноэкранный режим и управление воспроизведением через системный Now Playing для поддерживаемых плееров.
- Установка uBlock Origin через Mozilla Add-ons и доступ к спискам фильтров из меню.

## Установка

Установочный файл доступен в [релизе AniPad 1.0.1](https://github.com/er1nz/AniPad/releases/tag/v1.0.1).

1. Скачайте `AniPad.ipa`.
2. Откройте файл через [TrollStore](https://github.com/opa334/TrollStore).
3. Нажмите **Install**.
4. Запустите AniPad с домашнего экрана.

Установите AniPad 1.0.1 (сборка 10003) поверх 1.0.0 без удаления приложения, чтобы сохранить профиль. Идентификатор пакета остался прежним — `com.er1nz.Anipad`. Если уже установлена сборка со старым идентификатором, TrollStore установит эту версию отдельно. Авторизация и локальные закладки останутся в прежней установке.

## Системные требования и совместимость

Текущая сборка содержит основной процесс, Reynard Helper и Gecko для ARM64. В `MinimumOSVersion` и `LC_BUILD_VERSION` основного процесса указана версия 15.0. Для пересобранного Helper минимальная версия 15.0, для XUL — 13.0. Пакет объявляет семейство устройств iPad. Результаты для iPhone отсутствуют.

| Статус | Конфигурация |
| --- | --- |
| Проверено на устройстве | iPad Pro 11″ (3-е поколение, 2021), Apple M1, iPadOS 15.7, TrollStore, Dopamine Rootless. |
| Возможна установка, работа не проверена | Другие ARM64 iPad с iPadOS 15.x–16.6.1, 16.7 RC (20H18) или 17.0, если для устройства и прошивки доступен TrollStore. |
| Не поддерживается этим способом | Системы ниже 15.0, устройства без ARM64 и прошивки вне диапазона TrollStore, включая 16.7 финальную и 17.0.1 или новее. |
| Не проверено | Запуск без активного jailbreak, телефоны iPhone, работа JIT на других устройствах и версиях системы. |

Диапазон [TrollStore](https://github.com/opa334/TrollStore#supported-versions) описывает возможность установки. Права подписи, работа Helper и системные API могут влиять на запуск и скорость AniPad.

## Сборка из исходников

Сборка проверяется на iPad с rootless-инструментами. Понадобятся установленный [Reynard 0.25.1](https://github.com/minh-ton/reynard-browser/releases/tag/0.25.1), его исходники, Swift 5.9.2 для iOS, SDK iPhoneOS 15.6, clang/LLVM, ldid, zip и unzip. SDK и готовые двоичные файлы в репозиторий не входят.

```sh
git clone https://github.com/minh-ton/reynard-browser.git vendor/reynard-browser
git -C vendor/reynard-browser checkout b23e5bec6bf3e140294009400d06b2bcedaaa1b8

export ANIPAD_TOOLS_ROOT=/путь/к/инструментам/usr
export ANIPAD_SWIFT_ROOT=/путь/к/swift/usr/lib/llvm-16
export ANIPAD_SDK_ROOT=/путь/к/iPhoneOS15.6.sdk
# При необходимости задайте ANIPAD_REYNARD_APP с путём к Reynard.app.
sh scripts/build
```

Команда создаёт `dist/AniPad.ipa` и проверяет ZIP и загрузку GeckoView. `sh scripts/media-test` проверяет обработку системных команд воспроизведения. Команда `sh scripts/status-test` проверяет приём одноразовых сообщений Helper.

## Известные ограничения

- Первый запуск uBlock после установки или обновления списков может занять больше времени. Фильтры и их настройки управляются самим расширением.
- Воспроизведение зависит от доступности сайта, поставщика видео, региона и правил встраивания.
- На iPadOS 15 каждый Helper проверяет у себя флаг `CS_DEBUGGED` и при его наличии передаёт основному приложению одноразовое подтверждение через группу `group.com.er1nz.Anipad.runtime`. Если флаг не подтверждён, Gecko получает статус без JIT. Счётчики в «Диагностике видео» относятся к запускам процессов вкладок. Они не измеряют время работы JIT.

## Благодарности и лицензии

Спасибо Minh Ton ([@minh-ton](https://github.com/minh-ton)) и [всем участникам Reynard](https://github.com/minh-ton/reynard-browser/graphs/contributors), команде [Mozilla](https://www.mozilla.org/) за Gecko, Raymond Hill и [участникам uBlock Origin](https://github.com/gorhill/uBlock). [GPT-13](https://github.com/JKleissJL/GPT-13) служил примером для браузерной оболочки.

Код оболочки и производный код Reynard распространяются по [GPL-3.0](LICENSE). Gecko и патчи Firefox распространяются по [MPL 2.0](licenses/LICENSE.firefox) и лицензиям соответствующих компонентов. [Исходники и уведомления компонентов](licenses/README.md).

Изображение Мегумин (Isekai Quartet / KonoSuba) в шапке: [источник](https://www.pngaaa.com/detail/8409656); права принадлежат соответствующим правообладателям.

---

<h2 align="center">История звёзд</h2>

<p align="center">
  <a href="https://repostars.dev/?repos=er1nz/AniPad&amp;theme=8-bit">
    <img alt="История звёзд AniPad — RepoStars" width="640" src="https://repostars.dev/api/embed?repo=er1nz/AniPad&amp;theme=8-bit">
  </a>
</p>
