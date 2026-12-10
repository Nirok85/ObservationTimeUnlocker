# Выпуск релиза

Порядок для мейнтейнера. Публикация — ручное действие: CI собирает архив, но
релиз на GitHub создаёт человек.

## 1. Поднять версию

Версия живёт в трёх местах, и lint сверяет их между собой:

| Файл | Что менять |
| --- | --- |
| `Mod/ObservationTimeUnlocker/Scripts/main.lua` | `local VERSION = "1.0.0"` |
| `Install-ObservationTimeUnlocker.ps1` | `$ModVersion = "1.0.0"` |
| `CHANGELOG.md` | секция `## [1.0.0] - ГГГГ-ММ-ДД` |

Правила: [SemVer](https://semver.org/lang/ru/). Новая настройка — minor, исправление
поведения — patch, несовместимое изменение конфига или поведения — major.

## 2. Обновить документацию

- `CHANGELOG.md`: что добавлено, изменено, исправлено. Ссылки на сравнение и на
  тег внизу файла.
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
python -m pip install -r tools/requirements.txt
python tests\run_tests.py
```

Должно быть `lint=ok, spec=ok, release=ok` и ноль ошибок. Предупреждения lint
разберите, а не игнорируйте: каждое — либо мусор в тексте, либо пробел в
документации.

## 4. Собрать архив

```powershell
python tools\build_release.py
python tools\build_release.py --check
```

Ожидаемый результат:

```text
dist\ObservationTimeUnlocker-v1.0.0.zip
dist\SHA256SUMS.txt
```

Проверьте глазами: в ZIP лежат `INSTALL.txt` в корне и каталог
`ObservationTimeUnlocker/` с `enabled.txt` и `Scripts/` (четыре файла). Больше в
архиве ничего нет — релиз минимальный. Сборка воспроизводима: повторный запуск из
того же коммита даёт те же байты и тот же SHA-256.

## 5. Коммит и тег

```powershell
git add -A
git commit -m "Release v1.0.0"
git push origin main
git tag -a v1.0.0 -m "ObservationTimeUnlocker v1.0.0"
git push origin v1.0.0
```

Тег пушится после зелёного CI на `main`: CI на теге дополнительно собирает архив
и прикладывает его как артефакт workflow.

## 6. Создать релиз

```powershell
gh release create v1.0.0 `
  dist/ObservationTimeUnlocker-v1.0.0.zip `
  --title "v1.0.0 — без ожидания охотника в Chicken" `
  --notes-file docs/release-notes-v1.0.0.md
```

Заметки к релизу пишутся отдельным файлом: короткая шапка, что изменилось, кому
это нужно, требования, шаги установки и контрольная сумма. Тело не должно
дублировать CHANGELOG целиком — только то, что важно игроку.

В релиз кладётся **один** файл:

- `ObservationTimeUnlocker-v1.0.0.zip` — мод и `INSTALL.txt` с шагами установки.

Установщик (`Install-ObservationTimeUnlocker.ps1`) и `SHA256SUMS.txt` в релиз не
входят: это удобство и проверка, а не необходимое для установки. Установщик лежит
в репозитории, хеш архива пишется в заметках к релизу.

## 7. Проверить опубликованное

```powershell
gh release view v1.0.0 --json assets --jq '.assets[].name'
gh release download v1.0.0 --pattern '*.zip' --dir .\verify
Get-FileHash .\verify\ObservationTimeUnlocker-v1.0.0.zip -Algorithm SHA256
```

Сверьте хеш с тем, что напечатал `tools/build_release.py`, и с заметками к релизу;
распакуйте архив и убедитесь, что внутри только `INSTALL.txt` и каталог
`ObservationTimeUnlocker/` со структурой из [INSTALL.md](INSTALL.md). Затем
откройте страницу релиза в браузере и проверьте разметку заметок.

## 8. Опубликовать в Thunderstore

Отдельный архив для мод-менеджера собирается из `packaging/thunderstore/`:

```powershell
python tools/make_icon.py --check
python tools/build_thunderstore.py
python tools/publish_thunderstore.py --namespace <Team>          # сухой прогон
$env:THUNDERSTORE_TOKEN = '<token>'
python tools/publish_thunderstore.py --namespace <Team> --yes    # загрузка
```

Версия в `packaging/thunderstore/manifest.json` должна совпадать с `main.lua`, а
опубликованную версию перезаписать нельзя — поднимайте номер. Подробности и
разбор ошибок: [THUNDERSTORE.md](THUNDERSTORE.md).

## 9. Если что-то пошло не так

- Плохой архив или опечатка в релизе — исправьте, соберите заново и **перезапишите**
  ассеты того же тега (`gh release upload v1.0.0 ... --clobber`). Тег двигать
  только если релиз ещё не скачивали.
- Сломанное поведение — новый patch-релиз, без переписывания истории.
- Отозвать релиз: `gh release delete v1.0.0 --yes` (тег удаляется отдельно,
  `git push origin :refs/tags/v1.0.0`).

## Чек-лист

- [ ] версия поднята в `main.lua`, установщике и `CHANGELOG.md`;
- [ ] `python tests\run_tests.py` зелёный;
- [ ] новые ключи описаны в `docs/CONFIG.md`;
- [ ] `python tools\build_release.py --check` проходит;
- [ ] коммит и тег запушены;
- [ ] релиз создан с одним ассетом (архив с модом и `INSTALL.txt`);
- [ ] скачанный архив сверен по SHA-256 и распакован;
- [ ] версия в `packaging/thunderstore/manifest.json` совпадает, пакет собран и
      опубликован (`python tests\run_tests.py --only thunderstore`).
