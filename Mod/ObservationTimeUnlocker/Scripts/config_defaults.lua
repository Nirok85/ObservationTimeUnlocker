-- ObservationTimeUnlocker shipped defaults.
--
-- THIS FILE IS OVERWRITTEN ON EVERY MOD UPDATE. Do not edit it for personal
-- settings: put your overrides in config.lua instead, which is preserved.
--
-- See docs/CONFIG.md for the full reference.

return {
    -- Master switch. Read once when the script loads: set it to false and
    -- restart the game (or reload the mod) to disable it. A script that is
    -- disabled on load never writes, so it has nothing to restore.
    enabled = true,

    -- Value written into BP_GameMode_cLeon_C.ChickenHunterWait, in seconds.
    -- Zero removes the wait; a value below the original shortens it, and a value
    -- above the original lengthens it. Use a finite number from 0 to 3600.
    -- An integer timer uses whole seconds, rounding a fractional target down.
    target_wait = 0,

    -- Fail closed: only act on the host of a private session that permits mods.
    -- Public lobbies and "no mods" sessions are left untouched.
    require_private_session = true,

    -- Opt in ONLY for offline (standalone) play where the online session cannot
    -- be inspected at all (no session subsystem, no session, no settings). The
    -- world must also report ENetMode 0 (NM_Standalone): a listen-server host
    -- cannot be confirmed as a LAN game (the same mode is used by online
    -- lobbies), so it is skipped, as are clients, dedicated servers and an
    -- unreadable mode. It never accepts a lobby that reported a readable denial
    -- (not private, or the SearchTag_37 "no mods" marker).
    allow_unverified_session = false,

    -- Put the original wait back when the next readable hook sees a state that
    -- no longer qualifies (left Chicken mode, left the private lobby, GameState
    -- lost). The shortened value is kept between rounds while the lobby still
    -- qualifies, so the next round also starts without the wait.
    restore_on_exit = true,

    -- Extra diagnostics in UE4SS.log (policy decisions, external timer edits).
    debug_log = false,
}
