# Configuration

**Languages:** [Русский](CONFIG.md) · **English** · [中文](CONFIG.zh-CN.md)

## Where the settings live

```text
Mods\ObservationTimeUnlocker\Scripts\config.lua           <- your values (created on first launch if missing; preserved)
Mods\ObservationTimeUnlocker\Scripts\config_defaults.lua  <- shipped defaults (overwritten)
```

On update, `config_defaults.lua` is replaced entirely, so new keys appear
automatically. `config.lua` is not touched: it holds your overrides; if the file is
missing (a fresh archive does not contain it), the mod creates it on first launch.
A key that is absent from `config.lua` takes the value from `config_defaults.lua`.

`config.lua` is a plain Lua file that must return a table:

```lua
return {
    target_wait = 3,
    debug_log = true,
}
```

A syntax error in `config.lua` does not break the mod: the file is ignored, the log
gets `config.lua failed to load and was ignored: ...`, and the mod runs on the
defaults. If that happens, check commas and quotes.

Changes apply on the next script load: after restarting the game or reloading the
mod. There is no hot reload.

The same applies to `enabled = false`: this is not "disable live". A script that is
disabled on load does not write the timer and keeps no rollback record, so it will
not restore an already-shortened value. The default value comes back only after a
game restart: a new round in a qualifying lobby does not reset the shortened timer.

## Keys

| Key | Type | Default | Allowed | Effect |
| --- | --- | --- | --- | --- |
| `enabled` | boolean | `true` | `true` / `false` | Master switch. When `false` the mod does not write the timer and restores nothing; takes effect on the next script load |
| `target_wait` | number | `0` | number from `0` to `3600` inclusive | Value written to `ChickenHunterWait`, in seconds |
| `require_private_session` | boolean | `true` | `true` / `false` | Require a private session that permits mods |
| `allow_unverified_session` | boolean | `false` | `true` / `false` | Allow work in an offline game where the session could not be inspected at all (no online session or subsystem) and the net mode is confirmed `NM_Standalone`. Listen hosts, dedicated servers, clients and an unreadable mode are skipped; does not bypass a denial |
| `restore_on_exit` | boolean | `true` | `true` / `false` | Restore the original value when the lobby stops qualifying; `false` drops the record and leaves the shortened value until the game itself (new world/GameMode) or another writer changes it |
| `debug_log` | boolean | `false` | `true` / `false` | Verbose policy logging to `UE4SS.log` |

Validation: everything except `target_wait` becomes a boolean. Options that must be
opted into (`allow_unverified_session`, `debug_log`) become `false` unless they are
exactly `true`; `enabled`, `require_private_session` and `restore_on_exit` fall back
to `true` when the type is wrong, because that is the safe default. `target_wait`
must be a **finite** number from `0` to `3600` inclusive. Negative values, `NaN`,
infinity and numbers above `3600` fall back to `0` with a log warning — the mod
never writes an invalid value to the game timer. Game build 4.4.0 exposes the
wait in whole seconds, so the mod rounds a fractional target down. For example,
`2.9` becomes `2`. A build with a floating-point timer keeps its supported
precision. The mod restores only if the current value exactly matches the value
it read after its own write.

## Examples

### Shorten the pause instead of removing it

```lua
return {
    target_wait = 3,
}
```

`0` removes the pause, a value below the original
shortens it, and a value above the original lengthens it (for example,
`target_wait = 300` with an original of `45` delays the round).

### Offline (standalone) play

In single-player sessions the session subsystem may be unavailable, and the privacy
check honestly answers "unknown". By default that means "do not interfere". To make
the mod work there:

```lua
return {
    allow_unverified_session = true,
}
```

The option accepts only a session that could not be inspected **at all**: no online
session or subsystem. The network mode is checked too, using Unreal's `ENetMode`:
`0` is `NM_Standalone`, `1` `NM_DedicatedServer`, `2` `NM_ListenServer` and `3`
`NM_Client`. Only a confirmed `0` is accepted; clients, dedicated servers,
fractional values and unknown modes are skipped.

`NM_ListenServer` (`2`) is **not** accepted. It only proves that this machine is
the host, which is equally true of a LAN game and an online lobby, and the mod has
no reliable LAN flag in that state (`bIsLANMatch` lives in the session settings
that are exactly what is unavailable). Such a host is skipped, not guessed.

If explicit denial was read in the session (`IsPrivate = false` or the
`SearchTag_37` tag), the option does nothing — public lobbies and mods-blocked
sessions stay unavailable.

> Enable this only where you control who is in the session. The flag must not be a
> way to bypass the privacy check in an online game.

### Disable without deleting files

```lua
return {
    enabled = false,
}
```

The mod will not write the timer on the next script load. It will not restore an
already-shortened value: a script disabled on load writes nothing and keeps no
rollback record. The default value comes back only after a game restart.

### Diagnostics

```lua
return {
    debug_log = true,
}
```

The log then shows lines such as:

```text
[ObservationTimeUnlocker] Chicken hunter wait 45 -> 0 (private session with mods permitted)
[ObservationTimeUnlocker:debug] not applying: session is not private
[ObservationTimeUnlocker:debug] not applying: not Chicken mode
[ObservationTimeUnlocker:debug] unverified standalone session accepted: online session subsystem unavailable
[ObservationTimeUnlocker:debug] left target state (not Chicken mode); timer changed externally (12), not restored
```

The first line is a verified apply (if it is absent, the timer was not changed even
when the `loaded` lines are present). The others explain why a round was skipped or
why a value was not restored (something changed it after the mod, or the field could
not be read — then the rollback record is kept and the attempt is retried on the
next hook).

`hook unavailable ...` in the log means the game did not find the Blueprint function
(usually after a patch), while `Update failed: ...` means a property write or read
failed. A rejected write is retried by later eligible hooks.

## What the mod changes in the game

Exactly one property: `BP_GameMode_cLeon_C.ChickenHunterWait`. It lives on the
server, so in multiplayer the mod only needs to be installed on the host. Clients
receive ordinary replicated round state — installing it there is unnecessary and
changes nothing.

The mod records the value the engine actually stored
and verifies the restore by read-back; if the read fails, the rollback record is
kept and the restore is retried on the next eligible hook. A value changed
externally (lobby, map settings, another mod) is never overwritten during a restore.

## Interaction with other mods

This mod's settings are independent of `SizeScoreMod` and of anything else: its own
config file, its own keys, its own namespace. With both installed, each reads only
its own `config.lua`.

The timer itself is a different matter. If another mod also writes
`ChickenHunterWait`, the last writer wins: in a qualifying lobby this mod re-applies
its value on every hook. Do not run two mods that control the same timer.

If you installed the prototype from `legacy/v0.1-prototype`, remove it: it wrote the
timer blindly and can fight with this version.
