# LegacyTG

Читать на других языках: [English](README.md)

Клиент Telegram для iOS 6.0–12.5.7 на старом железе: интерфейс на
Objective-C и UIKit поверх [TDLib](https://github.com/tdlib/td). Сборка armv7
загружает TDLib во время работы как `libtdjson.dylib`, сборка arm64 линкует её
внутрь.

Тексты берутся из официальных языковых пакетов Telegram, которые скачивает
TDLib; если перевода нет, остаётся английский. Цвета берутся из официальных
файлов тем Telegram (`.tgios-theme`, `.attheme`), светлых и тёмных; Night Blue
встроена.

## Поддерживаемые устройства

Функции включаются по классу устройства, а не по версии iOS. Настройки > Это
устройство объясняют каждую недоступную кнопку.

| Класс | Устройства |
|---|---|
| Vintage | iPhone 3GS/4, iPod touch 4: 256–512 МБ, armv7, iOS ≤ 7 |
| Legacy | iPhone 4S/5/5c, iPod touch 5: armv7, iOS ≤ 10 |
| Modern | iPhone 5s/6/6 Plus, iPod touch 6: первые 64-битные, iOS ≤ 12.5 |
| Full | iPhone 6s и новее: от 2 ГБ |

На iPad приложение ставится и работает в портретной раскладке iPhone.

С версии 1.3 загрузка одна. `LegacyTG.ipa` (41 МБ) несёт приложение
для armv7 и arm64, поэтому один и тот же файл ставится на любое устройство с
iOS 6.0 по 12.5.7. На устройстве с джейлбрейком добавьте в Cydia источник
`https://bla1r1.github.io/LegacyTG` и поставьте LegacyTG оттуда; в пакете та же
сборка. У каждого релиза указан SHA-256 файла.

## Канал и бот

- Канал: [t.me/legacytgclient](https://t.me/legacytgclient) — релизы и новости
- Бот: [@LegacyTGbot](https://t.me/LegacyTGbot)

## Настройка

Зарегистрируйте приложение на https://my.telegram.org → API development tools, затем:

```bash
cp vendor/include/tg_config.h.example vendor/include/tg_config.h
```

и заполните `TG_API_ID` и `TG_API_HASH`. Файл в `.gitignore`.

## Сборка

Нужен Xcode с iOS SDK и

```bash
brew install cmake gperf ccache ldid llvm ninja
```

```bash
git clone --recursive https://github.com/bla1r1/iTgLegacy.git
cd iTgLegacy
scripts/setup.sh
```

`setup.sh` ставит недостающие пакеты Homebrew (ничего установленного не
обновляет), подтягивает TDLib, проверяет файлы из `.gitignore` (ниже), собирает
зависимости через `build_all.sh --deps`, гоняет тесты на хосте и на Apple
Silicon собирает эмулятор iPhone 4 / iOS 6.1.3 в `~/lt-emu` (`--no-emu` —
без него). Эмулятору нужны ещё 17 пакетов Homebrew (зависимости сборки qemu и
libimobiledevice, тоже без обновления установленного), Rust через rustup, если
нет `cargo`, и IPSW iOS 6.1.3 от Apple на 940 МБ. С нуля около часа; повторный
запуск пропускает готовое. Релизные
IPA потом собирает `scripts/build_all.sh`.

`build_all.sh` проходит от пустого `build/` до релизных IPA в
`build/out/` с файлом `SHA256SUMS` (публикуется `LegacyTG.ipa`; IPA под
отдельные архитектуры нужны для проверки одного среза): SDK, OpenSSL, libvpx, FFmpeg, TDLib дважды,
проверка релиза, затем `./build.sh ipa`. Сборка с нуля занимает 30–60 мин; шаг
пропускается, если его результат уже есть. `scripts/build_all.sh --deps`
останавливается после зависимостей.

Готовые `vendor/libs/libcrypto-universal.a`, `libssl-universal.a`,
`WebP.framework` и `third_party/opus/lib/libopus.a` в `.gitignore`, их нужно
взять из прежнего клона.

### Когда зависимости собраны

| Команда | Что делает |
|---|---|
| `./build.sh ipa` | Все три пакета, в `build/out/` |
| `./build.sh ipa-armv7` | 32-битный IPA |
| `./build.sh ipa-arm64` | 64-битный IPA |
| `./build.sh ipa --dev` | Dev-сборка: меню разработчика, тестовые чаты, бенч, URL автоматизации; в релиз не попадает |
| `./build.sh clean` | Удаляет результаты сборки |
| `./build.sh test` | Тесты на хосте и линтеры |
| `scripts/emu.sh test` | armv7 IPA в эмулятор iPhone 4 / iOS 6.1.3: установка, запуск, скриншоты и syslog в `~/lt-emu/out`, строки авторизации и подключения в выводе (~7 мин). Только тир Vintage; устройство не заменяет |
| `scripts/devrun.sh` | Сборка, установка, запуск, лог и скриншот на устройстве по SSH |
| `scripts/check_release.sh` | Падает, если что-то из-под `TG_DEV` попало в релиз, на ключах API из примера, без keychain-entitlements или с открытым хэшем API в срезе |
| `scripts/release.sh` | Версия из `Info.plist` от сборки до публикации: проверки, IPA, прогон в эмуляторе, deb, затем (после вопроса) тег, пуш, GitHub Release с секцией из CHANGELOG, Cydia-репозиторий. `--dry-run` останавливается до публикации. Текст поста для канала: `build/out/telegram-post.txt` |

## Документация

Всё перечислено в [docs/README.md](docs/README.md). Что работает —
[docs/STATUS.md](docs/STATUS.md), что дальше —
[docs/ROADMAP.md](docs/ROADMAP.md).

## Автор и лицензия

- **[bla1r1](https://github.com/bla1r1)** — автор и мейнтейнер
- **GPLv3** — см. [LICENSE](LICENSE)

Иконки из [Material Design Icons](https://pictogrammers.com/library/mdi/) (Apache 2.0) и [Font Awesome Free](https://fontawesome.com) 6.5.1 (CC BY 4.0), хранятся как SVG-пути в `src/Views/Icons/TGIconPaths.m`. Какая иконка из какого набора — в `scripts/icon_picks.txt`; `scripts/gen_icon_paths.py <папка @mdi/js> <папка @fortawesome/fontawesome-free>` пересобирает файл.

Проект начинался с прототипа [@igkuzm](https://github.com/igkuzm) и был переписан с нуля: TDLib вместо `libtg`, новая архитектура UIKit, медиапайплайн, E2EE-звонки.

> Программа предназначена для сохранения старого оборудования и в образовательных целях. Используйте на свой страх и риск.
