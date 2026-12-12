# ObservationTimeUnlocker

Sets the hunter wait to `0` by default in **Chicken** mode. Install it on the host of a private lobby that permits mods. The default policy skips public lobbies, crossplay, and sessions marked as disallowing mods.

Tested in MECCHA CHAMELEON **4.4.0**, Steam build `26941972`, with UE4SS **4.0.0** (`30afe5ff`). The wait is server-side. The mod leaves a countdown that has already started alone.

## Install

- **Mod manager:** Install `goodteam-ObservationTimeUnlocker` in the MECCHA CHAMELEON profile. The manager pulls in `MecchaChameleon_UE4SS` and manages the mod's `enabled.txt`. Use the manager to disable or uninstall it. This route needs no `mods.txt` edit.
- **Manual:** Download `ObservationTimeUnlocker-v1.0.1.zip` from GitHub with UE4SS already installed. Put the `ObservationTimeUnlocker` folder in the active UE4SS `Mods` directory and add `ObservationTimeUnlocker : 1` to its `mods.txt`. For a manual upgrade from v1.0.0, remove the old `enabled.txt`. Keep `Scripts/config.lua` if it already exists. [GitHub release](https://github.com/Nirok85/ObservationTimeUnlocker/releases/tag/v1.0.1)

For a manual install, `UE4SS.log` is normally under `<Game>\Chameleon\Binaries\Win64\ue4ss\`. For a managed install, use the log for the active UE4SS profile. The `v1.0.1 loaded` line confirms startup. `Chicken hunter wait <old> -> <new>` reports a timer change. Enable `debug_log` for reasons a lobby was skipped.

## Settings

Edit `Scripts/config.lua` in the installed mod directory. The mod tries to create it on first launch. A manual update preserves this file because the archive omits it. Changes take effect on the next script load.

| Key | Default | Effect |
| --- | --- | --- |
| `enabled` | `true` | `false` stops writes and restores on the next script load |
| `target_wait` | `0` | Wait in seconds, from `0` to `3600`. Game 4.4.0 uses whole seconds, so `2.9` becomes `2` |
| `require_private_session` | `true` | Checks lobby privacy and permission to use mods. `false` disables the session policy |
| `allow_unverified_session` | `false` | Opt-in for confirmed `NM_Standalone` play when the session is unavailable. Explicit denials still apply |
| `restore_on_exit` | `true` | Restores the original when a hook detects the lobby no longer qualifies and the field still holds the mod's value |
| `debug_log` | `false` | Logs eligibility decisions and timer details |

The adjusted value stays between rounds in a qualifying lobby. Another mod that also writes `ChickenHunterWait` can interfere. SizeScoreMod and WhistleMinimap are optional.

## Verification

Two private Chicken lobbies were checked in-game. With mods allowed, `target_wait = 2.9` changed the wait from 10 to 2 seconds. With crossplay enabled, the mod skipped the write. A complete round, standalone play, and a mod-manager installation still need in-game verification.

Source and documentation are on GitHub in Russian, English, and Chinese. [Project repository](https://github.com/Nirok85/ObservationTimeUnlocker)

**Русский.** Мод по умолчанию убирает паузу охотника в Chicken у хоста приватного лобби с разрешёнными модами. Лобби с кроссплеем пропускаются. [Документация](https://github.com/Nirok85/ObservationTimeUnlocker#readme)

**中文。** 本模组默认取消允许模组的私有 Chicken 大厅中的猎人等待，由房主运行。默认跳过启用跨平台联机的大厅。 [中文说明](https://github.com/Nirok85/ObservationTimeUnlocker/blob/main/README.zh-CN.md)

## License and credits

MIT. The original implementation was developed with DeepSeek Harness and the human author. OpenAI Codex contributed fixes, lobby testing, and documentation updates for v1.0.1. [UE4SS](https://github.com/UE4SS-RE/RE-UE4SS) · [SizeScoreMod](https://github.com/Nirok85/SizeScoreMod)
