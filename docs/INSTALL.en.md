# Installation

**Languages:** [Русский](INSTALL.md) · **English** · [中文](INSTALL.zh-CN.md)

## What you need first

| Component | How to check |
| --- | --- |
| MECCHA CHAMELEON | the `<Steam>\steamapps\common\MECCHA CHAMELEON` folder exists |
| UE4SS 4.0.0 | `<Game>\Chameleon\Binaries\Win64\ue4ss\UE4SS.dll` |
| UE4SS loader proxy | one of `dwmapi.dll`, `winmm.dll`, `xinput1_3.dll` next to `PenguinHotel-Win64-Shipping.exe` |

Without `UE4SS.dll` there is no point installing the mod: it will never load.
Installing UE4SS itself is out of scope for this repository.

Exact path to the mods folder:

```text
<Game>\Chameleon\Binaries\Win64\ue4ss\Mods\
```

In UE4SS 4.x the `Mods` folder lives **inside** `ue4ss`, not next to `UE4SS.dll`.
If your layout is `Win64\Mods`, put the mod where `mods.txt` actually is.

The release archive contains `INSTALL.txt` with a short version of these steps, so
you can install without opening the repository.

## Install from the release archive

1. Close the game.
2. Extract the archive. It contains `INSTALL.txt`, `LICENSE` and the
   `ObservationTimeUnlocker` folder with three files under `Scripts\`.
3. Copy the `ObservationTimeUnlocker` folder into
   `<Game>\Chameleon\Binaries\Win64\ue4ss\Mods\`.
4. Open `Mods\mods.txt` and add a line:

   ```text
   ObservationTimeUnlocker : 1
   ```

   Placing the line before the `; Built-in keybinds, do not move up!` comment
   matches how other mods do it.
5. Save the file in ordinary encoding without a BOM; any editor other than the
   oldest Notepad works.

Example `mods.txt` with several mods:

```text
WhistleMinimap : 1
ObservationTimeUnlocker : 1

; Built-in keybinds, do not move up!
Keybinds : 1
```

Line order does not matter, but the mod name is case-sensitive and must match the
folder name.

Expected result:

```text
<Game>\Chameleon\Binaries\Win64\ue4ss\Mods\
└── ObservationTimeUnlocker\
    └── Scripts\
        ├── config_defaults.lua
        ├── config.lua              # created on first launch
        ├── main.lua
        └── otu_session.lua
