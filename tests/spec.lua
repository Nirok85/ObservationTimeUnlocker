-- Behaviour specification for ObservationTimeUnlocker.
--
-- Runs the real Scripts/main.lua against tests/mock_ue4ss.lua and asserts what
-- the mod does to the game timer in each situation. Executed by
-- tests/run_tests.py through the lupa Lua runtime; it can also be run manually
-- from any Lua 5.4+ interpreter that defines OTU_MAIN (path to Scripts/main.lua).
--
-- Each section starts with the defect it guards against where the test exists
-- because of a specific audit finding.

local MAIN = OTU_MAIN
if type(MAIN) ~= "string" then
    error("OTU_MAIN must be set to the path of Scripts/main.lua")
end

-- The local `load` helper below shadows the builtin chunk compiler.
local compile_lua = load

local GAMEMODE_PATH = "/Game/BluePrints/cLeon/BP_GameMode_cLeon.BP_GameMode_cLeon_C"
local GAMESTATE_PATH = "/Game/BluePrints/cLeon/BP_GameState_cLeon.BP_GameState_cLeon_C"
local PROPERTY = "ChickenHunterWait"

local out = MOCK.realPrint or print
local pass, fail = 0, 0
local failures = {}

local function ok(name, condition, detail)
    if condition then
        pass = pass + 1
        out("PASS  " .. name)
    else
        fail = fail + 1
        local message = name .. (detail and (": " .. tostring(detail)) or "")
        failures[#failures + 1] = message
        out("FAIL  " .. message)
    end
end

local function eq(name, actual, expected)
    ok(name, actual == expected, "expected " .. tostring(expected) .. ", got " .. tostring(actual))
end

local function approx(name, actual, expected)
    local close = type(actual) == "number" and type(expected) == "number"
        and math.abs(actual - expected) <= 1e-5 * math.max(1, math.abs(expected))
    ok(name, close, "expected ~" .. tostring(expected) .. ", got " .. tostring(actual))
end

local function contains(list, value)
    for _, item in ipairs(list) do
        if item == value then return true end
    end
    return false
end

-- Loads a fresh copy of the mod with the given world state and user config.
local function load(world, config)
    MOCK.reset()
    MOCK.installGlobals()
    if world then
        for key, value in pairs(world) do MOCK.world[key] = value end
    end
    MOCK.userConfig = config or {}
    local loaded, err = pcall(dofile, MAIN)
    ok("mod loads" .. (world and world.session and (" [" .. tostring(world.session) .. "]") or ""),
        loaded, err)
    return loaded
end

-- Loads the mod with a config.lua that does not return a table.
local function load_with_raw_config(value, world)
    MOCK.reset()
    MOCK.installGlobals()
    if world then
        for key, item in pairs(world) do MOCK.world[key] = item end
    end
    MOCK.userConfig = value
    local loaded, err = pcall(dofile, MAIN)
    ok("mod loads with a config.lua returning " .. type(value), loaded, err)
end

local function hook(name, gameMode)
    return MOCK.fireHook(GAMEMODE_PATH .. ":" .. name, gameMode)
end

local function gsHook(name, gameState)
    return MOCK.fireHook(GAMESTATE_PATH .. ":" .. name, gameState)
end

local function firstWrittenFile()
    for path, buffer in pairs(MOCK.writtenFiles) do return path, buffer end
    return nil, nil
end

local function countTrailingNewlines()
    local found = 0
    for _, line in ipairs(MOCK.log) do
        if line:sub(-1) == "\n" then found = found + 1 end
    end
    return found
end

------------------------------------------------------------------------------
-- Hook installation
------------------------------------------------------------------------------

load()
eq("installs all seven Blueprint hooks", MOCK.hookCount(), 7)
eq("registers each Blueprint hook exactly once", MOCK.hookRegistrations, 7)
eq("registers the init-game-state callback", #MOCK.initGameStateCallbacks, 1)
eq("registers the load-map callback", #MOCK.loadMapCallbacks, 1)
ok("logs the version banner", MOCK.logText():find("v1.0.1 loaded", 1, true) ~= nil, MOCK.logText())
ok("the banner says hooks are installed later",
    MOCK.logText():find("hooks install when the world is available", 1, true) ~= nil)
eq("no Lua errors during load", #MOCK.errors, 0)
ok("loads the helper module through require (Unicode-safe path)",
    contains(MOCK.requiredModules, "otu_session"), table.concat(MOCK.requiredModules, ","))
ok("loads the shipped defaults through require",
    contains(MOCK.requiredModules, "config_defaults"))
ok("loads the user config through require", contains(MOCK.requiredModules, "config"))

------------------------------------------------------------------------------
-- Hook lifecycle
--
-- UE4SS 4.0.0 stores script hooks by object name chain, not by UFunction
-- instance, and matches the executing function's name chain at dispatch time.
-- One registration therefore keeps firing after a map change; registering the
-- same path again would append a second callback and run every handler twice.
------------------------------------------------------------------------------

load()
MOCK.fireInitGameState(MOCK.makeGameMode({ wait = 45 }))
eq("does not re-register inside one world", MOCK.hookRegistrations, 7)

MOCK.beginMapLoad()
MOCK.fireLoadMap()
eq("does not re-register after a map change", MOCK.hookRegistrations, 7)
eq("still holds one registration per path", MOCK.hookCount(), 7)
eq("never unregisters a live script hook", #MOCK.unregistered, 0)

local afterMap = MOCK.makeGameMode({ wait = 45 })
hook("GameTimerClear", afterMap)
eq("a hook registered before the map change still fires", afterMap[PROPERTY], 0)

load({ missingHookPath = GAMEMODE_PATH .. ":GameTimerClear" })
eq("skips a hook that cannot be resolved", MOCK.hookCount(), 6)
ok("reports the hook that could not be installed",
    MOCK.countLog("hook unavailable") == 1, MOCK.logText())
ok("names the cause", MOCK.logText():find("UFunction not found", 1, true) ~= nil, MOCK.logText())
ok("schedules a retry", #MOCK.delayed > 0)
MOCK.world.missingHookPath = nil
MOCK.flushDelays()
eq("installs the missing hook on retry", MOCK.hookCount(), 7)

load({ missingHookPath = GAMEMODE_PATH .. ":GameStart" })
MOCK.flushDelays()
eq("reports a missing function once, not once per retry", MOCK.countLog("hook unavailable"), 1)
eq("stops retrying eventually", #MOCK.delayed, 0)

load({ hookRegistrationFails = true })
eq("survives a failing RegisterHook", MOCK.hookCount(), 0)
ok("reports the hook failure", MOCK.logText():find("hook unavailable", 1, true) ~= nil, MOCK.logText())
eq("hook failure does not raise", #MOCK.errors, 0)

-- AUD-13: installing a hook is not a timer update.
ok("does not call a hook failure a timer update failure",
    MOCK.logText():find("Update failed: hook unavailable", 1, true) == nil, MOCK.logText())

-- OTU-12: a throwing scheduler must not wedge the retry flag forever.
load({ missingHookPath = GAMEMODE_PATH .. ":GameTimerClear", scheduleFails = true })
ok("reports a scheduler failure instead of aborting",
    MOCK.countLog("could not schedule a hook retry") == 1, MOCK.logText())
eq("a failed scheduling attempt raises no Lua error", #MOCK.errors, 0)
MOCK.world.missingHookPath = nil
MOCK.fireInitGameState(MOCK.makeGameMode({ wait = 45 }))
eq("retries immediately after a scheduler failure", MOCK.hookCount(), 7)

------------------------------------------------------------------------------
-- Applying the timer
------------------------------------------------------------------------------

load()
local gameMode = MOCK.makeGameMode({ wait = 45 })
MOCK.fireInitGameState(gameMode)
eq("zeros the wait for a private Chicken host", gameMode[PROPERTY], 0)
eq("apply produces no Lua errors", #MOCK.errors, 0)

load()
gameMode = MOCK.makeGameMode({ wait = 45 })
MOCK.fireInitGameState(gameMode)
hook("GameStart", gameMode)
hook("GameTimerClear", gameMode)
eq("repeated hooks stay idempotent", gameMode[PROPERTY], 0)
eq("apply is logged once", MOCK.countLog("-> 0"), 1)

load()
gameMode = MOCK.makeGameMode({ wait = 45 })
ok("init hook does not raise", pcall(MOCK.fireInitGameState, gameMode))
ok("apply is logged with the original value",
    MOCK.logText():find("45 -> 0", 1, true) ~= nil, MOCK.logText())

------------------------------------------------------------------------------
-- Session policy (fail closed, both settings shapes)
------------------------------------------------------------------------------

local NON_QUALIFYING = {
    "public", "publicnotag", "tags37", "unavailable", "nosettings", "badesettings",
    "badtype", "badbool", "tagobject", "tagunreadable", "tagempty", "probeerror",
}
for _, shape in ipairs({ "table", "tmap" }) do
    for _, session in ipairs(NON_QUALIFYING) do
        load({ session = session, settingsShape = shape })
        local mode = MOCK.makeGameMode({ wait = 45 })
        MOCK.fireInitGameState(mode)
        eq("leaves the wait alone for session '" .. session .. "' (" .. shape .. ")",
            mode[PROPERTY], 45)
    end
end

load({ session = "private", settingsShape = "table" })
gameMode = MOCK.makeGameMode({ wait = 45 })
MOCK.fireInitGameState(gameMode)
eq("applies on the real plain-table settings shape", gameMode[PROPERTY], 0)

load({ session = "private", settingsShape = "tmap" })
gameMode = MOCK.makeGameMode({ wait = 45 })
MOCK.fireInitGameState(gameMode)
eq("applies on the older TMap settings shape", gameMode[PROPERTY], 0)

load({ session = "public" }, { debug_log = true })
gameMode = MOCK.makeGameMode({ wait = 45 })
MOCK.fireInitGameState(gameMode)
ok("debug_log explains a skipped apply",
    MOCK.logText():find("not applying: session is not private", 1, true) ~= nil, MOCK.logText())

-- OTU-03: the offline opt-in must not accept a lobby that stated a denial, and
-- must not accept an online host whose settings merely failed to decode.
load({ session = "badbool" }, { allow_unverified_session = true })
gameMode = MOCK.makeGameMode({ wait = 45 })
MOCK.fireInitGameState(gameMode)
eq("does not accept an unreadable online session through the opt-in",
    gameMode[PROPERTY], 45)

load({ session = "tags37" }, { allow_unverified_session = true })
gameMode = MOCK.makeGameMode({ wait = 45 })
MOCK.fireInitGameState(gameMode)
eq("explicit mods-denied tag wins over the opt-in", gameMode[PROPERTY], 45)

load({ session = "publicnotag" }, { allow_unverified_session = true })
gameMode = MOCK.makeGameMode({ wait = 45 })
MOCK.fireInitGameState(gameMode)
eq("explicit public flag wins even when the tag is unreadable", gameMode[PROPERTY], 45)

load({ session = "unavailable", netMode = 3 }, { allow_unverified_session = true })
gameMode = MOCK.makeGameMode({ wait = 45 })
MOCK.fireInitGameState(gameMode)
eq("does not accept an online client through the opt-in", gameMode[PROPERTY], 45)

load({ session = "nosettings" }, { allow_unverified_session = true, debug_log = true })
gameMode = MOCK.makeGameMode({ wait = 45 })
MOCK.fireInitGameState(gameMode)
eq("applies for a genuinely offline session when explicitly allowed", gameMode[PROPERTY], 0)
ok("logs the unverified acceptance",
    MOCK.logText():find("unverified standalone session accepted", 1, true) ~= nil, MOCK.logText())

load({ hasSubsystem = false }, { allow_unverified_session = true })
gameMode = MOCK.makeGameMode({ wait = 45 })
MOCK.fireInitGameState(gameMode)
eq("applies without a session subsystem when explicitly allowed", gameMode[PROPERTY], 0)

load({ session = "unavailable", netMode = 0 }, { allow_unverified_session = true })
gameMode = MOCK.makeGameMode({ wait = 45 })
MOCK.fireInitGameState(gameMode)
eq("accepts a standalone world with an unavailable subsystem", gameMode[PROPERTY], 0)

load({ session = "badbool" }, { allow_unverified_session = true, debug_log = true })
gameMode = MOCK.makeGameMode({ wait = 45 })
MOCK.fireInitGameState(gameMode)
ok("explains why an unreadable online session is rejected",
    MOCK.logText():find("session could not be verified", 1, true) ~= nil, MOCK.logText())

load({ session = "public" }, { require_private_session = false })
gameMode = MOCK.makeGameMode({ wait = 45 })
MOCK.fireInitGameState(gameMode)
eq("applies in a public session when the policy is disabled", gameMode[PROPERTY], 0)

-----------------------------------------------------------------------------
-- Net mode and the offline opt-in (FIX-01)
--
-- ENetMode is Unreal's enum: 0 standalone, 1 dedicated server, 2 listen server,
-- 3 client. The old mapping had the middle values swapped (listen=1, client=2,
-- dedicated=3) and accepted an unreadable mode as "offline-like", so the opt-in
-- could fire on a live online host.
-----------------------------------------------------------------------------

local NET_MODE_CASES = {
    { raw = 0, name = "NM_Standalone", accepts = true },
    { raw = 1, name = "NM_DedicatedServer", accepts = false },
    { raw = 2, name = "NM_ListenServer", accepts = false },
    { raw = 3, name = "NM_Client", accepts = false },
    { raw = 4, name = "an out-of-range number", accepts = false },
    { raw = 2.5, name = "a fractional number", accepts = false },
    { raw = "NM_Standalone", name = "the NM_Standalone string", accepts = true },
    { raw = "NM_DedicatedServer", name = "the NM_DedicatedServer string", accepts = false },
    { raw = "NM_ListenServer", name = "the NM_ListenServer string", accepts = false },
    { raw = "NM_Client", name = "the NM_Client string", accepts = false },
    { raw = "standalone", name = "the bare 'standalone' string", accepts = true },
    { raw = "0", name = "the numeric string '0'", accepts = true },
    { raw = "garbage", name = "an unrecognised string", accepts = false },
}
for _, case in ipairs(NET_MODE_CASES) do
    load({ session = "unavailable", netMode = case.raw }, { allow_unverified_session = true })
    local mode = MOCK.makeGameMode({ wait = 45 })
    MOCK.fireInitGameState(mode)
    if case.accepts then
        eq("accepts " .. case.name .. " with the offline opt-in", mode[PROPERTY], 0)
    else
        eq("skips " .. case.name .. " with the offline opt-in", mode[PROPERTY], 45)
    end
end

-- A mode that cannot be read is unknown, never "probably offline".
load({ session = "unavailable", netModeError = true }, { allow_unverified_session = true })
gameMode = MOCK.makeGameMode({ wait = 45 })
MOCK.fireInitGameState(gameMode)
eq("skips an unreadable net mode with the offline opt-in", gameMode[PROPERTY], 45)

load({ session = "unavailable" }, { allow_unverified_session = true })
local reflectedMode, reflectedState = MOCK.makeGameMode({ wait = 45 })
reflectedState.GetNetMode = setmetatable({}, { __call = function() return 0 end })
MOCK.fireInitGameState(reflectedMode)
eq("calls a reflected GetNetMode that is callable but not a Lua function", reflectedMode[PROPERTY], 0)

for _, standalone in ipairs({ true, false }) do
    load({ session = "unavailable", netModeError = true, kismetStandalone = standalone },
        { allow_unverified_session = true })
    gameMode = MOCK.makeGameMode({ wait = 45 })
    MOCK.fireInitGameState(gameMode)
    eq("uses the Blueprint standalone check: " .. tostring(standalone), gameMode[PROPERTY],
        standalone and 0 or 45)
end

load({ session = "unavailable", netMode = 2 },
    { allow_unverified_session = true, debug_log = true })
gameMode = MOCK.makeGameMode({ wait = 45 })
MOCK.fireInitGameState(gameMode)
eq("skips a listen-server host: LAN cannot be confirmed", gameMode[PROPERTY], 45)
ok("the debug log names the listen-server mode",
    MOCK.logText():find("listen server", 1, true) ~= nil, MOCK.logText())

-- Explicit denials win over the offline opt-in, even in a standalone world.
load({ session = "tags37", netMode = 0 }, { allow_unverified_session = true })
gameMode = MOCK.makeGameMode({ wait = 45 })
MOCK.fireInitGameState(gameMode)
eq("SearchTag_37 wins over the offline opt-in in standalone", gameMode[PROPERTY], 45)

load({ session = "public", netMode = 0 }, { allow_unverified_session = true })
gameMode = MOCK.makeGameMode({ wait = 45 })
MOCK.fireInitGameState(gameMode)
eq("IsPrivate = false wins over the offline opt-in in standalone", gameMode[PROPERTY], 45)

-- A confirmed private session needs none of this: it applies whatever the mode.
load({ session = "private", netMode = 2 })
gameMode = MOCK.makeGameMode({ wait = 45 })
MOCK.fireInitGameState(gameMode)
eq("a private lobby applies on a listen host", gameMode[PROPERTY], 0)

for _, session in ipairs({ "crossplay", "crossplaywithouttag", "crossplayunreadable" }) do
    load({ session = session, netMode = 0 }, { allow_unverified_session = true })
    gameMode = MOCK.makeGameMode({ wait = 45 })
    MOCK.fireInitGameState(gameMode)
    eq("leaves the wait alone for private session '" .. session .. "'", gameMode[PROPERTY], 45)
end

load({ session = "crossplayoff", netMode = 2 })
local crossingMode = MOCK.makeGameMode({ wait = 45 })
MOCK.fireInitGameState(crossingMode)
eq("applies in a private lobby with CrossPlay = false", crossingMode[PROPERTY], 0)
MOCK.world.session = "crossplay"
hook("GameTimerClear", crossingMode)
eq("restores the original wait when CrossPlay becomes enabled", crossingMode[PROPERTY], 45)

-- A session that exists but failed to decode is not "offline", so the opt-in
-- still rejects it even when the net mode is standalone.
load({ session = "badbool", netMode = 0 }, { allow_unverified_session = true })
gameMode = MOCK.makeGameMode({ wait = 45 })
MOCK.fireInitGameState(gameMode)
eq("does not accept a readable-but-undecodable session in standalone",
    gameMode[PROPERTY], 45)

-----------------------------------------------------------------------------
-- SessionTag converter fallback (FIX-04)
--
-- In the live game SessionTag's AsString is often empty even though the setting
-- carries the tag. The game's own Conv_FOnlineSessionSettingBPToString is the
-- fallback; its text goes through the same case-insensitive SearchTag_37 check,
-- and only when neither source yields text is the status unknown.
-----------------------------------------------------------------------------

load({ session = "tagempty", converterResult = "SessionTag: FriendInvite" })
gameMode = MOCK.makeGameMode({ wait = 45 })
MOCK.fireInitGameState(gameMode)
eq("an empty AsString falls back to the game converter", gameMode[PROPERTY], 0)
ok("the converter was actually called", MOCK.converterCalls > 0, MOCK.converterCalls)

load({ session = "tagempty", converterResult = "searchtag_37" })
gameMode = MOCK.makeGameMode({ wait = 45 })
MOCK.fireInitGameState(gameMode)
eq("a converted SearchTag_37 blocks the change (case-insensitive)",
    gameMode[PROPERTY], 45)

load({ session = "tagunreadable", converterResult = "SessionTag: FriendInvite" })
gameMode = MOCK.makeGameMode({ wait = 45 })
MOCK.fireInitGameState(gameMode)
eq("an unreadable AsString falls back to the converter", gameMode[PROPERTY], 0)

load({ session = "tagempty", converterResult = { object = "SessionTag: FriendInvite" } })
gameMode = MOCK.makeGameMode({ wait = 45 })
MOCK.fireInitGameState(gameMode)
eq("accepts an FString-like converter result", gameMode[PROPERTY], 0)

load({ session = "tagempty", settingsShape = "tmap",
    converterResult = "SessionTag: FriendInvite" })
gameMode = MOCK.makeGameMode({ wait = 45 })
MOCK.fireInitGameState(gameMode)
eq("the converter fallback works with the TMap settings shape", gameMode[PROPERTY], 0)

load({ session = "tagempty", converterResult = "" })
gameMode = MOCK.makeGameMode({ wait = 45 })
MOCK.fireInitGameState(gameMode)
eq("an empty conversion leaves the tag unknown", gameMode[PROPERTY], 45)

load({ session = "tagempty", converterResult = " \t\r\n" })
gameMode = MOCK.makeGameMode({ wait = 45 })
MOCK.fireInitGameState(gameMode)
eq("a whitespace-only conversion leaves the tag unknown", gameMode[PROPERTY], 45)

load({ session = "tagempty", converterResult = "SessionTag: FriendInvite" })
local converterPath = "/Script/OnlineSubsystemBlueprints.Default__RedpointOSSv1BlueprintFunctionLibrary"
MOCK.missingObjects[converterPath] = true
gameMode = MOCK.makeGameMode({ wait = 45 })
MOCK.fireInitGameState(gameMode)
eq("skips an unreadable tag while the converter is unavailable", gameMode[PROPERTY], 45)
MOCK.missingObjects[converterPath] = nil
hook("GameTimerClear", gameMode)
eq("uses the converter after it becomes available", gameMode[PROPERTY], 0)

load({ session = "tagempty", converterFails = true })
gameMode = MOCK.makeGameMode({ wait = 45 })
MOCK.fireInitGameState(gameMode)
eq("a failing converter leaves the tag unknown", gameMode[PROPERTY], 45)

load({ session = "tagempty", converterResult = "" }, { allow_unverified_session = true })
gameMode = MOCK.makeGameMode({ wait = 45 })
MOCK.fireInitGameState(gameMode)
eq("an empty conversion is not rescued by the offline opt-in", gameMode[PROPERTY], 45)

load({ session = "tagempty", converterFails = true }, { allow_unverified_session = true })
gameMode = MOCK.makeGameMode({ wait = 45 })
MOCK.fireInitGameState(gameMode)
eq("a failing converter is not rescued by the offline opt-in", gameMode[PROPERTY], 45)

-- A readable direct tag never needs the converter.
load({ session = "private" })
gameMode = MOCK.makeGameMode({ wait = 45 })
MOCK.fireInitGameState(gameMode)
eq("a readable direct tag applies", gameMode[PROPERTY], 0)
eq("a readable direct tag does not call the converter", MOCK.converterCalls, 0)

-- The converter cannot override an explicit IsPrivate = false.
load({ session = "publicnotag", converterResult = "SessionTag: FriendInvite" })
gameMode = MOCK.makeGameMode({ wait = 45 })
MOCK.fireInitGameState(gameMode)
eq("IsPrivate = false wins over a converted tag", gameMode[PROPERTY], 45)

------------------------------------------------------------------------------
-- Non-Chicken modes, clients, foreign classes
------------------------------------------------------------------------------

load()
gameMode = MOCK.makeGameMode({ wait = 45, gameMode = 1 })
MOCK.fireInitGameState(gameMode)
eq("leaves the wait alone outside Chicken mode", gameMode[PROPERTY], 45)

load()
gameMode = MOCK.makeGameMode({ wait = 45, authority = false })
MOCK.fireInitGameState(gameMode)
eq("leaves the wait alone for a non-authoritative client", gameMode[PROPERTY], 45)

load()
gameMode = MOCK.makeGameMode({ wait = 45, class = "BP_GameMode_Other_C" })
MOCK.fireInitGameState(gameMode)
eq("leaves the wait alone for another GameMode class", gameMode[PROPERTY], 45)

load()
gameMode = MOCK.makeGameMode({ wait = 45, noGameState = true })
MOCK.fireInitGameState(gameMode)
eq("survives a GameMode without a GameState pointer", gameMode[PROPERTY], 45)

------------------------------------------------------------------------------
-- Config surface
------------------------------------------------------------------------------

load(nil, { enabled = false })
gameMode = MOCK.makeGameMode({ wait = 45 })
MOCK.fireInitGameState(gameMode)
eq("respects enabled = false", gameMode[PROPERTY], 45)

load(nil, { target_wait = 5 })
gameMode = MOCK.makeGameMode({ wait = 45 })
MOCK.fireInitGameState(gameMode)
eq("writes a custom target_wait", gameMode[PROPERTY], 5)

load(nil, { target_wait = -3 })
gameMode = MOCK.makeGameMode({ wait = 45 })
MOCK.fireInitGameState(gameMode)
eq("rejects a negative target_wait", gameMode[PROPERTY], 0)
ok("explains the target_wait rejection",
    MOCK.logText():find("target_wait must be a finite number", 1, true) ~= nil, MOCK.logText())

load(nil, { target_wait = "soon" })
gameMode = MOCK.makeGameMode({ wait = 45 })
MOCK.fireInitGameState(gameMode)
eq("rejects a non-numeric target_wait", gameMode[PROPERTY], 0)

-- OTU-10: infinity and values beyond the supported range are not a timer.
load(nil, { target_wait = math.huge })
gameMode = MOCK.makeGameMode({ wait = 45 })
MOCK.fireInitGameState(gameMode)
eq("rejects positive infinity", gameMode[PROPERTY], 0)

load(nil, { target_wait = -math.huge })
gameMode = MOCK.makeGameMode({ wait = 45 })
MOCK.fireInitGameState(gameMode)
eq("rejects negative infinity", gameMode[PROPERTY], 0)

load(nil, { target_wait = 0 / 0 })
gameMode = MOCK.makeGameMode({ wait = 45 })
MOCK.fireInitGameState(gameMode)
eq("rejects NaN", gameMode[PROPERTY], 0)

load(nil, { target_wait = 3600 })
gameMode = MOCK.makeGameMode({ wait = 45 })
MOCK.fireInitGameState(gameMode)
eq("accepts the maximum supported target_wait", gameMode[PROPERTY], 3600)

load(nil, { target_wait = 3601 })
gameMode = MOCK.makeGameMode({ wait = 45 })
MOCK.fireInitGameState(gameMode)
eq("rejects a target_wait above the supported range", gameMode[PROPERTY], 0)

-- AUD-12: a config.lua that runs but returns a non-table must say so, because
-- docs/CONFIG.md promises that message.
load_with_raw_config("not a table")
ok("reports a config.lua that returned a non-table",
    MOCK.logText():find("did not return a table", 1, true) ~= nil, MOCK.logText())
gameMode = MOCK.makeGameMode({ wait = 45 })
MOCK.fireInitGameState(gameMode)
eq("falls back to the shipped defaults", gameMode[PROPERTY], 0)

load_with_raw_config(nil)
ok("reports a config.lua that returned nothing",
    MOCK.logText():find("did not return a table", 1, true) ~= nil, MOCK.logText())

-- AUD-03: the release archive does not ship config.lua, so the mod has to create
-- it on first launch and must never rewrite an existing one.
load()
eq("does not rewrite an existing config.lua", next(MOCK.writtenFiles), nil)

load({ configFileExists = false })
local createdPath, createdFile = firstWrittenFile()
ok("creates Scripts/config.lua on first launch", createdFile ~= nil, createdPath)
eq("creates exactly one file", MOCK.countWrittenFiles(), 1)
ok("the created file is a loadable Lua chunk",
    createdFile ~= nil and compile_lua(createdFile.text) ~= nil, createdFile and createdFile.text)
ok("the created file documents the preserved file",
    createdFile ~= nil and createdFile.text:find("PRESERVED", 1, true) ~= nil,
    createdFile and createdFile.text)
ok("logs that the file was created",
    MOCK.logText():find("created the default", 1, true) ~= nil, MOCK.logText())

-- OTU-13: an unreadable (not missing) file must not be truncated, and a failed
-- write must not be reported as a successful creation.
load({ configFileExists = false, configOpenErrno = 13 })
eq("does not overwrite a config.lua it cannot read", MOCK.countWrittenFiles(), 0)
ok("explains the unreadable config.lua",
    MOCK.logText():find("could not be opened for reading", 1, true) ~= nil, MOCK.logText())

load({ configFileExists = false, configWriteFails = true })
eq("does not report a creation when the file cannot be opened for writing",
    MOCK.countWrittenFiles(), 0)
ok("explains the failed creation",
    MOCK.logText():find("could not be created", 1, true) ~= nil, MOCK.logText())
ok("does not claim a successful creation",
    MOCK.logText():find("created the default", 1, true) == nil, MOCK.logText())

load({ configFileExists = false, configWriteFailsDuringWrite = true })
ok("reports a failed write",
    MOCK.logText():find("could not be written", 1, true) ~= nil, MOCK.logText())
ok("does not claim a successful creation after a failed write",
    MOCK.logText():find("created the default", 1, true) == nil, MOCK.logText())

load({ configFileExists = false, configCloseFails = true })
ok("reports a failed close",
    MOCK.logText():find("could not be written", 1, true) ~= nil, MOCK.logText())

------------------------------------------------------------------------------
-- Restoring the original value
------------------------------------------------------------------------------

load()
gameMode = MOCK.makeGameMode({ wait = 45 })
local gameState = gameMode.BP_GameState_cLeon
MOCK.fireInitGameState(gameMode)
eq("wait is zeroed before the restore check", gameMode[PROPERTY], 0)
gameState.GameMode = 1
hook("GameStart", gameMode)
eq("restores the original wait when leaving Chicken mode", gameMode[PROPERTY], 45)

load()
gameMode = MOCK.makeGameMode({ wait = 45 })
gameState = gameMode.BP_GameState_cLeon
MOCK.fireInitGameState(gameMode)
gameMode[PROPERTY] = 12
gameState.GameMode = 1
hook("GameStart", gameMode)
eq("does not overwrite an externally edited timer", gameMode[PROPERTY], 12)

load(nil, { restore_on_exit = false })
gameMode = MOCK.makeGameMode({ wait = 45 })
gameState = gameMode.BP_GameState_cLeon
MOCK.fireInitGameState(gameMode)
gameState.GameMode = 1
hook("GameStart", gameMode)
eq("keeps the zero when restore_on_exit is disabled", gameMode[PROPERTY], 0)

load()
gameMode = MOCK.makeGameMode({ wait = 45 })
gameState = gameMode.BP_GameState_cLeon
MOCK.fireInitGameState(gameMode)
gameState.GameMode = 1
gsHook("OnRep_GameMode", gameState)
eq("restores through the GameState replication hook", gameMode[PROPERTY], 45)

load()
gameMode = MOCK.makeGameMode({ wait = 45 })
MOCK.fireInitGameState(gameMode)
MOCK.beginMapLoad()
MOCK.fireLoadMap()
gameState = gameMode.BP_GameState_cLeon
gameState.GameMode = 1
hook("GameStart", gameMode)
eq("a map change drops the record of the world being left", gameMode[PROPERTY], 0)

load()
gameMode = MOCK.makeGameMode({ wait = 45 })
MOCK.fireInitGameState(gameMode)
eq("new GameMode instance re-applies", gameMode[PROPERTY], 0)
local second = MOCK.makeGameMode({ wait = 30, address = 2000 })
MOCK.fireInitGameState(second)
eq("second instance is zeroed too", second[PROPERTY], 0)

-- AUD-04: a restore that fails to write must keep the record and be retried,
-- instead of silently forgetting the original value for the rest of the session.
load()
gameMode = MOCK.makeGameMode({ wait = 45 })
gameState = gameMode.BP_GameState_cLeon
MOCK.fireInitGameState(gameMode)
gameState.GameMode = 1
MOCK.world.failNextWrite = true
hook("GameStart", gameMode)
eq("keeps the restore record when the write fails", gameMode[PROPERTY], 0)
hook("GameStart", gameMode)
eq("retries the restore on the next hook", gameMode[PROPERTY], 45)
ok("the failed restore is reported", MOCK.countLog("Update failed") >= 1, MOCK.logText())

-- OTU-09: a transient read failure is not proof of an external edit.
load(nil, { debug_log = true })
gameMode = MOCK.makeGameMode({ wait = 45 })
gameState = gameMode.BP_GameState_cLeon
MOCK.fireInitGameState(gameMode)
gameState.GameMode = 1
MOCK.world.throwOnRead = PROPERTY
hook("GameStart", gameMode)
MOCK.world.throwOnRead = nil
eq("keeps the record when the current timer cannot be read", gameMode[PROPERTY], 0)
ok("explains that the record is kept",
    MOCK.logText():find("keeping the restore record", 1, true) ~= nil, MOCK.logText())
hook("GameStart", gameMode)
eq("restores once the timer is readable again", gameMode[PROPERTY], 45)

-- OTU-04: a write accepted by the engine but followed by a failed read-back must
-- keep a rollback record instead of being forgotten.
load()
gameMode = MOCK.makeGameMode({ wait = 45 })
gameState = gameMode.BP_GameState_cLeon
MOCK.world.armReadFailureAfterWrite = true
MOCK.fireInitGameState(gameMode)
eq("keeps a record when the read-back fails after a write", gameMode[PROPERTY], 0)
gameState.GameMode = 1
hook("GameStart", gameMode)
eq("restores after a write whose read-back failed", gameMode[PROPERTY], 45)

-- OTU-04: a float32 property can read back 0.1 as 0.10000000149; that is
-- a successful write, not a rejection.
load(nil, { target_wait = 0.1 })
gameMode = MOCK.makeGameMode({ wait = 45.0 })
gameState = gameMode.BP_GameState_cLeon
MOCK.world.quantizeToFloat32 = true
MOCK.fireInitGameState(gameMode)
approx("accepts a float32-rounded target_wait", gameMode[PROPERTY], 0.1)
eq("a rounded write is not reported as a failure", MOCK.countLog("Update failed"), 0)
gameState.GameMode = 1
hook("GameStart", gameMode)
approx("restores the original after a rounded write", gameMode[PROPERTY], 45)

-- A write that the engine silently replaces with a different value keeps a
-- record for the value the engine really holds.
load(nil, { debug_log = true })
gameMode = MOCK.makeGameMode({ wait = 45 })
gameState = gameMode.BP_GameState_cLeon
MOCK.world.quantizeWrite = function(value)
    if value == 0 then return 30 end
    return value
end
MOCK.fireInitGameState(gameMode)
eq("records the value the engine stored", gameMode[PROPERTY], 30)
ok("explains the substituted value",
    MOCK.logText():find("recording the stored value", 1, true) ~= nil, MOCK.logText())
gameState.GameMode = 1
hook("GameStart", gameMode)
eq("restores the original after a substituted value", gameMode[PROPERTY], 45)

-- FIX-03: the rollback compares the current timer with the exact value read
-- after the mod's write. A tolerance or narrowing the two read values would
-- treat a nearby external edit as "ours" and overwrite it.
load(nil, { target_wait = 2 })
gameMode = MOCK.makeGameMode({ wait = 45 })
gameState = gameMode.BP_GameState_cLeon
MOCK.fireInitGameState(gameMode)
eq("writes the configured 2", gameMode[PROPERTY], 2)
gameMode[PROPERTY] = 2.00001
gameState.GameMode = 1
hook("GameStart", gameMode)
eq("does not overwrite an external edit near the written value",
    gameMode[PROPERTY], 2.00001)

load(nil, { target_wait = 2 })
gameMode, gameState = MOCK.makeGameMode({ wait = 45 })
MOCK.fireInitGameState(gameMode)
gameMode[PROPERTY] = 2.00000001
gameState.GameMode = 1
hook("GameStart", gameMode)
eq("compares read-back values without losing precision", gameMode[PROPERTY], 2.00000001)

load()
gameMode = MOCK.makeGameMode({ wait = 45 })
gameState = gameMode.BP_GameState_cLeon
MOCK.fireInitGameState(gameMode)
eq("writes zero", gameMode[PROPERTY], 0)
gameMode[PROPERTY] = 0.000005
gameState.GameMode = 1
hook("GameStart", gameMode)
eq("does not overwrite an external edit near zero", gameMode[PROPERTY], 0.000005)

-- A float32-rounded write is still recognised as ours by its exact read-back.
load(nil, { target_wait = 0.1 })
gameMode = MOCK.makeGameMode({ wait = 45.0 })
gameState = gameMode.BP_GameState_cLeon
MOCK.world.quantizeToFloat32 = true
MOCK.fireInitGameState(gameMode)
eq("stores the float32 representation of 0.1",
    gameMode[PROPERTY], MOCK.float32(0.1))
gameState.GameMode = 1
hook("GameStart", gameMode)
eq("restores the original after a float32-rounded write", gameMode[PROPERTY], 45)

-- The one-shot read failure after the write keeps the record with the expected
-- engine representation, and the next hook restores from it.
load(nil, { target_wait = 0.1, debug_log = true })
gameMode = MOCK.makeGameMode({ wait = 45.0 })
gameState = gameMode.BP_GameState_cLeon
MOCK.world.quantizeToFloat32 = true
MOCK.world.armReadFailureAfterWrite = true
MOCK.fireInitGameState(gameMode)
eq("keeps the record when the read-back fails",
    MOCK.countLog("keeping the rollback record"), 1)
gameState.GameMode = 1
hook("GameStart", gameMode)
eq("restores from the expected float32 value", gameMode[PROPERTY], 45)

-- A representable positive target is not "already zero": 0 and 1e-6 are
-- different float32 values.
load(nil, { target_wait = 0.000001 })
gameMode = MOCK.makeGameMode({ wait = 0.0 })
gameState = gameMode.BP_GameState_cLeon
MOCK.world.quantizeToFloat32 = true
MOCK.fireInitGameState(gameMode)
eq("applies a representable positive target over zero",
    gameMode[PROPERTY], MOCK.float32(0.000001))
ok("the small target is not zero", gameMode[PROPERTY] ~= 0)
gameState.GameMode = 1
hook("GameStart", gameMode)
eq("restores the zero original", gameMode[PROPERTY], 0)

load(nil, { target_wait = 2.9 })
gameMode, gameState = MOCK.makeGameMode({ wait = 10 })
MOCK.fireInitGameState(gameMode)
eq("writes only whole seconds to the integer timer", gameMode[PROPERTY], 2)
hook("GameTimerClear", gameMode)
eq("the integer target is stable on the next hook", MOCK.countLog("10 -> 2"), 1)
eq("does not report rounding an integer timer as a rejected write",
    MOCK.countLog("Update failed"), 0)
gameState.GameMode = 1
hook("GameStart", gameMode)
eq("restores the original integer wait", gameMode[PROPERTY], 10)

------------------------------------------------------------------------------
-- Map changes (OTU-05)
--
-- InitGameStatePostHook can run before LoadMapPostHook: a record created for the
-- incoming world must survive the post-load callback, while a record from the
-- world being left must be dropped.
------------------------------------------------------------------------------

load()
local firstWorldMode = MOCK.makeGameMode({ wait = 45 })
MOCK.fireInitGameState(firstWorldMode)
eq("first world is zeroed", firstWorldMode[PROPERTY], 0)
MOCK.beginMapLoad()
local incomingMode = MOCK.makeGameMode({ wait = 45, address = 2000 })
MOCK.fireInitGameState(incomingMode)
eq("incoming world is zeroed before the post-load callback", incomingMode[PROPERTY], 0)
MOCK.fireLoadMap()
local incomingState = incomingMode.BP_GameState_cLeon
incomingState.GameMode = 1
hook("GameStart", incomingMode)
eq("keeps the rollback record created for the incoming world",
    incomingMode[PROPERTY], 45)

load()
gameMode = MOCK.makeGameMode({ wait = 45 })
MOCK.fireInitGameState(gameMode)
MOCK.beginMapLoad()
MOCK.fireLoadMap()
local freshMode = MOCK.makeGameMode({ wait = 45, address = 3000 })
MOCK.fireInitGameState(freshMode)
freshMode.BP_GameState_cLeon.GameMode = 1
hook("GameStart", freshMode)
eq("drops the old world's record and restores the new world's timer",
    freshMode[PROPERTY], 45)

load()
gameMode = MOCK.makeGameMode({ wait = 45 })
gameState = gameMode.BP_GameState_cLeon
MOCK.fireInitGameState(gameMode)
MOCK.beginMapLoad()
MOCK.world.loadMapError = "simulated travel failure"
MOCK.fireLoadMap()
gameState.GameMode = 1
hook("GameStart", gameMode)
eq("a failed map load keeps the existing rollback record", gameMode[PROPERTY], 45)

------------------------------------------------------------------------------
-- Stale GameMode cache (OTU-11)
------------------------------------------------------------------------------

load()
gameMode = MOCK.makeGameMode({ wait = 45 })
MOCK.fireInitGameState(gameMode)
gameMode[PROPERTY] = 21 -- changed by the game or another mod
local _, foreignState = MOCK.makeGameMode({ wait = 45, address = 2000 })
foreignState.AuthorityGameMode = nil
gsHook("OnRep_GameMode", foreignState)
eq("a GameState callback never acts through an unrelated cached GameMode",
    gameMode[PROPERTY], 21)
eq("the stale-callback guard raises no error", #MOCK.errors, 0)

------------------------------------------------------------------------------
-- GameState loss (OTU-08)
------------------------------------------------------------------------------

load()
gameMode = MOCK.makeGameMode({ wait = 45 })
gameState = gameMode.BP_GameState_cLeon
MOCK.fireInitGameState(gameMode)
gameState._valid = false
hook("GameStart", gameMode)
eq("restores the timer when the GameState can no longer be evaluated",
    gameMode[PROPERTY], 45)

------------------------------------------------------------------------------
-- Diagnostics (OTU-25)
------------------------------------------------------------------------------

load()
gameMode = MOCK.makeGameMode({ wait = 45, noWait = true })
MOCK.fireInitGameState(gameMode)
ok("reports a missing timer property without debug_log",
    MOCK.countLog("is missing or unreadable") == 1, MOCK.logText())
hook("GameStart", gameMode)
eq("reports a missing timer property only once", MOCK.countLog("is missing or unreadable"), 1)
eq("a missing timer property raises no error", #MOCK.errors, 0)

------------------------------------------------------------------------------
-- Failure handling
------------------------------------------------------------------------------

load()
gameMode = MOCK.makeGameMode({ wait = 45, throwOnWrite = PROPERTY })
MOCK.fireInitGameState(gameMode)
eq("a throwing property write does not abort the hook", #MOCK.errors, 0)
ok("a throwing write is reported", MOCK.countLog("Update failed") >= 1, MOCK.logText())

load()
gameMode = MOCK.makeGameMode({ wait = 45, rejectWrite = PROPERTY })
MOCK.fireInitGameState(gameMode)
eq("a rejected write does not abort the hook", #MOCK.errors, 0)
ok("a rejected write is reported once", MOCK.countLog("Update failed") == 1, MOCK.logText())

-- AUD-14: UE4SS' print already ends the line, so the mod must not add "\n".
load()
eq("does not add its own newlines to the log", countTrailingNewlines(), 0)

------------------------------------------------------------------------------
-- Loading without the debug library (AUD-11, OTU-14)
--
-- resolve_mod_root() must not throw when `debug` is absent, and the helper
-- modules are still loadable through require.
------------------------------------------------------------------------------

MOCK.reset()
MOCK.installGlobals()
local savedDebug = debug
debug = nil
local loadedWithoutDebug, debugError = pcall(dofile, MAIN)
debug = savedDebug
ok("loads without the debug library", loadedWithoutDebug, debugError)
eq("installs the hooks without the debug library", MOCK.hookCount(), 7)

-- The fallback path: require is unavailable but dofile still works.
load({ failHelperRequire = true })
eq("falls back to dofile when require is unavailable", MOCK.hookCount(), 7)
ok("the fallback still loads the helper",
    MOCK.logText():find("cannot load", 1, true) == nil, MOCK.logText())

------------------------------------------------------------------------------
-- Summary
------------------------------------------------------------------------------

out(string.format("\n%d passed, %d failed", pass, fail))
if fail > 0 then
    out("FAILURES:")
    for _, message in ipairs(failures) do out("  - " .. message) end
end
HARNESS_PASSED = pass
HARNESS_FAILED = fail
