# Installation

**Languages:** [Русский](INSTALL.md) · **English** · [中文](INSTALL.zh-CN.md)

## What you need first

| Component | How to check |
| --- | --- |
| MECCHA CHAMELEON | the `<Steam>\steamapps\common\MECCHA CHAMELEON` folder exists |
| UE4SS 4.0.0 | `<Game>\Chameleon\Binaries\Win64\ue4ss\UE4SS.dll` |
| UE4SS loader proxy | one of `dwmapi.dll`, `winmm.dll`, `xinput1_3.dll` next to `PenguinHotel-Win64-Shipping.exe` |

Without `UE4SS.dll` there is no point installing the mod: it will never load. Installing
UE4SS itself is out of scope for this repository.

Exact path to the mods folder:

```text
<Game>\Chameleon\Binaries\Win64\ue4ss\Mods\
```

In UE4SS 4.x the `Mods` folder lives **inside** `ue4ss`, not next to `UE4SS.dll`. If your
layout is `Win64\Mods`, put the mod where `mods.txt` actually is.

The release archive contains `INSTALL.txt` with a short version of these steps, so you can
install without opening the repository.

## Option 1: installer

Download the release, extract the archive, open PowerShell in the folder that contains
`Install-ObservationTimeUnlocker.ps1`:

```powershell
# auto-detect the game
.\Install-ObservationTimeUnlocker.ps1

# if several copies are installed, or detection fails
.\Install-ObservationTimeUnlocker.ps1 -GameDir 'D:\SteamLibrary\steamapps\common\MECCHA CHAMELEON'
```

What the installer does:

1. Finds Steam libraries through the registry and `steamapps\libraryfolders.vdf`.
2. Picks a game copy that already has UE4SS (and warns when several qualify).
3. Refuses to run while the game is running, because loaded files cannot be replaced.
4. Checks `UE4SS.dll` and the loader proxy, and warns about a version mismatch.
5. Copies `Mod\ObservationTimeUnlocker` (from a checkout) or `ObservationTimeUnlocker`
   (from the archive) into `Mods\`.
6. Backs up `mods.txt` to `mods.txt.ObservationTimeUnlocker.bak` and adds
   `ObservationTimeUnlocker : 1`.

If PowerShell policy blocks the script:

```powershell
powershell -ExecutionPolicy Bypass -File .\Install-ObservationTimeUnlocker.ps1
```

## Option 2: manual

1. Close the game.
2. Extract the `ObservationTimeUnlocker` folder from the archive into
   `<Game>\Chameleon\Binaries\Win64\ue4ss\Mods\`.
3. Open `Mods\mods.txt` and add a line:

   ```text
   ObservationTimeUnlocker : 1
   ```

   `1` enables the mod, `0` disables it. Placing the line before the
   `; Built-in keybinds, do not move up!` comment matches how other mods do it.
4. Save the file without a byte-order mark; any editor other than the oldest Notepad works.

Example `mods.txt` with several mods:

```text
WhistleMinimap : 1
ObservationTimeUnlocker : 1

; Built-in keybinds, do not move up!
Keybinds : 1
```

Line order does not matter, but the mod name is case-sensitive and must match the folder name.

Expected result:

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

## After installing

1. Launch the game.
2. Open `<Game>\Chameleon\Binaries\Win64\ue4ss\UE4SS.log`.
3. Look for `[ObservationTimeUnlocker] v1.0.0 loaded`.
4. Create a **private** lobby that allows mods, pick **Chicken**, and start a round.
5. The log should show the timer being zeroed, and the hunt should begin immediately.

## If it does not work

| Symptom | Cause and fix |
| --- | --- |
| No mod lines in the log at all | The mod is not enabled in `mods.txt`, the folder name does not match, or it sits in the wrong `Mods` |
| Only `loaded`, no zeroing line | You are not the host, the mode is not Chicken, or the session is public / mods-blocked. Set `debug_log = true` and the mod will log the reason |
| `hook unavailable ...` | The game did not expose the Blueprint function: a different game build after a patch. Attach the log to an issue |
| `Update failed: ...` | The game rejected the value (field protected or renamed). Attach the log to an issue |
| The installer cannot find the game | Pass `-GameDir '<path to the game folder>'` |
| The installer says the game is running | Close the game completely, including any `PenguinHotel-Win64-Shipping` process |
| `Access denied` while copying | The game still holds the files, or the game folder is protected. Close the game and, if needed, run PowerShell as administrator |
| The mod worked, stopped after a patch | Blueprint property names may have changed. Check `UE4SS.log`, update the mod, or open an issue |

## Multiple game copies

Some players have two installs (for example one on `C:` and one in a library on `D:`) and only
one of them has UE4SS. The installer prefers the copy that has both `UE4SS.dll` and an active
loader proxy; if several qualify it lists them and takes the first. Pick explicitly with:

```powershell
.\Install-ObservationTimeUnlocker.ps1 -GameDir '<the copy you launch>'
```

The mod must be installed in the copy you actually start.

## Uninstall

```powershell
.\Install-ObservationTimeUnlocker.ps1 -Uninstall
```

The installer keeps your `config.lua` next to the mod folder as
`ObservationTimeUnlocker.config.lua.bak` and leaves `ObservationTimeUnlocker : 0` in
`mods.txt`, so the mod does not come back enabled if the folder reappears.

By hand: delete the `Mods\ObservationTimeUnlocker` folder and remove the
`ObservationTimeUnlocker : N` line from `mods.txt`.

**Do not delete** `UE4SS.dll`, the loader proxy, `mods.txt`, or the `shared` folder — they
belong to the loader and to other mods.
