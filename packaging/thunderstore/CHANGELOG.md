# Changelog

## 1.0.0

First Thunderstore release.

- Removes the Chicken hunter wait on the host of a private, mods-allowed lobby by
  writing `0` into `BP_GameMode_cLeon_C.ChickenHunterWait` before the game copies
  it into `CurrentTimer`.
- Restores the original value when the round leaves Chicken mode or the session
  stops qualifying, and never overwrites a value changed externally.
- Fails closed: public lobbies, "no mods" sessions, non-Chicken modes and clients
  are left untouched.
- Settings in `Scripts/config.lua`: `target_wait`, `enabled`,
  `require_private_session`, `allow_unverified_session`, `restore_on_exit`,
  `debug_log`.
- Depends on `Thunderstore-MecchaChameleon_UE4SS-1.0.0` for the loader.
