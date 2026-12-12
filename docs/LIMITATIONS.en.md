# Limitations and known behaviour

**Languages:** [Русский](LIMITATIONS.md) · **English** · [中文](LIMITATIONS.zh-CN.md)

Nearly every item here is a deliberate decision, not an unfinished feature.

## Policy

- **Public lobbies are not supported.** The mod does not touch the timer unless the
  session is private. That is intentional: the timer is server state, and changing it
  changes the game for other people.
- **Sessions tagged "no mods" are not supported.** `SearchTag_37` means the lobby
  does not want mods; the mod respects that and stays silent.
- **`unknown` does not mean `allowed`.** If the session subsystem is unavailable or
  the reflection layout does not match, the mod does nothing. For offline play in
  `NM_Standalone` there is `allow_unverified_session = true` — an explicit opt-in,
  not the default. The option accepts only a session that could not be inspected
  **at all** (no online session or subsystem) and only with a confirmed
  `NM_Standalone` (`NetMode = 0`). It does not accept a listen host
  (`NetMode = 2`): that only proves this machine is the host, which is equally
  true of LAN and online, and there is no reliable LAN flag in that state.
  Clients, dedicated servers and an unreadable mode are skipped too. When
  `GetNetMode()` and `NetMode` are unavailable, the Blueprint `IsStandalone`
  check can still confirm a standalone world.
  The option does not bypass explicit denial (`IsPrivate = false` or
  `SearchTag_37`), and public lobbies stay unavailable with it.

## Timer ownership

- The mod owns the timer only while the current session qualifies: it is the host,
  the lobby is private with mods allowed, and the mode is Chicken.
- While the conditions hold, the mod re-applies its value on every eligible hook.
- The original value returns on the first hook that sees the conditions no longer
  hold: mode change, session change or loss, GameState loss.
- **A map change is not a restore.** The old world is already unloaded, so writing
  to it is pointless: the old world's record is simply dropped, and the incoming
  world gets its own record if the mod applies the timer again.
- **There is no restore at round end.** Between rounds in a qualifying lobby the
  shortened value stays, and the next round also starts without the wait; the
  original comes back when the lobby stops qualifying.
- A value changed externally (lobby, map settings, another mod) is not overwritten
  during a restore: the comparison uses the exact value the mod read after its own
  write, without rounding or tolerance. While the lobby qualifies, the
  mod conversely re-applies `target_wait` on eligible hooks.

## Mechanics

- **A host is required.** Writing the property on a client does nothing: the server
  sends its own state anyway. The mod checks `HasAuthority` and exits on clients.
- **Chicken mode only.** The mode index is `3`; in other modes the mod stays out of
  the way and restores the value if it had already changed it.
- **A countdown that already started is not shortened.** The value is written before
  the start graph copies it into `CurrentTimer`. Once the round is running it is too
  late, and the mod does not try to rewrite a live timer.
- **Reaction to a privacy change is not instant.** The mod re-evaluates on game
  events (`SetGameModeIndex`, `GameStart`, `GameEnd`, GameState replication, new
  world initialisation). If privacy changes without such an event, the restore
  happens on the next one. `GameEnd` itself promises no restore: if the lobby still
  qualifies, the mod changes nothing.
- **The wait uses whole seconds in game version 4.4.0.** The mod rounds a
  fractional target down.

## Configuration and reload

- The config is read once, when the script loads. Edits (including
  `enabled = false`) apply after a game restart or a mod reload, not live; there is
  no hot config reload.
- A script disabled on load does not write the timer and keeps no rollback record,
  so it will **not** restore an already-shortened value. Only a game restart brings
  the default value back: a new round does not reset the shortened timer.
- `target_wait` must be a finite number from `0` to `3600` inclusive; an invalid
  value falls back to `0` with a log warning.
- `restore_on_exit = false` — when the conditions stop holding, the mod drops the
  record and does **not** write the original value back, leaving the shortened one;
  it stays until the game itself (new world/GameMode) or another writer changes it.

## Windows paths

- On a non-ANSI path (Cyrillic or CJK in the profile name, Steam library path or game
  folder) UE4SS itself loads `main.lua`, and the mod loads its helper modules through
  UE4SS's Unicode-aware module searcher, so the mod works.
- Creating `Scripts/config.lua` uses Lua's ANSI file API by default, so on such a
  path the file may not be created automatically. The mod then runs on the built-in
  values from `config_defaults.lua`, and `config.lua` can be created by hand — this
  does not affect how the mod works.

## Dependence on the game build

- The names `BP_GameMode_cLeon_C`, `BP_GameState_cLeon_C`, `ChickenHunterWait`,
  `GameTimerClear`, `SetGameModeIndex`, `OnRep_GameMode`, `OnRep_MainGamePhase`,
  `IsPrivate` and `SessionTag` are game internals, not a public API.
- A patch can rename them. The mod degrades softly: it logs `hook unavailable ...`
  or `ChickenHunterWait is missing or unreadable ...` and stops interfering.
- There is no automatic adaptation to new names: that would require enumerating
  properties at runtime, and such code is riskier than it is useful.

## Loader

- UE4SS 4.0.0 is required (validated on commit `30afe5ff`). Only stable Lua APIs are
  used, so other loader builds most likely work, but they were not tested.
- The mod is a plain Lua script: without UE4SS it never loads and has no effect.
- Anti-cheat and game policy: the mod changes server round state. Use it in private
  games with the participants' consent; in public lobbies it does not act anyway.

## Diagnostics

- The `v1.0.1 loaded` banner is printed at load time, **before** the hooks are
  installed, and says nothing about whether the timer was applied. The proof of
  application is `Chicken hunter wait <old> -> <new> (<reason>)`.
- `hook unavailable ...` means the game did not find the Blueprint function (usually
  after a patch). `Update failed: ...` means a property write or read failed. A
  rejected write is retried by later eligible hooks instead of being dropped for
  good.
- `debug_log = true` shows `not applying: ...` — why a round was skipped — and what
  happened with the restore (external change, unreadable field, disabled
  `restore_on_exit`).
- A missing or unreadable `ChickenHunterWait` field is logged once even without
  `debug_log`.
- Another mod that also writes `ChickenHunterWait` can fight over the value: the
  last writer wins. Do not run two mods that control the same timer.

## What the mod deliberately does not do

- Does not replace game files, install a `.dll`, read process memory, or access the
  network.
- Does not award points, speed up the hunter, influence the search, or reveal player
  positions.
- Does not edit `mods.txt` by itself: only the installer from a repository checkout
  does (the release archive does not contain it), with a backup.
- Ships no HUD, hotkey or console command. State is visible in `UE4SS.log`, settings
  live in `config.lua`.

## Compatibility

- No conflict with `SizeScoreMod`: different files, namespaces and settings. This mod
  used to ship inside its bundle and require `shared/MecchaSession`; the library is
  now its own.
- No observed conflicts with other UE4SS Lua mods: it uses a unique file name
  (`otu_session.lua`) and shared game APIs that it only reads, changing a single
  property.
- With a third-party mod that also writes `ChickenHunterWait` there can be a
  conflict: in a qualifying lobby the mod re-applies `target_wait` and overwrites
  whatever is there, including another mod's value, while a restore yields to a
  newer third-party value. Do not run two mods that control the same timer.
