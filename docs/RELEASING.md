# Выпуск релиза

Порядок для мейнтейнера. Публикация — ручное действие: CI собирает архив, но
релиз на GitHub создаёт человек. Версию в этом репозитории определяет
`local VERSION` в `Mod/ObservationTimeUnlocker/Scripts/main.lua`; из неё же
считаются имя ZIP, папка в `dist/` и файл заметок к релизу.

## 1. Поднять версию

Версия живёт в нескольких местах, и lint сверяет их между собой:

| Файл | Что менять |
| --- | --- |
| `Mod/ObservationTimeUnlocker/Scripts/main.lua` | `local VERSION = "1.0.1"` (источник истины) |
| `packaging/thunderstore/manifest.json` | `"version_number": "1.0.1"` |
| `CHANGELOG.md` | секция `## [1.0.1] - ГГГГ-ММ-ДД` |
| `packaging/INSTALL.txt` | `ObservationTimeUnlocker v1.0.1` и `[ObservationTimeUnlocker] v1.0.1 loaded` |
| `README.md`, `README.en.md`, `README.zh-CN.md` | упоминание `v1.0.1` |
| `Install-ObservationTimeUnlocker.ps1` | `$ModVersion = "1.0.1"` |

Правила: [SemVer](https://semver.org/lang/ru/). Новая настройка — minor,
исправление поведения — patch, несовместимое изменение конфига или поведения —
major.

## 2. Обновить документацию

- `CHANGELOG.md`: что добавлено, изменено, исправлено. Ссылки на сравнение и на
  тег внизу файла.
- `docs/release-notes-v<версия>.md` — отдельный короткий файл для страницы
  GitHub-релиза (шапка, что изменилось, установка, контрольная сумма). Старые
  файлы заметок не переписываются: они относятся к уже вышедшим тегам.
- Если появился ключ конфига — `docs/CONFIG.md` (обязательно: lint проверяет, что
  каждый ключ из `config_defaults.lua` там описан) и таблица в `README.md` /
  `README.en.md`.
- Если изменилось поведение — `docs/HOW-IT-WORKS.md` и `docs/LIMITATIONS.md`.
- Если правится документация для игрока — обновите **все** языковые версии
  (`README.md` / `README.en.md` / `README.zh-CN.md`, `docs/INSTALL*`,
  `docs/CONFIG*`, `docs/LIMITATIONS*`). Lint проверяет, что версии на месте,
  переключатели языка взаимны, а ключи конфига описаны в каждом `CONFIG`.
- Число автотестов в `README.md`, `README.en.md` и `docs/TESTING.md`, если оно
  изменилось.

## 3. Прогнать шлюз

```powershell
python -m pip install -r tools/requirements.txt   # lupa с модулем lua54
python tests\run_tests.py
```

`tools/requirements.txt` ставит только `lupa`: шлюзу нужен её модуль `lua54`
(Lua 5.4 — та же версия, что встроена в UE4SS 4.0.0). Pillow для шлюза не нужен:
`make_icon.py --check` работает на стандартной библиотеке и только сверяет
закоммиченную иконку; Pillow нужен лишь для её перерисовки вручную.

В шлюзе семь этапов: `lint`, `icon`, `spec`, `release`, `thunderstore`,
`installer` (дымовой тест `tests/test_installer.py` на одноразовой папке;
отсутствующий тест — это FAIL, а не пропуск) и `publish` (офлайн-самопроверка
публикатора, без сети). Ожидаемый итог — строка вида
`lint=ok, icon=ok, spec=ok, release=ok, thunderstore=ok, installer=ok, publish=ok`
и ноль ошибок lint. Отдельный этап: `python tests\run_tests.py --only spec`.
Предупреждения lint разберите, а не игнорируйте: каждое — либо мусор в тексте,
либо пробел в документации.

## 4. Собрать архив и синхронизировать заметки

```powershell
python tools\build_release.py
python tools\build_release.py --sync-notes
python tools\build_release.py --check
```

Ожидаемый результат:

```text
dist\ObservationTimeUnlocker-v1.0.1.zip
dist\SHA256SUMS.txt
```

`--sync-notes` записывает SHA-256 собранного архива в
`docs/release-notes-v<версия>.md` (в файле должна быть ровно одна строка
`<sha256>  ObservationTimeUnlocker-v1.0.1.zip`; остальное — текст). `--check`
сверяет архив с исходниками, **каждую** строку `SHA256SUMS.txt` с байтами
архива и хеш в заметках; после правок исходников `--sync-notes` нужно
повторить, иначе `--check` упадёт.

Проверьте раскладку: в ZIP лежат `INSTALL.txt`, `LICENSE` (полный текст MIT) и
каталог `ObservationTimeUnlocker/Scripts/` с тремя файлами
(`main.lua`, `otu_session.lua`, `config_defaults.lua`). Больше в архиве ничего
нет: **без `enabled.txt`**, без `Scripts/config.lua` и без установщика.
`enabled.txt` не кладётся намеренно: UE4SS 4.0.0 запускает любую папку мода с
этим маркером даже при `ObservationTimeUnlocker : 0` в `mods.txt`. В
Thunderstore-пакете маркер остаётся — там его требует установка через
мод-менеджер. `SHA256SUMS.txt` остаётся в `dist/`, но к релизу не
прикладывается. Сборка воспроизводима: повторный запуск из того же коммита даёт
те же байты и тот же SHA-256.

## 5. Коммит и тег

```powershell
git add -A
git commit -m "Release v1.0.1"
git push origin main
git tag -a v1.0.1 -m "ObservationTimeUnlocker v1.0.1"
git push origin v1.0.1
```

Тег пушится после зелёного CI на `main`. Для тегов CI дополнительно:

- сверяет тег с версией в `main.lua`
  (`python tools/build_release.py --check-tag v1.0.1`) и падает на расхождении;
- собирает архив (`python tools/build_release.py`) и прикладывает его как
  артефакт workflow.

## 6. Создать релиз

```powershell
gh release create v1.0.1 `
  dist/ObservationTimeUnlocker-v1.0.1.zip `
  --title "v1.0.1 — стабильное определение сессии и безопасное обновление" `
  --notes-file docs/release-notes-v1.0.1.md
```

В релиз кладётся **один** файл:

- `ObservationTimeUnlocker-v1.0.1.zip` — мод, `INSTALL.txt` и `LICENSE`.

Установщик (`Install-ObservationTimeUnlocker.ps1`) и `SHA256SUMS.txt` в релиз не
входят: это удобство и проверка, а не необходимое для установки. Установщик
лежит **только в репозитории** (в чекауте тега `v1.0.1`), а хеш архива пишется
в заметках к релизу. В `README`/`docs/INSTALL*` так и написано — не обещайте
установщик внутри ZIP.

## 7. Проверить опубликованное

```powershell
gh release view v1.0.1 --json assets --jq '.assets[].name'
gh release download v1.0.1 --pattern '*.zip' --dir .\verify
Get-FileHash .\verify\ObservationTimeUnlocker-v1.0.1.zip -Algorithm SHA256
python tools\build_release.py --check
```

Сверьте хеш с тем, что напечатал `python tools/build_release.py --sync-notes`,
и с заметками к релизу; распакуйте архив и убедитесь, что внутри только
`INSTALL.txt`, `LICENSE` и каталог `ObservationTimeUnlocker/Scripts/` (см.
[INSTALL.md](INSTALL.md)). Затем откройте страницу релиза в браузере и
проверьте разметку заметок.

## 8. Опубликовать в Thunderstore

Отдельный архив для мод-менеджера собирается из `packaging/thunderstore/`:

```powershell
python tools/make_icon.py --check
python tools/build_thunderstore.py
python tools/build_thunderstore.py --check
python tools/publish_thunderstore.py --namespace <Team> --self-test  # офлайн
python tools/publish_thunderstore.py --namespace <Team>              # сухой прогон
python tools/publish_thunderstore.py --namespace <Team> --yes         # загрузка
```

Сухой прогон печатает готовую команду с `--yes` из тех же действующих
параметров (`--community`, `--file`, источник токена, `--category`) — копировать
её безопасно, цель и архив не поменяются. Дубликат версии проверяется по
авторитетному lookup-эндпоинту Thunderstore; при сетевой ошибке или непонятном
ответе результат помечается `unknown`, а не «первая загрузка». Категория `mods`
подставляется только для сообщества по умолчанию; для другого `--community`
укажите `--category` явно. Сообщения `unknown` при `--yes` не блокируют
загрузку — сервер сам отклонит существующую версию.

Версия в `packaging/thunderstore/manifest.json` должна совпадать с `main.lua`, а
опубликованную версию перезаписать нельзя — поднимайте номер. Подробности и
разбор ошибок: [THUNDERSTORE.md](THUNDERSTORE.md).

## 9. Если что-то пошло не так

- Плохой архив или опечатка в релизе — исправьте, соберите заново и **перезапишите**
  ассеты того же тега (`gh release upload v1.0.1 ... --clobber`). Тег двигать
  только если релиз ещё не скачивали.
- Сломанное поведение — новый patch-релиз, без переписывания истории.
- Отозвать релиз: `gh release delete v1.0.1 --yes` (тег удаляется отдельно,
  `git push origin :refs/tags/v1.0.1`).

## Чек-лист

- [ ] версия поднята в `main.lua`, `packaging/thunderstore/manifest.json`,
      `CHANGELOG.md`, `packaging/INSTALL.txt`, README (RU/EN/ZH) и установщике;
- [ ] заметки `docs/release-notes-v<версия>.md` написаны, хеш синхронизирован
      (`--sync-notes`);
- [ ] `python tests\run_tests.py` зелёный (все семь этапов);
- [ ] новые ключи описаны в `docs/CONFIG.md`;
- [ ] `python tools\build_release.py --check` проходит;
- [ ] коммит и тег запушены; CI на теге сверил тег и собрал артефакт;
- [ ] релиз создан с одним ассетом (архив с модом, `INSTALL.txt` и `LICENSE`);
- [ ] скачанный архив сверен по SHA-256 и распакован;
- [ ] версия в `packaging/thunderstore/manifest.json` совпадает, пакет собран и
      опубликован (`python tests\run_tests.py --only thunderstore`).
