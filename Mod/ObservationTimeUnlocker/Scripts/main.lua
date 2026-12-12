-- ObservationTimeUnlocker - removes the Chicken-mode hunter wait.
--
-- MECCHA CHAMELEON stores the Chicken (hunter) start delay in
-- BP_GameMode_cLeon_C.ChickenHunterWait. The Chicken start graph calls
-- GameTimerClear and only then copies that value into CurrentTimer, so writing
-- the property after GameTimerClear returns shortens the wait instead of being
-- overwritten by it.
--
-- Timing detail that the rest of the code depends on: every hook below is
-- registered with RegisterHook(path, callback) for a /Game/... path, and UE4SS
-- wraps a Blueprint UFunction only as a POST hook, so the callback runs after
-- the UFunction returns. That is early enough, because the value is not copied
-- until the NEXT Blueprint node (see docs/HOW-IT-WORKS.md). If a game update
-- ever moves that copy inside GameTimerClear, the mod would silently stop
-- working - nothing in the log would say so.
--
-- Script hooks are keyed by object names, not by the live UFunction instance,
-- so one registration survives a map change (see Session.HookInstaller).
--
-- This mod writes 0 (configurable) on the HOST of a private session that
-- permits mods, and puts the original value back when the round leaves that
-- state. It never runs on a client: timers are server-authoritative.
--
-- MIT License. Copyright (c) 2026 ObservationTimeUnlocker contributors.

local VERSION = "1.0.1"
local GAMEMODE_CLASS = "BP_GameMode_cLeon_C"
local GAMEMODE_PATH = "/Game/BluePrints/cLeon/BP_GameMode_cLeon.BP_GameMode_cLeon_C"
local GAMESTATE_PATH = "/Game/BluePrints/cLeon/BP_GameState_cLeon.BP_GameState_cLeon_C"
local CHICKEN_MODE = 3
local PROPERTY = "ChickenHunterWait"
local GAMESTATE_PROPERTY = "BP_GameState_cLeon"

-- The timer is a game countdown in seconds. Anything above an hour is a
-- misconfiguration, and an unbounded number can overflow the engine field
-- (OTU-10).
local MAX_TARGET_WAIT = 3600

-- UE4SS does not load scripts with a stable working directory, so derive the
-- mod folder from this file's own path. Mirrors the SizeScoreMod approach.
-- This runs while the file is still loading and `debug` may be unavailable in a
-- locked-down loader, so nothing here is allowed to throw: a raw Lua traceback
-- instead of a readable UE4SS.log line is the only possible outcome otherwise.
local function resolve_mod_root()
    -- The call itself is inside the protected function: `pcall(debug.getinfo,
    -- ...)` would still raise when the whole `debug` library is absent, because
    -- the expression is evaluated before pcall runs.
    local ok, info = pcall(function() return debug.getinfo(1, "S") end)
    local src = ok and type(info) == "table" and info.source or ""
    if type(src) ~= "string" then src = "" end
    if src:sub(1, 1) == "@" then src = src:sub(2) end
    src = src:gsub("/", "\\")
    local root = src:match("^(.*)\\[Ss][Cc][Rr][Ii][Pp][Tt][Ss]\\main%.lua$")
    if root and root ~= "" then return root end
    return "ue4ss\\Mods\\ObservationTimeUnlocker"
end
local MOD_ROOT = resolve_mod_root()

-- Defined before anything else so that every later failure can be reported with
-- the mod's own prefix instead of an unhandled error.
local function log(message)
    -- UE4SS' print already terminates the line; appending "\n" only doubles the
    -- line spacing in UE4SS.log.
    print("[ObservationTimeUnlocker] " .. tostring(message))
end

