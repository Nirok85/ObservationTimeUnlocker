-- ObservationTimeUnlocker - removes the Chicken-mode hunter wait.
--
-- MECCHA CHAMELEON stores the Chicken (hunter) start delay in
-- BP_GameMode_cLeon_C.ChickenHunterWait. The Chicken start graph calls
-- GameTimerClear and only then copies that value into CurrentTimer, so writing
-- the property just before that copy shortens the wait instead of being
-- overwritten by it.
--
-- This mod writes 0 (configurable) on the HOST of a private session that
-- permits mods, and puts the original value back when the round leaves that
-- state. It never runs on a client: timers are server-authoritative.
--
-- MIT License. Copyright (c) 2026 ObservationTimeUnlocker contributors.

local VERSION = "1.0.0"
local GAMEMODE_CLASS = "BP_GameMode_cLeon_C"
local GAMEMODE_PATH = "/Game/BluePrints/cLeon/BP_GameMode_cLeon.BP_GameMode_cLeon_C"
local GAMESTATE_PATH = "/Game/BluePrints/cLeon/BP_GameState_cLeon.BP_GameState_cLeon_C"
local CHICKEN_MODE = 3
local PROPERTY = "ChickenHunterWait"
local GAMESTATE_PROPERTY = "BP_GameState_cLeon"

-- UE4SS does not load scripts with a stable working directory, so derive the
-- mod folder from this file's own path. Mirrors the SizeScoreMod approach.
local function resolve_mod_root()
    local src = debug.getinfo(1, "S").source or ""
    if src:sub(1, 1) == "@" then src = src:sub(2) end
    src = src:gsub("/", "\\")
    local root = src:match("^(.*)\\[Ss][Cc][Rr][Ii][Pp][Tt][Ss]\\main%.lua$")
    if root and root ~= "" then return root end
    return "ue4ss\\Mods\\ObservationTimeUnlocker"
end
local MOD_ROOT = resolve_mod_root()

local okSession, Session = pcall(dofile, MOD_ROOT .. "\\Scripts\\otu_session.lua")
assert(okSession and type(Session) == "table",
    "ObservationTimeUnlocker: cannot load Scripts/otu_session.lua")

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
local okDefaults, defaults = pcall(dofile, MOD_ROOT .. "\\Scripts\\config_defaults.lua")
local Config = (okDefaults and type(defaults) == "table") and defaults or {}
local okUser, user = pcall(dofile, MOD_ROOT .. "\\Scripts\\config.lua")
if okUser and type(user) == "table" then
    merge_config(Config, user)
end

local function log(message)
    print("[ObservationTimeUnlocker] " .. tostring(message) .. "\n")
end

local function dlog(message)
    if Config.debug_log then
        print("[ObservationTimeUnlocker:debug] " .. tostring(message) .. "\n")
    end
end

if not okDefaults or type(defaults) ~= "table" then
    log("config_defaults.lua is missing or invalid; using built-in defaults")
end
if not okUser then
    log("config.lua failed to load and was ignored: " .. tostring(user))
end

if type(Config.enabled) ~= "boolean" then Config.enabled = true end
if type(Config.require_private_session) ~= "boolean" then Config.require_private_session = true end
if type(Config.allow_unverified_session) ~= "boolean" then Config.allow_unverified_session = false end
if type(Config.restore_on_exit) ~= "boolean" then Config.restore_on_exit = true end
if type(Config.debug_log) ~= "boolean" then Config.debug_log = false end
-- Reject NaN/negative/non-numeric targets rather than writing garbage into a game timer.
if type(Config.target_wait) ~= "number"
    or Config.target_wait ~= Config.target_wait
    or Config.target_wait < 0
then
    log("target_wait must be a non-negative number; falling back to 0")
    Config.target_wait = 0
end

local applied
local lastGameMode
local lastPolicyReason
local retryScheduled = false
local lastError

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
    local ok, address = pcall(function() return object:GetAddress() end)
    if ok then return address end
    return nil
end

