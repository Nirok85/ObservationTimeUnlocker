# Third-Party Notices

## UE4SS (RE-UE4SS)

- **Проект:** <https://github.com/UE4SS-RE/RE-UE4SS>
- **Проверенная версия:** 4.0.0, коммит `30afe5ff`
- **Лицензия:** MIT (см. `LICENSE` и `licenses/` в архиве UE4SS)
- **Что здесь используется:** только публичные Lua-API загрузчика. Никакие файлы
  UE4SS в этот репозиторий не коммитятся и в релизный архив не входят —
  пользователь ставит загрузчик сам. Мод без него не загрузится.

## Игра MECCHA CHAMELEON

- Разработчик и издатель к этому проекту отношения не имеют.
- Движок: Unreal Engine 5.6 (IoStore `.utoc`/`.ucas`).
- Имена Blueprint-классов и свойств (`BP_GameMode_cLeon_C`,
  `BP_GameState_cLeon_C`, `ChickenHunterWait`, `GameTimerClear`) получены
  разбором приготовленной сборки игры. Файлы игры здесь не распространяются и не
  модифицируются.
- После патча игры имена и поведение могут измениться.

## Инструменты сборки и тестов

Эти пакеты нужны только для разработки и никогда не попадают в релиз.

| Пакет | Назначение | Лицензия |
| --- | --- | --- |
| [Python](https://www.python.org/) 3.9+ | сборка архива, lint, запуск тестов | PSF License |
| [lupa](https://github.com/scoder/lupa) ≥2.8 | встроенный Lua 5.4 для прогона `tests/spec.lua` и проверки синтаксиса в lint | MIT |
| [Pillow](https://python-pillow.org/) | **только** перерисовка `packaging/thunderstore/icon.png`; шлюзу и `make_icon.py --check` не нужен | HPND |

`lupa` — обязательная тестовая зависимость: шлюз (`tests/run_tests.py`) и
`tools/lint_lua.py` берут из неё именно модуль `lua54` (`from lupa import lua54`),
потому что установленный UE4SS 4.0.0 содержит Lua 5.4.7. Если lupa не
установлена или в ней нет модуля `lua54`, проверка синтаксиса и тесты поведения
**падают** с подсказкой установить `tools/requirements.txt`; тихого пропуска с
предупреждением больше нет.

`Pillow` в `tools/requirements.txt` не входит: `make_icon.py --check` работает на
стандартной библиотеке и проверяет только закоммиченную иконку. Pillow нужен,
только если иконку действительно перерисовывают.

## Ссылки, по которым сверялось поведение

- [Документация UE4SS по Lua API](https://docs.ue4ss.com/v4.0.0/lua-api.html) и
  [репозиторий UE4SS](https://github.com/UE4SS-RE/RE-UE4SS).
- [Steam-страница игры](https://store.steampowered.com/app/4704690/) — версия
  клиента и новости патчей.
- Сопутствующий мод [SizeScoreMod](https://github.com/Nirok85/SizeScoreMod), из
  которого этот мод выделен: там же лежит разбор Blueprint-свойств, на который
  опирается `docs/HOW-IT-WORKS.md`.