-- Loads one of the mod's own Lua files.
--
-- UE4SS 4.0.0 installs a custom module searcher at package.searchers[1]: it
-- resolves `require` paths through the C++ filesystem (UTF-8 -> wide) and reads
-- them with a wide-character stream. Stock Lua file functions use the ANSI code
-- page on Windows, so a game, Steam library or profile folder with non-ANSI
-- characters (Cyrillic, CJK, ...) makes dofile()/io.open() fail while `require`
-- keeps working. `require` is therefore tried first, with dofile() kept as a
-- fallback for other loaders and for the offline test harness (OTU-14).
local function load_module(name, path)
    local okRequire, module = pcall(require, name)
    if okRequire and module ~= nil then return true, module, nil end
    local okDofile, fallback = pcall(dofile, path)
    if okDofile then return true, fallback, nil end
    return false, nil, {
        require = tostring(module),
        dofile = tostring(fallback),
    }
end

local function describe_load_error(error)
    if type(error) ~= "table" then return tostring(error) end
    return "require: " .. tostring(error.require) .. " | dofile: " .. tostring(error.dofile)
end

-- A missing or broken helper module must not abort the script with a traceback.
local okSession, Session, sessionError = load_module(
    "otu_session", MOD_ROOT .. "\\Scripts\\otu_session.lua")
if not okSession or type(Session) ~= "table" then
    log("cannot load Scripts/otu_session.lua; the mod stays inactive: "
        .. describe_load_error(sessionError))
    return
end

local function merge_config(dst, src)
    if type(src) ~= "table" then return dst end
    for k, v in pairs(src) do
        if type(v) == "table" and type(dst[k]) == "table" then
            merge_config(dst[k], v)
        else
            dst[k] = v
        end
    end
    return dst
end

-- config_defaults.lua is replaced on update; config.lua is preserved for the
-- user. Both are plain Lua tables, so a syntax error must not take the mod down.
local okDefaults, defaults, defaultsError = load_module(
    "config_defaults", MOD_ROOT .. "\\Scripts\\config_defaults.lua")
local Config = (okDefaults and type(defaults) == "table") and defaults or {}

local CONFIG_PATH = MOD_ROOT .. "\\Scripts\\config.lua"

-- The release archive deliberately does not ship Scripts/config.lua. It used
-- to, which meant unpacking an update over an existing install silently
-- overwrote the user's settings. The file is created here on first launch
-- instead, so neither a manual unpack nor the installer has to be careful with
-- it, and the "your settings survive updates" promise is actually kept.
local CONFIG_TEMPLATE = [[-- ObservationTimeUnlocker user overrides.
--
-- This file is created on first launch and is PRESERVED across mod updates:
-- the release archive does not contain it. Shipped defaults live in
-- config_defaults.lua, which is overwritten on update so new options appear
-- automatically. Any key set here overrides the shipped default.
--
-- Copy a key from config_defaults.lua into the table below and edit it:
--
-- return {
--     target_wait = 0,
--     debug_log = false,
--     -- allow_unverified_session = true, -- offline standalone practice only
-- }
--
-- See docs/CONFIG.md for the full reference.

return {
}
]]

-- Creates the user override file on first launch.
--
-- A failed read is NOT the same as a missing file: io.open() reports the reason
-- in its second/third return values (error text, errno). Only ENOENT (2) means
-- "create it"; an access failure must leave the existing file untouched instead
-- of truncating it (OTU-13). The write and close results are checked too, so a
-- disk error is not reported as a successful creation.
local function ensure_config_file()
    local okRead, handle, readError, readErrno = pcall(io.open, CONFIG_PATH, "r")
    if okRead and handle ~= nil then
        pcall(function() handle:close() end)
        return
    end
    local missing = okRead and readErrno == 2
    if not missing then
        log("Scripts/config.lua could not be opened for reading and is left untouched: "
            .. tostring(readError))
        return
    end

    local okWrite, stream, writeError = pcall(io.open, CONFIG_PATH, "w")
    if not okWrite or stream == nil then
        log("Scripts/config.lua is missing and could not be created: "
            .. tostring(writeError) .. "; shipped defaults are used")
        return
    end

    local wrote, closed = false, false
    pcall(function()
        wrote = stream:write(CONFIG_TEMPLATE) ~= nil
        closed = stream:close() ~= nil
    end)
    if not wrote or not closed then
        log("Scripts/config.lua is missing and could not be written; shipped defaults are used")
        return
    end
    log("created the default Scripts/config.lua")
