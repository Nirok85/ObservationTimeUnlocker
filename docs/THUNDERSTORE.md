# Публикация в Thunderstore

Мод публикуется в сообществе **MECCHA CHAMELEON**:
<https://thunderstore.io/c/meccha-chameleon/>.

## Статус

Пакет **[`goodteam/ObservationTimeUnlocker` 1.0.0](https://thunderstore.io/c/meccha-chameleon/p/goodteam/ObservationTimeUnlocker/)**
опубликован. Страница и скачивание уже работают; в общем списке сообщества пакет
появится после проверки модератором (`review_status: unreviewed`).

## Что уже готово в репозитории

| Файл | Назначение |
| --- | --- |
| `packaging/thunderstore/manifest.json` | имя, версия, описание, зависимости |
| `packaging/thunderstore/README.md` | текст страницы пакета |
| `packaging/thunderstore/icon.png` | иконка 256×256 (генерируется `tools/make_icon.py`) |
| `tools/build_thunderstore.py` | сборка и проверка архива |
| `tools/publish_thunderstore.py` | загрузка через API |

В архив попадает только необходимое: три файла, которые требует Thunderstore, и
папка мода. Ни changelog, ни локальной документации, ни контрольных сумм внутри
нет — игроку они не нужны, а вкладка Changelog на странице просто останется пустой.
Сборщик и lint падают, если в `packaging/thunderstore/` появится лишний файл.

Thunderstore требует иконку ровно 256×256, манифест по формату v1 и версию в
SemVer. Всё это проверяется сборщиком и `tools/lint_lua.py`.

## Что нужно один раз

1. **Аккаунт Thunderstore** — вход через Discord/Steam/OVerwolf.
2. **Команда (team) в Thunderstore** — она же namespace пакета. На странице будет
   `<Team>-ObservationTimeUnlocker`. Создаётся в настройках профиля; имя должно
   совпадать с тем, что вы передаёте в `--namespace`.
3. **Service account token** — <https://thunderstore.io/settings/tokens/>.
   Токен показывается один раз, храните его как пароль.

Токен попадает в окружение, а не в командную строку: иначе он останется в истории
PowerShell и будет виден в списке процессов.

```powershell
[Environment]::SetEnvironmentVariable('THUNDERSTORE_TOKEN', '<token>', 'User')
```

**Важно: `$env:THUNDERSTORE_TOKEN` может быть пустым, и это нормально.** Переменные
окружения наследуются от родительского процесса, а не перечитываются из реестра. Если
харнесс/терминал запущен процессом, который стартовал до записи переменной, все дочерние
процессы видят пустой `$env:THUNDERSTORE_TOKEN`, хотя сама переменная настроена. Замер на
этой машине:

| Контекст | `$env:` | реестр `User` | работает |
| --- | --- | --- | --- |
| Агент в долгоживущем харнессе | пусто | 40 символов | да, через реестр |
| Свежий блок окружения (задача планировщика; то же после перезагрузки) | 40 символов | 40 символов | да |

Поэтому токен надо брать через общий резолвер, а не читать `$env:` напрямую.

### Общие резолвер и публикатор (любой чат, любой проект)

| Путь | Назначение |
| --- | --- |
| `%USERPROFILE%\.thunderstore\Get-ThunderstoreToken.ps1` | порядок: `-Token` → процесс → реестр `User` → реестр `Machine` → `-TokenFile` |
| `%USERPROFILE%\.thunderstore\Publish-ThunderstorePackage.ps1` | универсальная проверка пакета и публикация в любое сообщество |
| `%USERPROFILE%\.local\bin\ts-publish.cmd` | shim в PATH: `ts-publish -Package <zip> -Namespace <team>` |
| `%USERPROFILE%\.local\bin\ts-token.cmd` | показывает, откуда взят токен (сам токен не печатает) |
| `%USERPROFILE%\.thunderstore\README.md` | полное описание: порядок поиска, особенности API, ротация, безопасность |

```powershell
. "$env:USERPROFILE\.thunderstore\Get-ThunderstoreToken.ps1"
if (-not $ThunderstoreToken) { throw 'токен Thunderstore не настроен' }
```

Если токен не хочется держать в окружении, положите его в файл вне репозитория и
передайте путь — скрипт прочитает его один раз и не напечатает:

```powershell
python tools/publish_thunderstore.py --namespace <Team> --token-file 'C:\private\ts-token.txt' --yes
```

## Почему мод лежит в папке `mod/`

Правила установки Thunderstore для этого сообщества описывают маршрут
`shimloader/mod`: каталог `mod/` из архива копируется в
`shimloader/mod/<namespace>-ObservationTimeUnlocker/` — это и есть одна дочерняя
папка каталога, который `unreal-shimloader` получает через `--mod-dir`. Поэтому
архив содержит ровно одну такую папку:

```text
manifest.json
README.md
icon.png
mod/
  enabled.txt
  Scripts/main.lua
  Scripts/otu_session.lua
  Scripts/config.lua
  Scripts/config_defaults.lua
```

Если положить папку мода в корень архива (`ObservationTimeUnlocker/...`), правило
установки «сплющит» файлы: `Scripts/` пропадёт, и загрузчик не найдёт `main.lua`.
Так же устроен, например, пакет `Reagent-Chromium` в этом сообществе. Зависимость
`Thunderstore-MecchaChameleon_UE4SS-1.0.0` подтягивает сам загрузчик: пользователю
не нужно ставить UE4SS вручную.

## Сборка и проверка

```powershell
python -m pip install -r tools/requirements.txt   # Pillow нужен для иконки
python tools/make_icon.py --check                 # иконка совпадает с генератором
python tools/build_thunderstore.py                # dist/thunderstore/ObservationTimeUnlocker-1.0.0.zip
python tools/build_thunderstore.py --check        # архив совпадает с исходниками
python tests/run_tests.py --only thunderstore     # сборка + раскладка + воспроизводимость
```

Архив детерминированный: одинаковые исходники дают одинаковый SHA-256.

## Публикация

Сначала «сухой прогон» — он ничего не отправляет, но проверяет пакет и ищет уже
опубликованную версию:

```powershell
python tools/publish_thunderstore.py --namespace <Team>
```

Затем загрузка:

```powershell
python tools/publish_thunderstore.py --namespace <Team> --yes
```

Скрипт отправляет один `multipart/form-data` запрос на
`https://thunderstore.io/api/experimental/submission/upload/` с полями `metadata`
(JSON: `author_name`, `communities`, `community_categories`, `has_nsfw_content`) и
`file` (сам ZIP), авторизуясь заголовком `Authorization: Bearer <token>`. Токен не
печатается и не попадает в аргументы.

Почему не «usermedia»-флоу из нескольких шагов: он выдаёт presigned-ссылки на
DigitalOcean Spaces, а Spaces недоступен из некоторых сетей (соединение
сбрасывается/истекает по таймауту) — публикация тогда невозможна. One-shot
эндпоинт загружает файл через сам thunderstore.io и работает всегда.

Альтернативы, если не хочется запускать скрипт:

- веб-форма загрузки на странице сообщества (нужен тот же ZIP);
- официальный CLI: `dotnet tool install -g tcli`, затем
  `tcli publish --file dist/thunderstore/ObservationTimeUnlocker-1.0.0.zip`
  из каталога с `thunderstore.toml` (если он есть в проекте).

## Проверка после публикации

1. Страница пакета открывается:
   `https://thunderstore.io/c/meccha-chameleon/p/<Team>/ObservationTimeUnlocker/`.
2. В блоке зависимостей виден `MecchaChameleon_UE4SS`.
3. Кнопка установки через mod manager работает; после установки в игре в
   `UE4SS.log` появляется `[ObservationTimeUnlocker] v1.0.0 loaded`.
4. Иконка, README и Changelog отображаются корректно.

## Обновление версии

Thunderstore **не позволяет перезаписать** опубликованную версию, поэтому:

1. Поднимите версию в `Mod/ObservationTimeUnlocker/Scripts/main.lua`,
   `Install-ObservationTimeUnlocker.ps1`, `CHANGELOG.md`,
   `packaging/thunderstore/manifest.json`, `packaging/INSTALL.txt` и в README
   (RU/EN/ZH).
2. Прогоните `python tests/run_tests.py` — он проверяет совпадение версий.
3. Соберите архив и опубликуйте новую версию тем же скриптом.

Lint сверяет версию манифеста с `main.lua`, поэтому рассинхрон не пройдёт CI.

## Правила сообщества

- Пакет должен работать: мод без загрузчика в зависимостях сообщество считает
  сломанным.
- Никакого NSFW-контента и чужих файлов; файлы игры не распространяются.
- Описание — до 250 символов, без обещаний, которых мод не выполняет.
- Удаление версии и депрекация пакета — через страницу пакета; версия, которую
  кто-то скачал, не восстанавливается.

## Если что-то не так

| Ошибка | Причина |
| --- | --- |
| `HTTP 400` с текстом про manifest | не совпало имя/версия/зависимость; сборщик проверяет то же самое локально |
| `HTTP 401` / `403` | токен неверный, истёк или у команды нет прав в сообществе |
| «version already exists» | версия уже опубликована — поднимите номер |
| «icon must be 256x256» | иконку пересоберите через `python tools/make_icon.py` |
| Пакет есть, но мод не грузится | проверьте зависимость на `MecchaChameleon_UE4SS` и раскладку: в корне архива должна быть папка `mod/` с `Scripts/main.lua` |
