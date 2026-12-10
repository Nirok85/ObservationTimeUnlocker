# ObservationTimeUnlocker

Removes the hunter wait at the start of a **Chicken** round, on the host of a
private lobby that allows mods. When the round leaves that state, the original
timer is put back.

```
vanilla:      [ loading ] -> [ hunter wait ] -> hunt
with the mod: [ loading ] -----------------------> hunt
```

The mod writes `0` into `BP_GameMode_cLeon_C.ChickenHunterWait` right before the
game copies that value into `CurrentTimer`, so the round starts immediately.

## Private lobbies only

The timer is server state. The mod deliberately acts **only on the host of a
private session that permits mods** and stays silent everywhere else: public
lobbies, sessions tagged "no mods", non-Chicken modes and clients are never
touched. The check fails closed — "could not verify" is not "allowed".

## Install

**With a mod manager (recommended).** Install ObservationTimeUnlocker from the
MECCHA CHAMELEON community. Its dependency, `MecchaChameleon_UE4SS`, is pulled in
automatically and provides UE4SS through unreal-shimloader.

**Manual install.** Use the release archive from GitHub (it contains
`INSTALL.txt`), or drop `ObservationTimeUnlocker/` into
`<Game>\Chameleon\Binaries\Win64\ue4ss\Mods\` and add
`ObservationTimeUnlocker : 1` to `mods.txt`.

Verify in `<Game>\Chameleon\Binaries\Win64\ue4ss\UE4SS.log`:

```text
[ObservationTimeUnlocker] v1.0.0 loaded (target=0, session=private-only)
[ObservationTimeUnlocker] Chicken hunter wait 45 -> 0 (private session with mods permitted)
```

## Settings

Edit `ObservationTimeUnlocker/Scripts/config.lua`. It survives updates.

| Key | Default | Effect |
| --- | --- | --- |
| `enabled` | `true` | Master switch; `false` restores the timer and stops writing |
| `target_wait` | `0` | Seconds written to the timer; `3` shortens instead of removing |
| `require_private_session` | `true` | Require a private, mods-allowed session |
| `allow_unverified_session` | `false` | Offline/LAN only: act when the session cannot be inspected |
| `restore_on_exit` | `true` | Put the original value back when leaving the target state |
| `debug_log` | `false` | Log why a round was skipped |

## Compatibility

- **SizeScoreMod** — compatible; the mod is self-contained and shares nothing.
- **Other UE4SS mods** — no conflicts: unique file names, one game property read
  and written.
- **Vanilla clients** — the timer starts immediately for them too, because the
  value changes on the server and replicates as ordinary round state.
- **Game patches** may rename the Blueprint properties; the mod then simply stops
  applying and says so in the log.

## Notes

- Host only, Chicken only, private lobbies only.
- A countdown that already started is not shortened.
- 84 automated checks cover the gating, apply and restore logic; the Blueprint
  facts were verified against the cooked game build.
- Full documentation, source and issue tracker:
  <https://github.com/Nirok85/ObservationTimeUnlocker>

---

**Русский.** Мод убирает паузу перед охотой в режиме Chicken у хоста приватного
лобби с разрешёнными модами. В публичных лобби не работает. Настройки —
`Scripts/config.lua`. Документация: <https://github.com/Nirok85/ObservationTimeUnlocker>

**中文.** 本模组会在允许模组的私有大厅中，由房主端移除 Chicken 模式开始前的猎人等待；
在公开大厅中不生效。设置见 `Scripts/config.lua`。文档：
<https://github.com/Nirok85/ObservationTimeUnlocker>

## License

MIT.