-- Put the original wait back, but only when the property still holds the value
-- this mod wrote. Anything else means the game or the lobby UI already changed
-- it, and that newer value wins.
local function restore(gm, current, reason)
    if not applied then return end
    local record = applied
    applied = nil

    if not Config.restore_on_exit then
        dlog("left target state (" .. reason .. "); restore_on_exit is disabled")
        return
    end
    if current ~= record.written then
        dlog("left target state (" .. reason .. "); timer changed externally ("
            .. tostring(current) .. "), not restored")
        return
    end
    local ok, err = write_property(gm, PROPERTY, record.original)
    if ok then
        log("Chicken hunter wait restored to " .. tostring(record.original) .. " (" .. reason .. ")")
    else
        remember_error(err)
    end
end

local function policy_allowed(gs)
    if not Config.enabled then return false, "disabled in config" end
    if read_property(gs, "GameMode") ~= CHICKEN_MODE then
        return false, "not Chicken mode"
    end
    if not Config.require_private_session then
        return true, "session policy disabled in config"
    end

    local status, reason = Session.Policy(gs)
    if status == "private" then return true, reason end
    if status == "unknown" and Config.allow_unverified_session then
        return true, "unverified session accepted: " .. tostring(reason)
    end
    return false, tostring(reason)
end

local function apply(gm)
    if not Session.HasAuthority(gm) then return end
    if Session.ClassName(gm) ~= GAMEMODE_CLASS then return end
    lastGameMode = gm

    local gs = read_property(gm, GAMESTATE_PROPERTY)
    if not Session.IsValid(gs) then return end

    local current = read_property(gm, PROPERTY)
    local address = object_address(gm)
    -- A new GameMode instance invalidates the old restore record.
    if applied and applied.address ~= address then applied = nil end

    local allowed, reason = policy_allowed(gs)
    if not allowed then
        if applied then restore(gm, current, reason) end
        if lastPolicyReason ~= reason then
            lastPolicyReason = reason
            dlog("not applying: " .. reason)
        end
        return
    end
    lastPolicyReason = nil

    if type(current) ~= "number" then
        dlog(PROPERTY .. " is not a number (" .. type(current) .. ")")
        return
    end
    if current == Config.target_wait then return end

    local ok, err = write_property(gm, PROPERTY, Config.target_wait)
    if not ok then
        remember_error(err)
        return
    end
    local verified = read_property(gm, PROPERTY)
    if verified ~= Config.target_wait then
        remember_error("game rejected the new timer value (read back " .. tostring(verified) .. ")")
        return
    end

    applied = { address = address, original = current, written = Config.target_wait }
    log("Chicken hunter wait " .. tostring(current) .. " -> " .. tostring(Config.target_wait)
        .. " (" .. tostring(reason) .. ")")
end

local function on_game_mode(context)
    local ok, err = pcall(function() apply(context:get()) end)
    if not ok then remember_error(err) end
end

local function on_game_state(context)
    local ok, err = pcall(function()
        local gs = context:get()
        if not Session.IsValid(gs) then return end
        local gm = read_property(gs, "AuthorityGameMode")
        if not Session.IsValid(gm) then gm = lastGameMode end
        if Session.IsValid(gm) then apply(gm) end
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
    remember_error("hook unavailable " .. path .. ": " .. tostring(err))
end)

-- Blueprint functions only exist once the world is streaming in, and the map
-- can reload without restarting the game, so retry instead of giving up.
local function refresh_hooks(attempts)
    if install_hooks() or attempts <= 0 or retryScheduled then return end
    retryScheduled = true
    ExecuteInGameThreadWithDelay(1000, function()
        retryScheduled = false
        refresh_hooks(attempts - 1)
    end)
end

-- RegisterInitGameStatePostHook receives the AGameModeBase* as context and runs
-- immediately after GameState creation, which is early enough for map loads
-- that happen before Blueprint hooks are available.
RegisterInitGameStatePostHook(function(context)
    on_game_mode(context)
    refresh_hooks(10)
end)

RegisterLoadMapPostHook(function()
    applied = nil
    lastGameMode = nil
    refresh_hooks(10)
end)

log("v" .. VERSION .. " loaded (target=" .. tostring(Config.target_wait)
    .. ", session=" .. (Config.require_private_session and "private-only" or "unrestricted")
    .. (Config.allow_unverified_session and ", unverified-allowed" or "") .. ")")

ExecuteInGameThread(function() refresh_hooks(10) end)
