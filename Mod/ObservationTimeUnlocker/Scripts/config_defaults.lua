-- ObservationTimeUnlocker shipped defaults.
--
-- THIS FILE IS OVERWRITTEN ON EVERY MOD UPDATE. Do not edit it for personal
-- settings: put your overrides in config.lua instead, which is preserved.
--
-- See docs/CONFIG.md for the full reference.

return {
    -- Master switch. When false the mod restores the original timer and stops
    -- writing, so it can be turned off without removing files.
    enabled = true,

    -- Value written into BP_GameMode_cLeon_C.ChickenHunterWait, in seconds.
    -- 0 removes the wait entirely; a small positive number only shortens it.
    target_wait = 0,

    -- Fail closed: only act on the host of a private session that permits mods.
    -- Public lobbies and "no mods" sessions are left untouched.
    require_private_session = true,

    -- Opt in ONLY for offline/LAN play where the online session cannot be
    -- inspected at all. Never enable this for public lobbies: the mod would
    -- then change someone else's round.
    allow_unverified_session = false,

    -- Put the original wait back when the round leaves Chicken mode or the
    -- session stops qualifying.
    restore_on_exit = true,

    -- Extra diagnostics in UE4SS.log (policy decisions, external timer edits).
    debug_log = false,
}