end
ensure_config_file()

local okUser, user, userError = load_module("config", CONFIG_PATH)
if okUser then
    if type(user) == "table" then
        merge_config(Config, user)
    else
        -- Executed fine but returned something else (nil, a string, a number).
        -- docs/CONFIG.md promises that the file is then ignored and the log
        -- says so, so it must not fail silently.
        log("config.lua did not return a table; ignored")
    end
end

local function dlog(message)
    if Config.debug_log then
        print("[ObservationTimeUnlocker:debug] " .. tostring(message))
    end
end

if not okDefaults or type(defaults) ~= "table" then
    log("config_defaults.lua is missing or invalid; using built-in defaults: "
        .. describe_load_error(defaultsError))
end
if not okUser then
    log("config.lua failed to load and was ignored: " .. describe_load_error(userError))
end

if type(Config.enabled) ~= "boolean" then Config.enabled = true end
if type(Config.require_private_session) ~= "boolean" then Config.require_private_session = true end
if type(Config.allow_unverified_session) ~= "boolean" then Config.allow_unverified_session = false end
if type(Config.restore_on_exit) ~= "boolean" then Config.restore_on_exit = true end
if type(Config.debug_log) ~= "boolean" then Config.debug_log = false end
-- Reject NaN, infinities, negatives and values the game's timer cannot
-- sensibly hold, rather than writing garbage into a game timer (OTU-10).
if type(Config.target_wait) ~= "number"
    or Config.target_wait ~= Config.target_wait
    or Config.target_wait == math.huge
    or Config.target_wait == -math.huge
    or Config.target_wait < 0
    or Config.target_wait > MAX_TARGET_WAIT
then
    log("target_wait must be a finite number between 0 and " .. tostring(MAX_TARGET_WAIT)
        .. "; falling back to 0")
    Config.target_wait = 0
end

local applied
local lastGameMode
local lastPolicyReason
local retryScheduled = false
local lastError
local missingPropertyLogged = false

local function remember_error(message)
    local text = tostring(message)
    if lastError ~= text then
        lastError = text
        log("Update failed: " .. text)
    end
end

-- Every game property access can throw (a renamed or missing Blueprint field
-- after a game patch). Reads return nil, writes report failure; neither may
-- escape into a game hook and abort it.
local function read_property(object, key)
    local ok, value = pcall(function() return object[key] end)
    if ok then return value end
    return nil
end

local function write_property(object, key, value)
    local ok, err = pcall(function() object[key] = value end)
    if not ok then return false, err end
    return true
end

local function object_address(object)
    if not Session.IsValid(object) then return nil end
    local ok, address = pcall(function() return object:GetAddress() end)
    if ok and type(address) == "number" then return address end
    return nil
end

-- Identity of the UWorld an actor lives in, or nil when it cannot be read.
-- Used to tell "the record belongs to the world being left" from "the record
-- was created for the incoming world before LoadMapPost ran" (OTU-05).
local function world_address(object)
    if not Session.IsValid(object) then return nil end
    local ok, world = pcall(function() return object:GetWorld() end)
    if not ok or not Session.IsValid(world) then return nil end
    return object_address(world)
end

-- A float32 timer rounds a requested 0.1 to 0.10000000149011612. Convert the
-- requested value when checking a write; reads already have engine precision.
local function engine_number(value)
    if type(value) ~= "number" then return nil end
    if value ~= value or value == math.huge or value == -math.huge then return nil end
    local okPack, packed = pcall(string.pack, "f", value)
    if not okPack or type(packed) ~= "string" then return value end
    local okUnpack, rounded = pcall(string.unpack, "f", packed)
    if okUnpack and type(rounded) == "number" then return rounded end
    return value
