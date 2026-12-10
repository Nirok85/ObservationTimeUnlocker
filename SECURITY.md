# Security Policy

## Scope

Этот репозиторий содержит Lua-скрипт и документацию. Бинарников здесь нет: ни
`UE4SS.dll`, ни загрузчика `dwmapi.dll`, ни файлов игры. Всё, что делает мод,
видно в [`Mod/ObservationTimeUnlocker/Scripts/`](Mod/ObservationTimeUnlocker/Scripts).

Собственный код проекта:

- `Mod/ObservationTimeUnlocker/Scripts/main.lua`
- `Mod/ObservationTimeUnlocker/Scripts/otu_session.lua`
- `Mod/ObservationTimeUnlocker/Scripts/config_defaults.lua`
- `Mod/ObservationTimeUnlocker/Scripts/config.lua`
- `Install-ObservationTimeUnlocker.ps1`
- `tools/` и `tests/`

## Проверенные версии

| Компонент | Версия |
| --- | --- |
| Игра | MECCHA CHAMELEON, Steam AppID `4704690`, UE 5.6 |
| Загрузчик | UE4SS 4.0.0, коммит `30afe5ff` (`FileVersion 4.0.0.0`) |

Мод использует только стабильные Lua-API UE4SS (`RegisterHook`,
`StaticFindObject`, `RegisterInitGameStatePostHook`, `RegisterLoadMapPostHook`,
`ExecuteInGameThread`), поэтому другие сборки загрузчика, скорее всего, тоже
подойдут, но проверены не были. Другая версия игры требует повторной сверки имён
Blueprint-свойств: после патча они могут измениться, и тогда мод просто
перестанет срабатывать (см. [docs/LIMITATIONS.md](docs/LIMITATIONS.md)).

## Что мод намеренно не делает

- Не трогает публичные лобби и сессии с меткой «без модов» (`SearchTag_37`).
- Не работает на клиенте: таймеры серверные, запись на клиенте бессмысленна.
- Не подменяет файлы игры, не читает память процессов, не ходит в сеть.
- Не пишет ничего за пределами своей папки, кроме одной строки в `mods.txt`
  (это делает установщик, с резервной копией).

## Reporting

Нашли эксплойт, конфликт или падение — откройте
[issue](https://github.com/Nirok85/ObservationTimeUnlocker/issues) и укажите:

- версию игры и UE4SS;
- вашу роль в лобби (хост/клиент), режим и приватность сессии;
- шаги воспроизведения, ожидаемое и фактическое поведение;
- строки из `UE4SS.log` с префиксом `[ObservationTimeUnlocker]`.

Не прикладывайте целиком дампы памяти, сейвы, коды комнат и токены: в них может
быть личная информация.

## Политика артефактов

- В релиз попадает один архив: папка `ObservationTimeUnlocker/` с Lua-файлами и
  `INSTALL.txt` с шагами установки. Ничего исполняемого, кроме Lua-скриптов, там нет.
- SHA-256 архива указан в заметках к релизу, а локальная сборка пишет
  `dist/SHA256SUMS.txt` с хешами архива и каждого файла.
- Сборка воспроизводима: повторный `python tools/build_release.py` из того же
  коммита даёт побайтово тот же архив.
