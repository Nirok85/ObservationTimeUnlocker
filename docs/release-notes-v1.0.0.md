# v1.0.0 — без ожидания охотника в Chicken

Минимальный релиз **ObservationTimeUnlocker** для MECCHA CHAMELEON: в архиве только
мод и короткая инструкция. Мод убирает паузу перед началом охоты в режиме Chicken у
хоста приватного лобби, в котором разрешены моды.

## Что в архиве

```text
INSTALL.txt                      шаги установки
ObservationTimeUnlocker/         сам мод
  enabled.txt
  Scripts/config.lua
  Scripts/config_defaults.lua
  Scripts/main.lua
  Scripts/otu_session.lua
```

Больше ничего: без `.dll`, без установщика, без копий документации.

## Установка

1. Нужен установленный **UE4SS 4.0.0** (коммит `30afe5ff`).
2. Закройте игру.
3. Скопируйте папку `ObservationTimeUnlocker` в
   `<Игра>\Chameleon\Binaries\Win64\ue4ss\Mods\`.
4. В `mods.txt` в той же папке добавьте строку:

   ```text
   ObservationTimeUnlocker : 1
   ```

5. Запустите игру и проверьте в `UE4SS.log` строку
   `[ObservationTimeUnlocker] v1.0.0 loaded`.

## Настройка

Правьте только `ObservationTimeUnlocker\Scripts\config.lua` — он сохраняется при
обновлении. `target_wait = 0` убирает паузу, `target_wait = 3` только сокращает её,
`debug_log = true` пишет в лог причину пропуска раунда.

## Важное

- Работает только у хоста, только в Chicken и только в приватном лобби с разрешёнными
  модами. В публичных лобби и в сессиях с меткой «без модов» не срабатывает.
- Уже идущий отсчёт не сокращается: значение пишется до старта охоты.

## Контрольная сумма

```text
52803055ab0a1caaecb7c5c76d8a057bf89783f3332e0b48a18ff08d3c35826b  ObservationTimeUnlocker-v1.0.0.zip
```

Архив собирается воспроизводимо: из того же коммита получается побайтово тот же ZIP
(`python tools/build_release.py --check`).

## Ссылки

- Полная документация на трёх языках (RU/EN/ZH), установщик, исходники и тесты:
  <https://github.com/Nirok85/ObservationTimeUnlocker>
- Изменения: [CHANGELOG.md](https://github.com/Nirok85/ObservationTimeUnlocker/blob/main/CHANGELOG.md)

**Лицензия:** MIT.
