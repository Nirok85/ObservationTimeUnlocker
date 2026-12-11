# Changelog

Все заметные изменения проекта. Формат основан на
[Keep a Changelog](https://keepachangelog.com/ru/1.1.0/), версии — по
[SemVer](https://semver.org/lang/ru/).

## [Unreleased]

### Added

- Пакет для **Thunderstore** (сообщество `meccha-chameleon`): в архиве только
  необходимое — `manifest.json`, `icon.png` 256×256, `README.md` страницы и папка
  мода; changelog и локальные документы не кладутся. Зависимость
  `Thunderstore-MecchaChameleon_UE4SS-1.0.0`. Сборка —
  `tools/build_thunderstore.py`, публикация — `tools/publish_thunderstore.py`
  (токен из окружения), иконка генерируется `tools/make_icon.py`. Инструкция —
  `docs/THUNDERSTORE.md`. Пакет опубликован:
  [`goodteam/ObservationTimeUnlocker` 1.0.0](https://thunderstore.io/c/meccha-chameleon/p/goodteam/ObservationTimeUnlocker/)
  (страница и скачивание работают, в общем списке сообщества — после модерации).
- Документация для игрока на трёх языках: к русской и английской версиям добавлены
  `README.zh-CN.md`, `docs/INSTALL.zh-CN.md`, `docs/CONFIG.zh-CN.md`,
  `docs/LIMITATIONS.zh-CN.md`, а также английские `docs/INSTALL.en.md`,
  `docs/CONFIG.en.md`, `docs/LIMITATIONS.en.md`.
- Переключатель языка в начале каждого README и каждого документа для игрока, сводная
  таблица языков в README.

### Changed

- `tools/lint_lua.py` проверяет, что все языковые версии на месте, что переключатели
  языка взаимны и что каждый ключ конфига описан в каждой версии `CONFIG`.
- Релизный архив стал минимальным: только папка `ObservationTimeUnlocker/` и
  `INSTALL.txt` с шагами установки. Установщик и `SHA256SUMS.txt` больше не
  прикладываются к релизу — они остаются в репозитории, а хеш архива пишется в
  заметках к релизу.
- Раскладка Thunderstore-пакета исправлена: мод лежит в `mod/`, а не папкой
  `ObservationTimeUnlocker/` в корне архива. Правила установки сообщества копируют
  именно `mod/` в `shimloader/mod/<namespace>-ObservationTimeUnlocker/`; раскладка
  с папкой в корне «сплющивала» файлы и теряла `Scripts/`, из-за чего загрузчик не
  находил `main.lua`.
- `tools/publish_thunderstore.py` переведён на один `multipart/form-data` запрос к
  `submission/upload/` с полем `metadata` (author, communities,
  community_categories, has_nsfw_content). Прежний usermedia-флоу выдаёт
  presigned-ссылки DigitalOcean Spaces, а Spaces недоступен из некоторых сетей
  (сброс соединения/таймаут), и публикация через него невозможна.

## [1.0.0] - 2026-12-10

Первая версия как самостоятельного мода.

Мод вынесен из сопутствующего набора `SizeScoreMod` (там он лежал как
`Mods/ObservationTimeUnlocker` версии 1.1.x) в отдельный репозиторий, чтобы его
можно было ставить без второго мода.

### Added

- Самостоятельный `Scripts/otu_session.lua`: проверка приватности сессии,
  `SearchTag_37`, authority и установка хуков больше не требуют чужой
  библиотеки `MecchaSession` из `SizeScoreMod`. Мод работает как один, так и
  вместе с ним.
- `Scripts/config_defaults.lua` и `Scripts/config.lua`: настройки без правки
  кода. `config.lua` не перезаписывается при обновлении.
- Параметры `enabled`, `target_wait`, `require_private_session`,
  `allow_unverified_session`, `restore_on_exit`, `debug_log`.
- Восстановление исходного `ChickenHunterWait` при выходе из режима Chicken или
  потере статуса приватной сессии, только если в поле всё ещё записан `0` мода.
- Опция `allow_unverified_session` для одиночной игры и LAN, где сессию нельзя
  проверить.
- `Install-ObservationTimeUnlocker.ps1`: установка и удаление с резервной копией
  `mods.txt` и сохранением пользовательского `config.lua`.
- `tools/build_release.py`: воспроизводимый ZIP (фиксированные даты, сортировка,
  нормализованные права) и `SHA256SUMS.txt`.
- `tests/`: мок UE4SS на Lua и 84 автоматические проверки поведения, включая
  отказные сценарии; прогоняются через `lupa` из `tests/run_tests.py`.
- `tools/lint_lua.py`: предполётная проверка на игровые файлы, утечки ключей,
  следы декомпилятора, абсолютные пути и рассинхрон версий.
- Документация: установка, настройка, внутреннее устройство, ограничения,
  тестирование, выпуск релиза; README на русском и английском.
- CI GitHub Actions: lint, тесты поведения, проверка сборки архива.

### Changed

- В отличие от прототипа `legacy/v0.1-prototype`, мод не пишет таймер «вслепую»
  по таймеру 3/6/10 с и не трогает публичные лобби: он реагирует на игровые
  события и работает только у хоста приватной сессии с разрешёнными модами.
- Ошибка записи свойства больше не прерывает игровой хук: чтение и запись идут
  через `pcall`, а отказ движка попадает в лог одной строкой.
- Некорректные значения `target_wait` (отрицательные, нечисловые, NaN)
  откатываются к `0` с предупреждением в лог.

### Notes

- Классы и свойства Blueprint (`BP_GameMode_cLeon_C.ChickenHunterWait`,
  `GameTimerClear`, `BP_GameState_cLeon_C:CheckLobbySupportsMods`,
  `IsPrivate`/`SessionTag`) сверены с приготовленной сборкой игры
  (Steam build `26941972`) при разработке `SizeScoreMod`.
- Готовые архивы: <https://github.com/Nirok85/ObservationTimeUnlocker/releases>.

[Unreleased]: https://github.com/Nirok85/ObservationTimeUnlocker/compare/v1.0.0...HEAD
[1.0.0]: https://github.com/Nirok85/ObservationTimeUnlocker/releases/tag/v1.0.0
