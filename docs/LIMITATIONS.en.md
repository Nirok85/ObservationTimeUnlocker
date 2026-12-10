# Limitations and known behaviour

**Languages:** [Русский](LIMITATIONS.md) · **English** · [中文](LIMITATIONS.zh-CN.md)

Nearly every item here is a deliberate decision, not an unfinished feature.

## Policy

- **Public lobbies are not supported.** The mod does not touch the timer unless the session is
  private. That is intentional: the timer is server state, and changing it changes the game for
  other people.
- **Sessions tagged "no mods" are not supported.** `SearchTag_37` means the lobby does not want
  mods; the mod respects that and stays silent.
- **`unknown` does not mean `allowed`.** If the session subsystem is unavailable or the
  reflection layout does not match, the mod does nothing. For offline play and LAN there is
  `allow_unverified_session = true` — an explicit opt-in, not the default.

## Mechanics

- **A host is required.** Writing the property on a client does nothing: the server sends its
  own state anyway. The mod checks `HasAuthority` and exits on clients.
- **Chicken mode only.** The mode index is `3`; in other modes the mod stays out of the way and
  restores the value if it had already changed it.
- **A countdown that already started is not shortened.** The value is written before the start
  graph copies it into `CurrentTimer`. Once the round is running it is too late, and the mod does
  not try to rewrite a live timer.
- **Reaction to a privacy change is not instant.** The mod re-evaluates on game events
  (`SetGameModeIndex`, `GameStart`, `GameEnd`, GameState replication). If privacy changes without
  such an event, the restore happens on the next one.

## Dependence on the game build

- The names `BP_GameMode_cLeon_C`, `BP_GameState_cLeon_C`, `ChickenHunterWait`, `GameTimerClear`,
  `SetGameModeIndex`, `OnRep_GameMode`, `OnRep_MainGamePhase`, `IsPrivate` and `SessionTag` are
  game internals, not a public API.
- A patch can rename them. The mod degrades softly: it logs `hook unavailable ...` or
  `... is not a number (nil)` and stops interfering.
- There is no automatic adaptation to new names: that would require enumerating properties at
  runtime, and such code is riskier than it is useful.

## Loader

- UE4SS 4.0.0 is required (validated on commit `30afe5ff`). Only stable Lua APIs are used, so
  other loader builds most likely work, but they were not tested.
- The mod is a plain Lua script: without UE4SS it never loads and has no effect.
- Anti-cheat and game policy: the mod changes server round state. Use it in private games with
  the participants' consent; in public lobbies it does not act anyway.

## What the mod deliberately does not do

- Does not replace game files, install a `.dll`, read process memory, or access the network.
- Does not award points, speed up the hunter, influence the search, or reveal player positions.
- Does not edit `mods.txt` by itself: only the installer does, with a backup.
- Ships no HUD, hotkey or console command. State is visible in `UE4SS.log`, settings live in
  `config.lua`.

## Compatibility

- No conflict with `SizeScoreMod`: different files, namespaces and settings. This mod used to
  ship inside its bundle and require `shared/MecchaSession`; the library is now its own.
- No observed conflicts with other UE4SS Lua mods: it uses a unique file name
  (`otu_session.lua`) and shared game APIs that it only reads, changing a single property.
- With third-party mods that also write `ChickenHunterWait` there can be a contest over the
  value. This mod yields: if the field does not hold its own `0`, it neither restores nor
  overwrites.
