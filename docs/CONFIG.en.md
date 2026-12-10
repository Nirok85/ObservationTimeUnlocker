# Configuration

**Languages:** [Русский](CONFIG.md) · **English** · [中文](CONFIG.zh-CN.md)

## Where the settings live

```text
Mods\ObservationTimeUnlocker\Scripts\config.lua           <- your values (preserved)
Mods\ObservationTimeUnlocker\Scripts\config_defaults.lua  <- shipped defaults (overwritten)
```

On update, `config_defaults.lua` is replaced entirely, so new keys appear automatically.
`config.lua` is never touched: it holds your overrides. A key that is absent from
`config.lua` takes the value from `config_defaults.lua`.

`config.lua` is a plain Lua file that must return a table:

```lua
return {
    target_wait = 3,
    debug_log = true,
}
```

A syntax error in `config.lua` does not break the mod: the file is ignored, the log gets
`config.lua failed to load and was ignored: ...`, and the mod runs on the defaults. If that
happens, check commas and quotes.

Changes apply on the next script load, that is, after restarting the game. There is no hot
reload.

## Keys

| Key | Type | Default | Allowed | Effect |
| --- | --- | --- | --- | --- |
| `enabled` | boolean | `true` | `true` / `false` | Master switch. When `false` the mod restores the original timer and stops writing |
| `target_wait` | number | `0` | `>= 0`, not `NaN` | Value written to `ChickenHunterWait`, in seconds |
| `require_private_session` | boolean | `true` | `true` / `false` | Require a private session that permits mods |
| `allow_unverified_session` | boolean | `false` | `true` / `false` | Allow work where the session cannot be inspected (offline, LAN) |
| `restore_on_exit` | boolean | `true` | `true` / `false` | Restore the original value when the round leaves the target state |
| `debug_log` | boolean | `false` | `true` / `false` | Verbose policy logging |

Validation: options that must be opted into (`allow_unverified_session`, `debug_log`) become
`false` unless they are exactly `true`. `enabled`, `require_private_session` and
`restore_on_exit` fall back to `true` when the type is wrong, because they are the safe
default. A `target_wait` that is not a non-negative number falls back to `0` with a log
warning — the mod never writes garbage into a game timer.

## Examples

### Shorten the pause instead of removing it

```lua
return {
    target_wait = 3,
}
```

### Offline or LAN play

In single-player sessions and on a LAN the session subsystem may be unavailable, and the
privacy check honestly answers "unknown". By default that means "do not interfere". To make
the mod work there:

```lua
return {
    allow_unverified_session = true,
}
```

> Enable this only where you control who is in the session. In a public lobby the timer would
> change for everyone.

### Disable without deleting files

```lua
return {
    enabled = false,
}
```

The mod stays loaded, restores the original timer if it already changed it, and stops
writing.

### Diagnostics

```lua
return {
    debug_log = true,
}
```

The log then shows lines such as:

```text
[ObservationTimeUnlocker:debug] not applying: session is not private
[ObservationTimeUnlocker:debug] not applying: not Chicken mode
[ObservationTimeUnlocker:debug] left target state (not Chicken mode); timer changed externally (12), not restored
```

The first two explain why a round was skipped; the third explains why a value was not
restored (something changed it after the mod did).

## What the mod changes in the game

Exactly one property: `BP_GameMode_cLeon_C.ChickenHunterWait`. It lives on the server, so in
multiplayer the mod only needs to be installed on the host. Clients receive ordinary
replicated round state — installing it there is unnecessary and changes nothing.

## Interaction with other mods

This mod's settings are independent of `SizeScoreMod` and of anything else: its own config
file, its own keys, its own namespace. With both installed, each reads only its own
`config.lua`.

If you installed the prototype from `legacy/v0.1-prototype`, remove it: it wrote the timer
blindly and can fight with this version.