end

local function matches_target(current, target)
    return type(current) == "number" and (current == target or current == engine_number(target))
end

local function same_object(left, right)
    if not Session.IsValid(left) or not Session.IsValid(right) then return false end
    local leftAddress = object_address(left)
    local rightAddress = object_address(right)
    return leftAddress ~= nil and leftAddress == rightAddress
end

local function game_state_of(gameMode)
    local gameState = read_property(gameMode, GAMESTATE_PROPERTY)
    if not Session.IsValid(gameState) then return nil end
    return gameState
end

-- Put the original wait back, but only when the property still holds the exact
-- value read after this mod wrote it. Anything else
-- means the game, the lobby UI or another mod already changed it, and that newer
-- value wins. A tolerance is not used here on purpose: "close enough" would let
-- the rollback overwrite an external edit near 0 or near the written value
-- (FIX-03).
--
-- The record is dropped only after the write has been confirmed, so a failed
-- restore is retried on the next hook instead of being forgotten. An unreadable
-- current value is also not proof of an external edit: keep the record and try
-- again later (OTU-09).
local function restore(gameMode, current, reason)
    if not applied then return end
    local record = applied

    if not Config.restore_on_exit then
        applied = nil
        dlog("left target state (" .. reason .. "); restore_on_exit is disabled")
        return
    end
    if type(current) ~= "number" then
        dlog("left target state (" .. reason
            .. "); the current timer is unreadable, keeping the restore record")
        return
    end
    local stillOwned = current == record.written
    if record.written == nil then
        stillOwned = matches_target(current, record.target)
    end
    if not stillOwned then
        applied = nil
        dlog("left target state (" .. reason .. "); timer changed externally ("
            .. tostring(current) .. "), not restored")
        return
    end

    local ok, err = write_property(gameMode, PROPERTY, record.original)
    if not ok then
        remember_error(err)
        return
    end
    local verified = read_property(gameMode, PROPERTY)
    if verified ~= record.original then
        remember_error("game did not keep the restored timer value (read back "
            .. tostring(verified) .. ")")
        return
    end

    applied = nil
    log("Chicken hunter wait restored to " .. tostring(record.original) .. " (" .. reason .. ")")
end

local function policy_allowed(gameState)
    if not Config.enabled then return false, "disabled in config" end
    if read_property(gameState, "GameMode") ~= CHICKEN_MODE then
        return false, "not Chicken mode"
    end
    if not Config.require_private_session then
        return true, "session policy disabled in config"
    end

    local status, reason, offline = Session.Policy(gameState)
    if status == "private" then return true, reason end
    if status == "unknown" and Config.allow_unverified_session then
        -- The opt-in is for offline play only: the session has to be
        -- un-inspectable as a whole (no subsystem/session/settings) AND the
        -- world has to be a confirmed standalone one. ENetMode 2 only proves
        -- that this machine is the host, which is equally true of a LAN game
        -- and an online lobby; Unreal exposes no reliable LAN flag here, so a
        -- listen host is skipped instead of guessed. A live online host whose
        -- settings merely failed to decode is never accepted (OTU-03, FIX-01).
        local netMode = Session.NetMode(gameState)
        if offline and netMode == 0 then
            return true, "unverified standalone session accepted: " .. tostring(reason)
        end
        return false, "session could not be verified: " .. tostring(reason)
            .. " (net mode: " .. Session.NetModeName(netMode) .. ")"
    end
    return false, tostring(reason)
end

