# HP DeskJet Scanner для macOS

[![CI Build](https://github.com/alttux/hp-scan/actions/workflows/ci.yml/badge.svg)](https://github.com/alttux/hp-scan/actions/workflows/ci.yml)
[![Release](https://github.com/alttux/hp-scan/actions/workflows/release.yml/badge.svg)](https://github.com/alttux/hp-scan/actions/workflows/release.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

Нативное приложение на SwiftUI для сканирования на МФУ **HP DeskJet F2400 series** (например, F2480 / F2420 / F2483, USB `03f0:7611`) напрямую по USB — без SANE, HPLIP, сторонних драйверов и поддержки со стороны «Захвата изображений» macOS.

---

## Зачем это приложение?

На современных версиях macOS сканер серии **HP DeskJet F2400** определяется только как принтер: стандартные драйверы Apple и бэкенды SANE не поддерживают его модуль сканирования.

**HP DeskJet Scanner** общается со сканером напрямую по низкоуровневому USB-протоколу **DOT4 (IEEE-1284.4)** и языку команд **HP SCL (Scanner Control Language)** через встроенную библиотеку `libusb`. Все необходимые библиотеки уже упакованы внутрь `.app` — ничего дополнительно устанавливать не нужно.

---

## Возможности

- **Интерфейс Liquid Glass для macOS 26 / 27** — полупрозрачная боковая панель `NavigationSplitView`, плавающие стеклянные панели управления и адаптивная кнопка сканирования (с автоматическим fallback на `Material` для macOS 15).
- **Работа «из коробки»** — не требует SANE, HPLIP, Homebrew или драйверов HP; `libusb` уже встроен в приложение.
- **Быстрый предпросмотр и чистовое сканирование** — выбор разрешения (`75`, `150`, `300`, `600` dpi) и формата листа (`A4`, `Letter`, `10×15 см`, максимум планшета).
- **Обработка изображения в реальном времени**:
  - режимы носителя: **Цветной**, **Оттенки серого**, **Черно-белый / Текст** (бинаризация);
  - кадрирование рамкой, поворот на 90°/180°/270°, отражение по горизонтали;
  - настройка яркости, контрастности, насыщенности, порога текста и резкости.
- **Многостраничные документы** — кнопка **«Сканировать+»** добавляет новые страницы в один общий документ.
- **Экспорт** в **PDF** (многостраничный или одностраничный), **JPEG**, **PNG** и **TIFF** с автосохранением и автооткрытием.

---

## Системные требования

- **macOS 15 / 26 / 27** (собирается под актуальный SDK macOS 27 / Apple Silicon `arm64`)
- Сканер **HP DeskJet F2400 series** (USB VID `0x03F0`, PID `0x7611`), подключенный по USB

---

## Установка (для пользователей)

1. Перейдите в раздел [**Releases**](https://github.com/alttux/hp-scan/releases) и скачайте последний файл:
   - `HP-DeskJet-Scanner-<версия>-macOS-arm64.dmg` (рекомендуется), или
   - `HP-DeskJet-Scanner-<версия>-macOS-arm64.zip`.
2. Откройте `.dmg` и перетащите **HP DeskJet Scanner.app** в папку **Программы (Applications)**.
3. **Первый запуск:** поскольку приложение подписано локальной (ad-hoc) подписью без платного сертификата Apple Developer, macOS может предупредить о проверке разработчика. Чтобы разрешить запуск:
   - Откройте **Системные настройки → Конфиденциальность и безопасность** и нажмите **«Открыть всё равно»**, **или**
   - Выполните в Терминале:
     ```bash
     xattr -cr "/Applications/HP DeskJet Scanner.app"
     ```

---

## Как пользоваться

1. Подключите МФУ HP DeskJet F2400 к Mac по USB и включите его.
2. Положите документ на стекло сканера и запустите **HP DeskJet Scanner**.
3. Убедитесь, что индикатор в левой панели горит зелёным (**DeskJet F2400**).
   > Если другая программа захватила USB-интерфейс (или предыдущий сеанс завис), выключите и включите принтер или переподключите USB-кабель.
4. Нажмите **«Просмотр»** (`⌘P`) для быстрого превью или сразу **«Сканировать»** (`⌘S`).
5. При необходимости настройте кадрирование, поворот, фильтры и цвет.
6. Чтобы добавить ещё страницу в PDF, нажмите **«Сканировать+»**.
7. Нажмите **«Сохранить»** (`⇧⌘S`) для выбора папки и формата файла.

---

## Сборка из исходников

Для локальной сборки понадобятся **Xcode** (с macOS SDK) и **Homebrew** (`libusb`):

```bash
brew install libusb
git clone git@github.com:alttux/hp-scan.git
cd hp-scan
./HPDeskJetScanner/build_app.sh
```

Готовое приложение появится в `HPDeskJetScanner/HP DeskJet Scanner.app`.

Чтобы также собрать дистрибутивы `.dmg` и `.zip` с контрольными суммами `SHA256SUMS.txt`:

```bash
./HPDeskJetScanner/build_app.sh --package --version=1.1.0
```

Артефакты будут сохранены в `HPDeskJetScanner/dist/`.

### CLI-режим проверки сканирования

Для быстрой диагностики без GUI можно запустить бинарник с флагом `--test-scan` — он сделает один скан A4 300 dpi и сохранит `app_test_scan.jpg` и `app_test_scan.pdf` в текущей директории:

```bash
"./HPDeskJetScanner/HP DeskJet Scanner.app/Contents/MacOS/HPDeskJetScanner" --test-scan
```

---

## Автоматическая сборка и релизы (GitHub Actions)

В проекте настроены два workflow на базе раннера **`xcode-27`** (macOS 27 / Xcode 27, Apple Silicon):

- **CI Build** (`.github/workflows/ci.yml`) — запускается при каждом `push` и `pull_request` в ветку `main`, собирает `.app`, `.dmg`, `.zip` и сохраняет их как artifacts.
- **Release** (`.github/workflows/release.yml`) — автоматически собирает и публикует GitHub Release с прикреплёнными `.dmg`, `.zip` и `SHA256SUMS.txt`:
  - при пуше тега вида `v*` (например, `git tag v1.1.0 && git push origin v1.1.0`);
  - либо вручную через вкладку **Actions → Release → Run workflow** с указанием номера версии.

---

## Структура проекта

```text
.
├── .github/workflows/       # CI и автоматические релизы для macOS 27
├── HPDeskJetScanner/        # SwiftPM-проект нативного macOS-приложения
│   ├── Package.swift
│   ├── build_app.sh         # Сборка .app с встраиванием libusb, .dmg и .zip
│   ├── Resources/           # Иконка AppIcon.icns
│   └── Sources/
│       ├── CLibUSB/         # C-обёртка над libusb-1.0
│       └── HPDeskJetScanner/# SwiftUI UI, DOT4/SCL-протокол, фильтры и PDF
├── tests/                   # Прототип на Python (scan.py) и описание протокола
│   └── SCAN_REPORT.md       # Подробный разбор USB DOT4 / HP SCL
├── LICENSE                  # Лицензия MIT
└── README.md
```

---

## Лицензия

Проект распространяется под лицензией [MIT](LICENSE).
