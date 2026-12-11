# ObservationTimeUnlocker — no hunter wait in Chicken mode

A mod for **MECCHA CHAMELEON** (Unreal Engine 5.6, [UE4SS](https://github.com/UE4SS-RE/RE-UE4SS) 4.0.0).

In Chicken mode the game holds the hunter for a delay stored in
`BP_GameMode_cLeon_C.ChickenHunterWait`. The mod writes `0` into that property
**on the host of a private session that permits mods**, so the round starts with
no wait, and puts the original value back as soon as the round leaves that state.

```
vanilla:      [ loading ] -> [ hunter wait ] -> hunt
with the mod: [ loading ] -----------------------> hunt
```

> **Who this is for.** Private games with friends and practice sessions where the
> opening pause is just dead time. It gives no advantage in fair play: it does
> nothing in public lobbies or in sessions tagged as not allowing mods, it does
> not change scoring, and it does not make hunters stronger.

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
2. Download `ObservationTimeUnlocker-v1.0.0.zip` from the
   [releases page](https://github.com/Nirok85/ObservationTimeUnlocker/releases).
3. Extract the `ObservationTimeUnlocker` folder into
   `<Game>\Chameleon\Binaries\Win64\ue4ss\Mods\`.
4. Add this line to `mods.txt` in the same folder:

   ```text
   ObservationTimeUnlocker : 1
   ```

5. Launch the game and check `ue4ss\UE4SS.log` (see [Verify](#verify-it-is-running)).

Or let the bundled installer do steps 3–4 (it finds the game through Steam and
backs up `mods.txt`):

```powershell
.\Install-ObservationTimeUnlocker.ps1
```

---

## What the mod does

| Situation | Behaviour |
| --- | --- |
| Chicken round loading, you host a private mods-allowed session | `ChickenHunterWait` becomes `0` |
| Public session, or the "no mods" tag is set | leaves the timer alone |
| Mode is not Chicken | leaves the timer alone |
| You are a client, not the host | leaves the timer alone |
| Leaving Chicken, changing map, session stops qualifying | restores the original value if the field still holds the mod's `0` |
| Something else changed the field (lobby UI, map settings) | does not overwrite it — the newer value wins |
| Blueprint hooks not ready yet on map load | applies early through `RegisterInitGameStatePostHook`, then retries hook installation |

Everything above is configurable in
[`Scripts/config.lua`](Mod/ObservationTimeUnlocker/Scripts/config.lua) without
editing code: see [Configuration](#configuration) and [docs/CONFIG.en.md](docs/CONFIG.en.md).

---

## Requirements

| Component | Version | Notes |
| --- | --- | --- |
| Game | MECCHA CHAMELEON, Steam AppID `4704690` | UE 5.6 |
| Loader | **UE4SS 4.0.0**, commit `30afe5ff` | validated against this build |
| Mod | this repository, v1.0.0 | Lua only, no `.dll` |

This is a plain Lua mod: without UE4SS it never loads. Other loader builds will
most likely work — only stable Lua APIs are used — but 4.0.0 is what was
validated.

UE4SS itself is not bundled. You need `UE4SS.dll` under
`<Game>\Chameleon\Binaries\Win64\ue4ss\` and a loader proxy (`dwmapi.dll`,
`winmm.dll` or `xinput1_3.dll`) next to `PenguinHotel-Win64-Shipping.exe`.

---

## Install

Full walkthrough, manual install both ways, multiple game copies and install
troubleshooting: [docs/INSTALL.en.md](docs/INSTALL.en.md).

```powershell
# auto-detect the game
.\Install-ObservationTimeUnlocker.ps1

# when several copies are installed
.\Install-ObservationTimeUnlocker.ps1 -GameDir 'D:\SteamLibrary\steamapps\common\MECCHA CHAMELEON'
```

Manual install: copy `ObservationTimeUnlocker/` into `ue4ss\Mods\` and add
`ObservationTimeUnlocker : 1` to `ue4ss\Mods\mods.txt`.

**Thunderstore (mod manager).** The mod is published in the
[MECCHA CHAMELEON community](https://thunderstore.io/c/meccha-chameleon/):
[`goodteam/ObservationTimeUnlocker`](https://thunderstore.io/c/meccha-chameleon/p/goodteam/ObservationTimeUnlocker/).
Install it through Thunderstore Mod Manager / r2modman; the `MecchaChameleon_UE4SS`
loader is pulled in as a dependency. Build and publishing: [docs/THUNDERSTORE.md](docs/THUNDERSTORE.md).

```text
<Game>\Chameleon\Binaries\Win64\ue4ss\Mods\
└── ObservationTimeUnlocker\
    ├── enabled.txt
    └── Scripts\
        ├── config.lua
        ├── config_defaults.lua
        ├── main.lua
        └── otu_session.lua
```

---

## Verify it is running

Look for lines tagged `[ObservationTimeUnlocker]` in
`<Game>\Chameleon\Binaries\Win64\ue4ss\UE4SS.log`:

```text
[ObservationTimeUnlocker] v1.0.0 loaded (target=0, session=private-only)
[ObservationTimeUnlocker] Chicken hunter wait 45 -> 0 (private session with mods permitted)
```

The first appears on load, the second when the timer is actually zeroed (`45` is
whatever the game used; yours will differ).

No lines at all?

- the mod is not enabled in `mods.txt`, or sits in the wrong folder;
- you are not the host, are not in Chicken, or the session is public / mods-blocked —
  that is intended behaviour, not a failure;
- set `debug_log = true` in `config.lua` and the mod will log **why** it skipped
  the round (`not applying: not Chicken mode`, `session is not private`, …).

---

## Configuration

Edit only `Scripts/config.lua`; it survives updates. Shipped defaults live in
`config_defaults.lua`, which is replaced on update — put personal settings in
`config.lua`.

```lua
-- Mod/ObservationTimeUnlocker/Scripts/config.lua
return {
    target_wait = 3,   -- shorten instead of removing the pause
    debug_log = true,
}
```

| Key | Default | Effect |
| --- | --- | --- |
| `enabled` | `true` | Master switch. `false` restores the timer and stops writing |
| `target_wait` | `0` | Value written to `ChickenHunterWait`, seconds. `0` removes the pause |
| `require_private_session` | `true` | Require a private, mods-allowed session |
| `allow_unverified_session` | `false` | Allow offline/LAN play where the session cannot be inspected. Trusted use only |
| `restore_on_exit` | `true` | Restore the original value when the round leaves the target state |
| `debug_log` | `false` | Verbose policy logging |

Full reference with validation rules: [docs/CONFIG.en.md](docs/CONFIG.en.md). Invalid
`target_wait` values (negative, non-numeric, NaN) fall back to `0` with a log
warning instead of writing garbage into a game timer.

---

## How it works

1. The mod hooks `GameTimerClear` on `BP_GameMode_cLeon_C` — the game calls it
   **before** the Chicken start graph copies `ChickenHunterWait` into
   `CurrentTimer`.
2. It then checks: we have authority, the class is the expected one, the mode is
   `Chicken` (`GameMode == 3`), and the session is private without `SearchTag_37`.
3. It writes `0` and reads the property back to confirm the engine accepted it.
4. It remembers the original value and the GameMode address, and restores the
   original when the round leaves the target state — but only while the field
   still holds the value the mod wrote.

Every Blueprint fact (property name, `GameTimerClear` ordering, `IsPrivate` /
`SessionTag` layout, `SearchTag_37` semantics) and the complete hook list:
[docs/HOW-IT-WORKS.md](docs/HOW-IT-WORKS.md).

---

## Policy: private lobbies only

The mod deliberately acts **only on the host of a private session that permits
mods** and stays silent otherwise. The gate fails closed: "could not verify" is
never treated as "allowed". If the session subsystem is unavailable or the
reflection layout does not match, nothing happens.

The timer is server state, and changing it in a public lobby changes the game for
other people. For offline or LAN play where the session cannot be inspected,
`allow_unverified_session = true` is an explicit opt-in — use it only in trusted
games.

---

## Limitations

- No effect in public lobbies or sessions tagged "no mods" — by design.
- No effect on clients; the timer is server-authoritative.
- Does not change a countdown that already started: the value is written before
  the hunt begins.
- A game patch can rename the Blueprint properties; the mod then simply stops
  applying (the log shows the hooks did not install).
- Offline and LAN need `allow_unverified_session = true`.

Detailed version: [docs/LIMITATIONS.en.md](docs/LIMITATIONS.en.md).

---

## Compatibility

- **SizeScoreMod** — compatible. This mod used to ship inside it as
  `Mods/ObservationTimeUnlocker`; version 1.0.0 here no longer needs its
  `shared/MecchaSession` library and works alone or alongside it.
- **WhistleMinimap** and other UE4SS mods — no conflicts; this mod does not touch
  foreign `mods.txt` entries or global names.
- **Vanilla clients** — the timer starts immediately for them too, because the
  value changes on the server and replicates as ordinary round state.

---

## Uninstall

```powershell
.\Install-ObservationTimeUnlocker.ps1 -Uninstall
```

Or delete `Mods\ObservationTimeUnlocker` and remove the
`ObservationTimeUnlocker : N` line from `mods.txt`. Do not remove the UE4SS files
themselves — other mods need them.

---

## Verification status

Honest scope of what has been checked:

- **Automated.** 84 checks run the real `main.lua` against a UE4SS mock: privacy,
  `SearchTag_37`, mode, authority, apply/restore, failure paths, broken
  properties, hook retry, config validation. See [docs/TESTING.md](docs/TESTING.md).
- **Cross-checked with the game.** Class and property names, `GameTimerClear`
  ordering and `SearchTag_37` semantics come from inspection of the cooked game
  build done while developing `SizeScoreMod` (Steam build `26941972`).
- **Installer.** Install and uninstall were exercised against a temporary tree
  that imitates a game folder.
- **Not verified.** This exact build has not been played in a live round by this
  repository's author. There is a five-step manual checklist in
  [docs/TESTING.md](docs/TESTING.md#ручная-проверка-в-игре); attach your `UE4SS.log`
  to an issue if anything misbehaves.

---

## Build and test

Python 3.9+.

```powershell
python -m pip install -r tools/requirements.txt   # lupa, to run the Lua spec
python tests\run_tests.py                          # lint + spec + archive
python tests\run_tests.py --only spec              # behaviour spec only
python tools\build_release.py                      # dist\ObservationTimeUnlocker-v1.0.0.zip
python tools\build_release.py --check              # verify the archive against sources
```

The archive is reproducible: fixed timestamps, sorted entries, normalised modes,
so one commit always yields the same bytes. `SHA256SUMS.txt` is written next to it.

---

## Repository layout

```text
.
├── Mod/ObservationTimeUnlocker/   # exactly what goes into the game
│   ├── enabled.txt
│   └── Scripts/
│       ├── main.lua               # hooks, policy, timer writes
│       ├── otu_session.lua        # session privacy, hook installer
│       ├── config_defaults.lua    # shipped defaults (overwritten on update)
│       └── config.lua             # your overrides (preserved)
├── legacy/v0.1-prototype/         # first prototype, kept for history only
├── docs/                          # install, config, internals, testing, releasing
├── tools/                         # archive builder, lint, requirements
├── tests/                         # UE4SS mock, spec, runner
├── dist/                          # local build output (git-ignored)
└── Install-ObservationTimeUnlocker.ps1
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

The mod and this repository were built by an AI agent (DeepSeek Harness,
`deepseek-flash` model) working with the human author, who set the task and
reviews the result: code structure, documentation, tests, installer and release
preparation were produced by the agent; the original idea, game access and
acceptance are the human's. Blueprint facts come from the inspection done for
`SizeScoreMod`. Every automated check is reproducible with the commands in
[Build and test](#build-and-test).