```

The archive contains no `enabled.txt` and no `Scripts/config.lua`: for a manual
install the only activation is the `ObservationTimeUnlocker : 1` line in
`mods.txt`, and the mod creates `config.lua` itself on first launch.

## How to enable and disable

- **Enable.** For a release-archive install, only the
  `ObservationTimeUnlocker : 1` line in `mods.txt` activates the mod. Such an
  install has no other activation path.
- **Disable.** Set `ObservationTimeUnlocker : 0` (or delete the line); the folder
  can stay. A folder copied from the archive has no `enabled.txt`, so `: 0` really
  disables the mod.
- **Important about `enabled.txt`.** If the mod folder came from a mod manager and
  contains `enabled.txt`, UE4SS loads the mod regardless of `mods.txt`: a `: 0`
  entry will not stop it. Delete the folder or that file.
- **Thunderstore / mod manager.** The manager controls enabling and disabling: it
  creates and removes `enabled.txt` itself. Do not edit `mods.txt` for that kind of
  install.

## After installing

1. Launch the game.
2. Open `<Game>\Chameleon\Binaries\Win64\ue4ss\UE4SS.log`.
3. Look for `[ObservationTimeUnlocker] v1.0.1 loaded` — this only means the script
   started, before the hooks are installed; the line itself does not prove the
   timer was applied.
4. Create a **private** lobby that allows mods, pick **Chicken**, and start a round.
5. The log should show a line like
   `Chicken hunter wait N -> 0 (private session with mods permitted)`, and the hunt
   should begin immediately.

## If it does not work

| Symptom | Cause and fix |
| --- | --- |
| No mod lines in the log at all | The mod is not enabled in `mods.txt`, the folder name does not match, or it sits in the wrong `Mods` |
| Only `loaded`, no line about changing the timer | You are not the host, the mode is not Chicken, or the session is public / mods-blocked. Set `debug_log = true` and the mod will log the reason (`not applying: ...`) |
| `hook unavailable ...` in the log | The game did not find the Blueprint function: a different game build after a patch. Attach the log to an issue |
| `Update failed: ...` in the log | A property write or read failed (the field is protected or renamed). The write is retried on later hooks; if it keeps failing, attach the log to an issue |
| `ChickenHunterWait is missing or unreadable ...` | The field was not found or cannot be read. Usually a game patch; attach the log to an issue |
| The timer did not change although the lobby qualifies | Another mod may also write `ChickenHunterWait`: the last writer wins. Do not run two mods that control the same timer |
| The installer cannot find the game | The installer exists only in a repository checkout. Pass `-GameDir '<path to the game folder>'` |
| The installer says the game is running | Close the game completely, including any `PenguinHotel-Win64-Shipping` process |
| `Access denied` while copying | The game still holds the files, or the game folder is protected. Close the game and, if needed, run PowerShell as administrator |
| The mod worked, stopped after a patch | Blueprint property names may have changed. Check `UE4SS.log`, update the mod, or open an issue |

## Install from a repository checkout (installer)

The installer is not part of the release archive: it is meant for a repository
checkout, where `Mod\ObservationTimeUnlocker` sits next to
`Install-ObservationTimeUnlocker.ps1`. Run it from the checkout root:

```powershell
# auto-detect the game
.\Install-ObservationTimeUnlocker.ps1

# if several copies are installed, or detection fails
.\Install-ObservationTimeUnlocker.ps1 -GameDir 'D:\SteamLibrary\steamapps\common\MECCHA CHAMELEON'
```

What the installer does:

1. Finds Steam libraries through the registry and `steamapps\libraryfolders.vdf`.
2. Picks a game copy that already has UE4SS (and warns when several qualify).
3. Refuses to run while the game is running, because loaded files cannot be
   replaced.
4. Checks `UE4SS.dll` and the loader proxy.
5. Copies `Mod\ObservationTimeUnlocker` into `Mods\`, preserving your
   `Scripts\config.lua` on update.
6. Backs up `mods.txt` and adds `ObservationTimeUnlocker : 1`.

If PowerShell policy blocks the script:

```powershell
powershell -ExecutionPolicy Bypass -File .\Install-ObservationTimeUnlocker.ps1
```

## Multiple game copies

Some players have two installs (for example one on `C:` and one in a library on
`D:`) and only one of them has UE4SS. The installer prefers the copy that has both
`UE4SS.dll` and an active loader proxy; if several qualify it lists them and takes
the first. Pick explicitly with:

```powershell
.\Install-ObservationTimeUnlocker.ps1 -GameDir '<the copy you launch>'
```

The mod must be installed in the copy you actually start.

## Uninstall

By hand: delete the `Mods\ObservationTimeUnlocker` folder and remove the
`ObservationTimeUnlocker : N` line from `mods.txt`. If the folder came from a mod
manager, do not forget `enabled.txt`: while it exists the mod loads regardless of
`mods.txt`.

From a repository checkout:

```powershell
.\Install-ObservationTimeUnlocker.ps1 -Uninstall
```

The installer keeps your `config.lua` next to the mod folder as
`ObservationTimeUnlocker.config.lua.bak` and, if that folder has a `mods.txt`,
leaves `ObservationTimeUnlocker : 0` in it. It uses the Mods layout that actually
contains the mod and edits the `mods.txt` in that same folder. If both layouts
contain a copy, it changes nothing, reports both paths and asks for the target:
`-ModsDir '<path to the Mods folder>'`.

**Do not delete** `UE4SS.dll`, the loader proxy, `mods.txt`, or the `shared` folder
— they belong to the loader and to other mods.
