# Установка

**Языки:** **Русский** · [English](INSTALL.en.md) · [中文](INSTALL.zh-CN.md)

## Что должно быть готово

| Компонент | Проверка |
| --- | --- |
| Игра MECCHA CHAMELEON | папка `<Steam>\steamapps\common\MECCHA CHAMELEON` |
| UE4SS 4.0.0 | `<Игра>\Chameleon\Binaries\Win64\ue4ss\UE4SS.dll` |
| Прокси-загрузчик UE4SS | один из `dwmapi.dll`, `winmm.dll`, `xinput1_3.dll` рядом с `PenguinHotel-Win64-Shipping.exe` |

Если `UE4SS.dll` нет, мод ставить бессмысленно: он не загрузится. Установка UE4SS
в этот репозиторий не входит.

Точный путь к папке модов:

```text
<Игра>\Chameleon\Binaries\Win64\ue4ss\Mods\
```

В UE4SS 4.x папка `Mods` лежит **внутри** `ue4ss`, а не рядом с `UE4SS.dll`.
Если у вас `Win64\Mods`, это другая раскладка — мод нужно положить туда, где
реально лежит `mods.txt`.

В релизном архиве лежит `INSTALL.txt` с короткой версией этих шагов: его можно
открыть, не заходя в репозиторий.

## Способ 1: установщик

Скачайте релиз, распакуйте архив целиком, откройте PowerShell в папке с
`Install-ObservationTimeUnlocker.ps1`:

```powershell
# автопоиск игры
.\Install-ObservationTimeUnlocker.ps1

# если копий игры несколько или автопоиск не сработал
.\Install-ObservationTimeUnlocker.ps1 -GameDir 'D:\SteamLibrary\steamapps\common\MECCHA CHAMELEON'
```

Что делает установщик:

1. Находит библиотеки Steam через реестр и `steamapps\libraryfolders.vdf`.
2. Выбирает копию игры, у которой уже стоит UE4SS (и предупреждает, если копий
   несколько).
3. Проверяет, что игра не запущена: загруженные файлы не перезаписать.
4. Проверяет `UE4SS.dll` и прокси-загрузчик, предупреждает о несовпадении версии.
5. Копирует `Mod\ObservationTimeUnlocker` (из клона) или `ObservationTimeUnlocker`
   (из архива) в `Mods\`.
6. Делает резервную копию `mods.txt` в `mods.txt.ObservationTimeUnlocker.bak` и
   добавляет строку `ObservationTimeUnlocker : 1`.

Если политика PowerShell блокирует запуск скрипта:

```powershell
powershell -ExecutionPolicy Bypass -File .\Install-ObservationTimeUnlocker.ps1
```

## Способ 2: руками

1. Закройте игру.
2. Распакуйте папку `ObservationTimeUnlocker` из архива в
   `<Игра>\Chameleon\Binaries\Win64\ue4ss\Mods\`.
3. Откройте `Mods\mods.txt` и добавьте строку:

   ```text
   ObservationTimeUnlocker : 1
   ```

   `1` — включён, `0` — выключен. Строку удобно поставить перед комментарием
   `; Built-in keybinds, do not move up!`, как это делают другие моды.
4. Сохраните файл. Он должен остаться в обычной кодировке без BOM; блокнот
   справится, но лучше использовать редактор вроде Notepad++ или VS Code.

Пример `mods.txt` с несколькими модами:

```text
WhistleMinimap : 1
ObservationTimeUnlocker : 1

; Built-in keybinds, do not move up!
Keybinds : 1
```

Порядок строк не важен, регистр в имени мода — важен: имя должно совпадать с
именем папки.

Ожидаемый результат:

```text
<Игра>\Chameleon\Binaries\Win64\ue4ss\Mods\
└── ObservationTimeUnlocker\
    ├── enabled.txt
    └── Scripts\
        ├── config.lua
        ├── config_defaults.lua
        ├── main.lua
        └── otu_session.lua
```

## Проверка после установки

1. Запустите игру.
2. Откройте `<Игра>\Chameleon\Binaries\Win64\ue4ss\UE4SS.log`.
3. Найдите `[ObservationTimeUnlocker] v1.0.0 loaded`.
4. Создайте **приватное** лобби, разрешающее моды, выберите режим **Chicken** и
   начните раунд.
5. В логе должна появиться строка про обнуление, а охота — начаться сразу.

## Если не работает

| Симптом | Причина и что делать |
| --- | --- |
| В логе нет ни одной строки мода | Мод не включён в `mods.txt`, имя папки не совпадает со строкой, или мод лежит не в той `Mods` |
| Есть только `loaded`, нет строки про обнуление | Вы не хост, режим не Chicken, или сессия публичная / без модов. Включите `debug_log = true` — мод напишет причину |
| `hook unavailable ...` в логе | Игра не нашла Blueprint-функцию: другая версия игры после патча. Приложите лог к issue |
| `Update failed: ...` | Игра не приняла значение (поле защищено или переименовано). Приложите лог к issue |
| Установщик не находит игру | Передайте `-GameDir '<путь к папке игры>'` |
| Установщик пишет, что игра запущена | Закройте игру полностью, включая процессы `PenguinHotel-Win64-Shipping` |
| `Access denied` при копировании | Игра ещё держит файлы, либо папка игры защищена. Закройте игру, при необходимости запустите PowerShell от администратора |
| Мод работал, перестал после патча | Имена Blueprint-свойств могли измениться. Проверьте `UE4SS.log`, обновите мод или сообщите об issue |

## Несколько копий игры

Бывает, что игра установлена дважды (например, на диске `C:` и в библиотеке на
`D:`), и UE4SS стоит только в одной копии. Установщик предпочтёт ту, где есть и
`UE4SS.dll`, и активный прокси-загрузчик, а если подходящих несколько — покажет
их список и возьмёт первую. Нужную копию всегда можно указать явно:

```powershell
.\Install-ObservationTimeUnlocker.ps1 -GameDir '<нужная копия игры>'
```

Мод должен стоять в **той** копии, из которой вы запускаете игру.

## Удаление

```powershell
.\Install-ObservationTimeUnlocker.ps1 -Uninstall
```

Установщик сохранит ваш `config.lua` рядом с папкой мода как
`ObservationTimeUnlocker.config.lua.bak` и оставит в `mods.txt` строку
`ObservationTimeUnlocker : 0`, чтобы мод не включился снова, если папка вернётся.

Руками: удалите папку `Mods\ObservationTimeUnlocker` и строку
`ObservationTimeUnlocker : N` из `mods.txt`.

**Не удаляйте** `UE4SS.dll`, прокси-загрузчик, `mods.txt` и папку `shared` — они
принадлежат загрузчику и другим модам.