local function apply(gameMode)
    if not Session.HasAuthority(gameMode) then return end
    if Session.ClassName(gameMode) ~= GAMEMODE_CLASS then return end
    lastGameMode = gameMode

    local address = object_address(gameMode)
    local world = world_address(gameMode)
    -- A rollback record belongs to one live GameMode instance inside one world.
    -- Drop it as soon as either identity provably changed (map load, round
    -- restart, actor recreation); never touch a record that cannot be compared.
    if applied then
        if address ~= nil and applied.address ~= nil and address ~= applied.address then
            applied = nil
        elseif world ~= nil and applied.world ~= nil and world ~= applied.world then
            applied = nil
        end
    end

    local gameState = game_state_of(gameMode)
    local current = read_property(gameMode, PROPERTY)
    if not Session.IsValid(gameState) then
        -- The session cannot be evaluated any more (GameState teardown, travel).
        -- If this mod still owns the timer and can prove it, put the original
        -- back instead of leaving the override behind (OTU-08).
        if applied then restore(gameMode, current, "session state unavailable") end
        return
    end

    local allowed, reason = policy_allowed(gameState)
    if not allowed then
        if applied then restore(gameMode, current, reason) end
        if lastPolicyReason ~= reason then
            lastPolicyReason = reason
            dlog("not applying: " .. reason)
        end
        return
    end
    lastPolicyReason = nil

    if type(current) ~= "number" then
        -- Debug logging alone hid the most common "nothing happens" cause, so
        -- the first occurrence is always logged (OTU-25).
        if not missingPropertyLogged then
            missingPropertyLogged = true
            log(PROPERTY .. " is missing or unreadable; nothing to change")
        end
        return
    end
    -- UE4SS reads integer properties as Lua integers. Match the game's
    -- whole-second storage before writing, so a fractional override does not
    -- cause repeated writes of the same integer at every hook.
    local target = Config.target_wait
    if math.type(current) == "integer" then target = math.floor(target) end
    if matches_target(current, target) then return end

    local ok, err = write_property(gameMode, PROPERTY, target)
    if not ok then
        remember_error(err)
        return
    end

    -- Write-result check and ownership are separate questions:
    --   * the write is accepted when the engine holds the target's float32
    --     representation (or, for a substituted value, whatever it stored);
    --   * the record keeps the exact value read back. After an unreadable
    --     read-back, the requested target is the only evidence for a later
    --     rollback.
    local verified = read_property(gameMode, PROPERTY)
    local record = { address = address, world = world, original = current }
    if type(verified) == "number" then
        if matches_target(verified, target) then
            -- Use the value the engine really holds: float32 rounding makes the
            -- stored value the only reliable identity for the restore check.
            record.written = verified
        elseif verified == current then
            -- The write did not change anything: the property is protected or
            -- the assignment was silently ignored.
            remember_error("game rejected the new timer value (read back "
                .. tostring(verified) .. ")")
            return
        else
            record.written = verified
            dlog("the game stored " .. tostring(verified) .. " instead of "
                .. tostring(target) .. "; recording the stored value")
        end
    else
        -- The write call was accepted but the read-back failed. Keep a rollback
        -- record anyway, with the value the engine is expected to hold, so a
        -- later hook can still verify and restore it (OTU-04).
        record.target = target
        dlog("could not read " .. PROPERTY .. " back after writing; keeping the rollback record")
    end

    applied = record
    log("Chicken hunter wait " .. tostring(current) .. " -> " .. tostring(record.written or record.target)
        .. " (" .. tostring(reason) .. ")")
end

local function on_game_mode(context)
    local ok, err = pcall(function() apply(context:get()) end)
    if not ok then remember_error(err) end
end

local function on_game_state(context)
    local ok, err = pcall(function()
        local gameState = context:get()
        if not Session.IsValid(gameState) then return end
        local gameMode = read_property(gameState, "AuthorityGameMode")
        if not Session.IsValid(gameMode) then
            gameMode = lastGameMode
        end
        if not Session.IsValid(gameMode) then return end
        -- The cached GameMode is only a fallback for an unreadable authority
        -- pointer. Acting through it for a callback from another world or
        -- GameState could zero an unrelated live timer (OTU-11).
        if not same_object(game_state_of(gameMode), gameState) then
            dlog("ignoring a GameState callback that does not belong to the cached GameMode")
            return
        end
        apply(gameMode)
    end)
    if not ok then remember_error(err) end
