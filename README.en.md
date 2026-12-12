# ObservationTimeUnlocker — no hunter wait in Chicken mode

A mod for **MECCHA CHAMELEON** (Unreal Engine 5.6, [UE4SS](https://github.com/UE4SS-RE/RE-UE4SS) 4.0.0).

The mod sets the hunter wait in Chicken mode to `0` by default. It runs on the
host of a private lobby that permits mods. It keeps the adjusted wait between
rounds in a qualifying lobby and can restore the original value when a game
hook detects that the lobby no longer qualifies.

```
vanilla:      [ loading ] -> [ hunter wait ] -> hunt
with the mod: [ loading ] -----------------------> hunt
```

For private games with friends. The mod changes the configured hunter wait
and leaves scoring and hunter abilities alone.

[![Release](https://img.shields.io/github/v/release/Nirok85/ObservationTimeUnlocker)](https://github.com/Nirok85/ObservationTimeUnlocker/releases)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

**Language:** [Русский](README.md) · **English** · [中文](README.zh-CN.md)

---

## Contents

- [Quick start](#quick-start)
- [What the mod does](#what-the-mod-does)
- [Requirements](#requirements)
- [Install](#install)
- [Verify it is running](#verify-it-is-running)
- [Configuration](#configuration)
- [How it works](#how-it-works)
- [Policy: private lobbies only](#policy-private-lobbies-only)
- [Limitations](#limitations)
- [Compatibility](#compatibility)
- [Uninstall](#uninstall)
- [Verification status](#verification-status)
- [Build and test](#build-and-test)
- [Repository layout](#repository-layout)
- [Documentation languages](#documentation-languages)
- [License and credits](#license-and-credits)

---

## Quick start

1. Install **UE4SS 4.0.0** into the game if you have not already
   (see [Requirements](#requirements)).
2. Download `ObservationTimeUnlocker-v1.0.1.zip` from the
   [releases page](https://github.com/Nirok85/ObservationTimeUnlocker/releases).
3. Extract the `ObservationTimeUnlocker` folder into
   `<Game>\Chameleon\Binaries\Win64\ue4ss\Mods\`.
4. Add this line to `mods.txt` in the same folder:

   ```text
   ObservationTimeUnlocker : 1
   ```

5. Launch the game and check `ue4ss\UE4SS.log` (see [Verify](#verify-it-is-running)).

The installer is not part of the release archive: it stays in a repository
checkout and is only needed if you work with the sources. Details, how to enable
and disable the mod, and multiple game copies: [docs/INSTALL.en.md](docs/INSTALL.en.md).

---

## What the mod does

| Situation | Behaviour |
| --- | --- |
| You host a private Chicken session that allows mods | `ChickenHunterWait` becomes `0` by default |
| Public session, enabled crossplay, or a "no mods" tag | skips applying under the default policy |
| Mode is not Chicken | leaves the timer alone |
| You are a client, not the host | leaves the timer alone |
| Leaving Chicken, GameState loss, session stops qualifying | on the first hook that sees it, restores the original value if the field still holds the number the mod wrote |
| End of a round in a qualifying lobby | keeps the adjusted wait |
| Map change in a qualifying lobby | the old world's record is dropped without a write (that world is gone); the incoming world gets its own record if the mod applies the timer again |
| Something else changed the field (lobby UI, map settings) | while the lobby qualifies the mod re-applies its `target_wait`; when restoring it does not overwrite a newer third-party value |
| Blueprint hooks not ready yet on map load | applies early through `RegisterInitGameStatePostHook`, then retries hook installation |
| `config.lua` edited | read once when the script loads: changes apply after a game restart or a mod reload |

Everything above is configurable in
[`Scripts/config.lua`](Mod/ObservationTimeUnlocker/Scripts/config.lua) without
editing code: see [Configuration](#configuration) and [docs/CONFIG.en.md](docs/CONFIG.en.md).

---

## Requirements

| Component | Version | Notes |
| --- | --- | --- |
| Game | MECCHA CHAMELEON 4.4.0, Steam build `26941972` | AppID `4704690`, UE 5.6 |
| Loader | **UE4SS 4.0.0**, commit `30afe5ff` | validated against this build |
| Mod | this repository, v1.0.1 | Lua only, no `.dll` |

UE4SS loads the Lua mod. Testing used the loader build listed above.

UE4SS itself is not bundled. You need `UE4SS.dll` under
`<Game>\Chameleon\Binaries\Win64\ue4ss\` and a loader proxy (`dwmapi.dll`,
`winmm.dll` or `xinput1_3.dll`) next to `PenguinHotel-Win64-Shipping.exe`.

---

## Install

Full walkthrough, enabling and disabling, multiple game copies and install
troubleshooting: [docs/INSTALL.en.md](docs/INSTALL.en.md). In short:

**From the release archive (manual).** Copy the `ObservationTimeUnlocker` folder
into `ue4ss\Mods\` and add `ObservationTimeUnlocker : 1` to
`ue4ss\Mods\mods.txt`. Placing the line before the
`; Built-in keybinds, do not move up!` comment matches how other mods do it.
This is the only activation path for a manual install: neither `enabled.txt` nor
`Scripts/config.lua` ships in the archive.
For a manual upgrade from v1.0.0, remove the old `enabled.txt` and keep
`Scripts/config.lua` if you have one.

**Thunderstore (mod manager).** The mod is published in the
[MECCHA CHAMELEON community](https://thunderstore.io/c/meccha-chameleon/):
[`goodteam/ObservationTimeUnlocker`](https://thunderstore.io/c/meccha-chameleon/p/goodteam/ObservationTimeUnlocker/).
Install it through Thunderstore Mod Manager / r2modman; the `MecchaChameleon_UE4SS`
loader is pulled in as a dependency, and the manager controls enabling and
disabling, so no `mods.txt` edit is needed for that install. Build and publishing:
[docs/THUNDERSTORE.md](docs/THUNDERSTORE.md).

**From a repository checkout.** The installer is not in the release archive. If you
have a checkout (with `Mod\ObservationTimeUnlocker` next to the script), you can run
`.\Install-ObservationTimeUnlocker.ps1`; add `-GameDir '<path>'` when several game
copies are installed, and `-Uninstall` to remove the mod.

Folder after a manual install from the archive:

```text
<Game>\Chameleon\Binaries\Win64\ue4ss\Mods\
└── ObservationTimeUnlocker\
    └── Scripts\
        ├── config_defaults.lua
        ├── config.lua              # created on first launch
        ├── main.lua
        └── otu_session.lua
```

---

## Verify it is running

Look for lines tagged `[ObservationTimeUnlocker]` in
`<Game>\Chameleon\Binaries\Win64\ue4ss\UE4SS.log`:

```text
[ObservationTimeUnlocker] v1.0.1 loaded (target=0, session=private-only); hooks install when the world is available
[ObservationTimeUnlocker] Chicken hunter wait 45 -> 0 (private session with mods permitted)
[ObservationTimeUnlocker] Chicken hunter wait restored to 45 (not Chicken mode)
```

The first line appears when the script loads, **before** the hooks are installed,
and says nothing about whether the timer was applied. The second appears when the
engine accepted the new value (`45` is the original; yours will differ). The third
appears when the mod put the original value back after leaving the target state.

If there are no lines, or something does not work:

- the mod is not enabled in `mods.txt`, or sits in the wrong folder;
- you are not the host, are not in Chicken, or the session is public / mods-blocked —
  that is intended behaviour, not a failure;
- the log shows `hook unavailable ...` — the game did not find the Blueprint
  function (usually after a patch); `Update failed: ...` — a property write or read
  failed;
- set `debug_log = true` in `config.lua` and the mod will log **why** it skipped
  the round (`not applying: not Chicken mode`,
  `not applying: session is not private`, …) and what happened with the rollback.

---

## Configuration

Edit only `Scripts/config.lua`; it is **not** overwritten on update. A fresh
archive does not contain it, so the mod creates it on first launch. Shipped
defaults live in `config_defaults.lua`, which is replaced on update — put personal
settings in `config.lua`. The file is read once when the script loads: edits
(including `enabled = false`) apply after a game restart or a mod reload, not live.

```lua
-- Mod/ObservationTimeUnlocker/Scripts/config.lua
return {
    target_wait = 3,   -- shorter pause instead of removing it
    debug_log = true,
}
```

| Key | Default | Effect |
| --- | --- | --- |
| `enabled` | `true` | Master switch. `false` stops writing and restoring; takes effect on the next script load |
| `target_wait` | `0` | Seconds written to `ChickenHunterWait`, `0`–`3600`. `0` removes the pause, `3` shortens it, a value above the original lengthens it |
| `require_private_session` | `true` | Require a private, mods-allowed session. `false` removes that check |
| `allow_unverified_session` | `false` | Allow offline play where the session could not be inspected at all (no online session or subsystem) and the net mode is confirmed `NM_Standalone`. Listen hosts, dedicated servers, clients and an unknown mode are skipped: a LAN host cannot be told apart from an online one; does not open public or mods-blocked lobbies |
| `restore_on_exit` | `true` | Restore the original value when the lobby stops qualifying. `false` drops the record and leaves the shortened value until the game itself (new world or GameMode default) or another writer changes it |
| `debug_log` | `false` | Verbose policy logging |

Full reference with validation rules: [docs/CONFIG.en.md](docs/CONFIG.en.md).
`target_wait` must be a finite number from `0` to `3600` inclusive; negative
values, `NaN`, infinity and values above `3600` fall back to `0` with a log
warning instead of writing an invalid timer. Build 4.4.0 stores the wait in
whole seconds, so the mod rounds fractional targets down.

---

## How it works

1. The mod hooks `GameTimerClear` on `BP_GameMode_cLeon_C` — the game calls it
   **before** the Chicken start graph copies `ChickenHunterWait` into
   `CurrentTimer`.
2. It then checks: we have authority, the class is the expected one, the mode is
   `Chicken` (`GameMode == 3`), and the session satisfies the configured policy.
   The default policy checks privacy, crossplay, and the `SearchTag_37` marker.
3. It converts the target to whole seconds for an integer timer, writes it, and
   records the exact value read from the engine.
4. It remembers the original value and the GameMode object address. On the first
   hook that sees the conditions no longer hold, it restores the original — but
   only while the field still holds the value the mod wrote, and only after a
   successful read-back.

Timer ownership does not end with the round: while the lobby qualifies the mod
re-applies the value on every eligible hook, so the shortened timer stays between
rounds and the next round also starts without the wait. The original comes back
when the mode or the session stops qualifying. A map change is not a restore:
the old world's record is dropped and the mod applies the timer again in the new
world. If a restore fails, the rollback record is kept and the attempt is retried
on the next eligible hook.

Every Blueprint fact (property name, `GameTimerClear` ordering, `IsPrivate` /
`SessionTag` layout, `SearchTag_37` semantics) and the complete hook list:
[docs/HOW-IT-WORKS.md](docs/HOW-IT-WORKS.md).

---

## Policy: private lobbies only

The default policy requires a private session that permits mods.
`IsPrivate = false`, `CrossPlay = true`, and the `SearchTag_37` marker each
disqualify the lobby. An unreadable policy check also prevents the change.
`require_private_session = false` explicitly disables the session policy.
Decisions are visible in `debug_log`
(`not applying: ...`, `unverified standalone session accepted: ...`).

The timer is server state, and changing it in a public lobby changes the game for
other people. For offline play where the session cannot be inspected,
`allow_unverified_session = true` is an explicit opt-in — use it only in trusted
games. The option accepts only a session that could not be inspected **at all**,
and only when the net mode is confirmed `NM_Standalone` (`NetMode = 0`). It does
not accept a listen host (`NetMode = 2`): that only proves this machine is the
host, which is equally true of a LAN game and an online lobby, and Unreal exposes
no reliable LAN flag in that state. Clients, dedicated servers and an unreadable
mode are skipped too; if denial evidence was read in the session, the option does
not help and does not open a public lobby.

---

## Limitations

- The default policy skips public, crossplay, and mods-blocked lobbies.
- No effect on clients; the timer is server-authoritative.
- Does not change a countdown that already started: the value is written before
  the hunt begins.
- Does not restore at round end: the shortened timer stays between rounds in a
  qualifying lobby, and the original returns when the lobby stops qualifying.
- Edits to `config.lua` and `enabled = false` apply on the next script load; a
  disabled script does not restore an already-shortened timer.
- A game patch can change Blueprint hooks or properties. Check the log for
  `hook unavailable`, a missing property, or a rejected write.
- Offline play in `NM_Standalone` needs `allow_unverified_session = true`; the
  option does not open a LAN listen host (it cannot be told apart from an online
  lobby) or a public lobby.
- On a non-ANSI Windows path (Cyrillic or CJK in the profile, Steam library or
  game folder) the mod works, but `Scripts/config.lua` may not be created
  automatically — the mod then runs on the built-in values and the file can be
  created by hand.

Detailed version: [docs/LIMITATIONS.en.md](docs/LIMITATIONS.en.md).

---

## Compatibility

- **SizeScoreMod** and **WhistleMinimap** are optional. This mod ships its own
  Lua helper and was tested by itself.
- **Mods that also write `ChickenHunterWait`** — possible conflict: the last writer
  wins, and this mod re-applies its value on every eligible hook. Do not run two
  mods that control the same timer.
- The host writes the server-side timer. Client behaviour was outside the
  multiplayer lobby checks.

---

## Uninstall

By hand: delete the `Mods\ObservationTimeUnlocker` folder and remove the
`ObservationTimeUnlocker : N` line from `mods.txt`. Do not remove the UE4SS files
themselves — other mods need them. If the folder came from a mod-manager install,
it may contain `enabled.txt`: then a `: 0` entry in `mods.txt` will not disable
the mod — delete the folder or at least that file.

From a repository checkout:

```powershell
.\Install-ObservationTimeUnlocker.ps1 -Uninstall
```

The installer removes the folder and leaves `ObservationTimeUnlocker : 0` in
`mods.txt`, keeping your `config.lua` next to it as
`ObservationTimeUnlocker.config.lua.bak`.

---

## Verification status

- **In-game checks.** In two private Chicken lobbies on game build `26941972`,
  `target_wait = 2.9` changed the wait from 10 to 2 seconds when mods were
  allowed. The mod skipped the write with crossplay enabled.
- **Automated checks.** Lua 5.4 behaviour tests, temporary installer scenarios,
  both package formats, and an offline publisher self-test.
  See [docs/TESTING.md](docs/TESTING.md).
- **Remaining coverage.** A complete round, standalone play, and a mod-manager
  installation still need in-game verification.

---

## Build and test

The full test gate was run on Windows with Python 3.12.

```powershell
python -m pip install -r tools/requirements.txt   # lupa, to run the Lua spec
python tests\run_tests.py                          # full local gate
python tests\run_tests.py --only spec              # behaviour spec only
python tools\build_release.py                      # dist\ObservationTimeUnlocker-v1.0.1.zip
python tools\build_release.py --check              # verify the archive against sources
```

The archive is reproducible: fixed timestamps, sorted entries, normalised modes,
so one commit always yields the same bytes. `SHA256SUMS.txt` is written next to it.

---

## Repository layout

```text
.
├── Mod/ObservationTimeUnlocker/   # mod sources
│   ├── enabled.txt               # marker for the Thunderstore package (not in the release ZIP)
│   └── Scripts/
│       ├── main.lua               # hooks, policy, timer writes
│       ├── otu_session.lua        # session privacy, hook installer
│       ├── config_defaults.lua    # shipped defaults (overwritten on update)
│       └── config.lua             # template for your overrides (created on first launch)
├── legacy/v0.1-prototype/         # first prototype, kept for history only
├── docs/                          # install, config, internals, testing, releasing
├── tools/                         # archive builder, lint, requirements
├── tests/                         # UE4SS mock, spec, runner
├── dist/                          # local build output (git-ignored)
└── Install-ObservationTimeUnlocker.ps1   # repository checkout only
```

---

## Documentation languages

| Document | Русский | English | 中文 |
| --- | --- | --- | --- |
| Overview | [README.md](README.md) | **README.en.md** | [README.zh-CN.md](README.zh-CN.md) |
| Install | [docs/INSTALL.md](docs/INSTALL.md) | [docs/INSTALL.en.md](docs/INSTALL.en.md) | [docs/INSTALL.zh-CN.md](docs/INSTALL.zh-CN.md) |
| Configuration | [docs/CONFIG.md](docs/CONFIG.md) | [docs/CONFIG.en.md](docs/CONFIG.en.md) | [docs/CONFIG.zh-CN.md](docs/CONFIG.zh-CN.md) |
| Limitations | [docs/LIMITATIONS.md](docs/LIMITATIONS.md) | [docs/LIMITATIONS.en.md](docs/LIMITATIONS.en.md) | [docs/LIMITATIONS.zh-CN.md](docs/LIMITATIONS.zh-CN.md) |

Player documentation exists in all three languages. Maintainer documentation
([HOW-IT-WORKS](docs/HOW-IT-WORKS.md), [TESTING](docs/TESTING.md),
[RELEASING](docs/RELEASING.md)) is Russian only for now; its commands and log excerpts are
language-neutral and the code comments are English. When translating, keep the same section
structure: `tools/lint_lua.py` verifies that every language version exists and that the
README language switchers stay consistent.

---

## License and credits

Code is [MIT](LICENSE).

- [UE4SS](https://github.com/UE4SS-RE/RE-UE4SS) — the loader; only its public Lua
  APIs are used here.
- [SizeScoreMod](https://github.com/Nirok85/SizeScoreMod) — the game inspection
  this mod builds on, and the packaging conventions it follows.
- MECCHA CHAMELEON and its developers are not affiliated with this project; no
  game files are distributed here.

### AI disclosure

The mod and repository were originally built by an AI agent (DeepSeek Harness,
`deepseek-flash` model) working with the human author, who set the task and
reviews the result: code structure, documentation, tests, installer and release
preparation were produced by the agent; the original idea, game access and
acceptance are the human's. OpenAI Codex contributed fixes, lobby testing and
documentation updates for v1.0.1. Blueprint facts come from the inspection done for
`SizeScoreMod`. Every automated check is reproducible with the commands in
[Build and test](#build-and-test).