end

local install_hooks = Session.HookInstaller({
    [GAMEMODE_PATH .. ":GameTimerClear"] = on_game_mode,
    [GAMEMODE_PATH .. ":ReceiveBeginPlay"] = on_game_mode,
    -- Re-evaluate on same-map mode switches and round boundaries so leaving
    -- Chicken mode restores the wait without waiting for another timer clear.
    [GAMEMODE_PATH .. ":SetGameModeIndex"] = on_game_mode,
    [GAMEMODE_PATH .. ":GameStart"] = on_game_mode,
    [GAMEMODE_PATH .. ":GameEnd"] = on_game_mode,
    [GAMESTATE_PATH .. ":OnRep_GameMode"] = on_game_state,
    [GAMESTATE_PATH .. ":OnRep_MainGamePhase"] = on_game_state,
}, function(path, err)
    -- Hook installation is not an "Update failed": a timer write and a missing
    -- UFunction are different symptoms and are read separately in the log
    -- (docs/INSTALL.md). The installer reports each cause once, not per retry.
    log("hook unavailable " .. path .. ": " .. tostring(err))
end)

-- Blueprint functions only exist once the world is streaming in, so retry
-- instead of giving up. A registration is permanent once it exists, so a retry
-- after the world is ready is a cheap no-op (Session.HookInstaller).
--
-- Scheduling can throw when neither game-thread dispatch hook is available, and
-- the flag must not stay set in that case: otherwise every later event skips
-- the retry (OTU-12).
local function refresh_hooks(attempts)
    if install_hooks.install() or attempts <= 0 or retryScheduled then return end
    retryScheduled = true
    local ok, err = pcall(function()
        ExecuteInGameThreadWithDelay(1000, function()
            retryScheduled = false
            refresh_hooks(attempts - 1)
        end)
    end)
    if not ok then
        retryScheduled = false
        remember_error("could not schedule a hook retry: " .. tostring(err))
    end
end

-- RegisterInitGameStatePostHook receives the AGameModeBase* as context and runs
-- immediately after GameState creation, which is early enough for map loads
-- that happen before Blueprint hooks are available.
RegisterInitGameStatePostHook(function(context)
    on_game_mode(context)
    refresh_hooks(10)
end)

-- LoadMapPost receives (engine, world context, url, pending game, error text) in
-- UE4SS 4.0.0. A failed load is not a world change, and a record already
-- created for the incoming world must survive this callback: InitGameStatePostHook
-- can run before it (OTU-05).
RegisterLoadMapPostHook(function(engine, worldContext, url, pendingGame, errorText)
    if type(errorText) == "string" and errorText ~= "" then
        refresh_hooks(10)
        return
    end
    local world = nil
    pcall(function()
        local object = worldContext and worldContext:get()
        if Session.IsValid(object) then world = object_address(object) end
    end)
    if applied and world ~= nil and applied.world ~= nil and applied.world ~= world then
        applied = nil
    end
    lastGameMode = nil
    refresh_hooks(10)
end)

log("v" .. VERSION .. " loaded (target=" .. tostring(Config.target_wait)
    .. ", session=" .. (Config.require_private_session and "private-only" or "unrestricted")
    .. (Config.allow_unverified_session and ", unverified-allowed" or "")
    .. "); hooks install when the world is available")

local okThread, threadError = pcall(function()
    ExecuteInGameThread(function() refresh_hooks(10) end)
end)
if not okThread then
    remember_error("could not install the hooks on the game thread: " .. tostring(threadError))
end
