-- Behaviour specification for ObservationTimeUnlocker.
--
-- Runs the real Scripts/main.lua against tests/mock_ue4ss.lua and asserts what
-- the mod does to the game timer in each situation. Executed by
-- tests/run_tests.py through the lupa Lua runtime; it can also be run manually
-- from any Lua 5.4+ interpreter that defines OTU_MAIN (path to Scripts/main.lua).

local MAIN = OTU_MAIN
if type(MAIN) ~= "string" then
    error("OTU_MAIN must be set to the path of Scripts/main.lua")
end

local GAMEMODE_PATH = "/Game/BluePrints/cLeon/BP_GameMode_cLeon.BP_GameMode_cLeon_C"
local GAMESTATE_PATH = "/Game/BluePrints/cLeon/BP_GameState_cLeon.BP_GameState_cLeon_C"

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

local function hook(name, gm)
    return MOCK.fireHook(GAMEMODE_PATH .. ":" .. name, gm)
end

local function gsHook(name, gs)
    return MOCK.fireHook(GAMESTATE_PATH .. ":" .. name, gs)
end

----------------------------------------------------------------------------
-- Hook installation
----------------------------------------------------------------------------

load()
eq("installs all seven Blueprint hooks", MOCK.hookCount(), 7)
eq("registers the init-game-state callback", #MOCK.initGameStateCallbacks, 1)
eq("registers the load-map callback", #MOCK.loadMapCallbacks, 1)
ok("logs the version banner", MOCK.logText():find("v1.0.0 loaded", 1, true) ~= nil, MOCK.logText())
eq("no Lua errors during load", #MOCK.errors, 0)

----------------------------------------------------------------------------
-- Applying the timer
----------------------------------------------------------------------------

load()
local gm = MOCK.makeGameMode({ wait = 45 })
MOCK.fireInitGameState(gm)
eq("zeros the wait for a private Chicken host", gm.ChickenHunterWait, 0)
eq("apply produces no Lua errors", #MOCK.errors, 0)

load()
gm = MOCK.makeGameMode({ wait = 45 })
MOCK.fireInitGameState(gm)
hook("GameStart", gm)
hook("GameTimerClear", gm)
eq("repeated hooks stay idempotent", gm.ChickenHunterWait, 0)
eq("apply is logged once", MOCK.countLog("-> 0"), 1)

load()
gm = MOCK.makeGameMode({ wait = 45 })
local okApply = pcall(MOCK.fireInitGameState, gm)
ok("init hook does not raise", okApply)
ok("apply is logged with the original value", MOCK.logText():find("45 -> 0", 1, true) ~= nil, MOCK.logText())

----------------------------------------------------------------------------
-- Session policy (fail closed)
----------------------------------------------------------------------------

for _, session in ipairs({ "public", "tags37", "unavailable", "nosettings", "badesettings",
                           "badtype", "tagobject", "probeerror", "tagunreadable" }) do
    load({ session = session })
    gm = MOCK.makeGameMode({ wait = 45 })
    MOCK.fireInitGameState(gm)
    eq("leaves the wait alone for session '" .. session .. "'", gm.ChickenHunterWait, 45)
end

load({ session = "public" }, { require_private_session = false })
gm = MOCK.makeGameMode({ wait = 45 })
MOCK.fireInitGameState(gm)
eq("applies in a public session when the policy is disabled", gm.ChickenHunterWait, 0)

load({ hasSubsystem = false })
gm = MOCK.makeGameMode({ wait = 45 })
MOCK.fireInitGameState(gm)
eq("stays closed when the session cannot be inspected", gm.ChickenHunterWait, 45)

load({ hasSubsystem = false }, { allow_unverified_session = true })
gm = MOCK.makeGameMode({ wait = 45 })
MOCK.fireInitGameState(gm)
eq("applies without a session when explicitly allowed", gm.ChickenHunterWait, 0)

----------------------------------------------------------------------------
-- Non-Chicken modes, clients, foreign classes
----------------------------------------------------------------------------

load()
gm = MOCK.makeGameMode({ wait = 45, gameMode = 1 })
MOCK.fireInitGameState(gm)
eq("leaves the wait alone outside Chicken mode", gm.ChickenHunterWait, 45)

load()
gm = MOCK.makeGameMode({ wait = 45, authority = false })
MOCK.fireInitGameState(gm)
eq("leaves the wait alone for a non-authoritative client", gm.ChickenHunterWait, 45)

load()
gm = MOCK.makeGameMode({ wait = 45, class = "BP_GameMode_Other_C" })
MOCK.fireInitGameState(gm)
eq("leaves the wait alone for another GameMode class", gm.ChickenHunterWait, 45)

load()
gm = MOCK.makeGameMode({ wait = 45, noGameState = true })
MOCK.fireInitGameState(gm)
eq("survives a GameMode without a GameState pointer", gm.ChickenHunterWait, 45)

----------------------------------------------------------------------------
-- Config surface
----------------------------------------------------------------------------

load(nil, { enabled = false })
gm = MOCK.makeGameMode({ wait = 45 })
MOCK.fireInitGameState(gm)
eq("respects enabled = false", gm.ChickenHunterWait, 45)

load(nil, { target_wait = 5 })
gm = MOCK.makeGameMode({ wait = 45 })
MOCK.fireInitGameState(gm)
eq("writes a custom target_wait", gm.ChickenHunterWait, 5)

load(nil, { target_wait = -3 })
gm = MOCK.makeGameMode({ wait = 45 })
MOCK.fireInitGameState(gm)
eq("rejects a negative target_wait", gm.ChickenHunterWait, 0)

load(nil, { target_wait = "soon" })
gm = MOCK.makeGameMode({ wait = 45 })
MOCK.fireInitGameState(gm)
eq("rejects a non-numeric target_wait", gm.ChickenHunterWait, 0)

load(nil, { debug_log = true })
gm = MOCK.makeGameMode({ wait = 45, gameMode = 1 })
MOCK.fireInitGameState(gm)
ok("debug_log explains a skipped apply", MOCK.logText():find("not applying", 1, true) ~= nil, MOCK.logText())

----------------------------------------------------------------------------
-- Restoring the original value
----------------------------------------------------------------------------

load()
gm = MOCK.makeGameMode({ wait = 45 })
local gs = gm.BP_GameState_cLeon
MOCK.fireInitGameState(gm)
eq("wait is zeroed before the restore check", gm.ChickenHunterWait, 0)
gs.GameMode = 1
hook("GameStart", gm)
eq("restores the original wait when leaving Chicken mode", gm.ChickenHunterWait, 45)

load()
gm = MOCK.makeGameMode({ wait = 45 })
gs = gm.BP_GameState_cLeon
MOCK.fireInitGameState(gm)
gm.ChickenHunterWait = 12
gs.GameMode = 1
hook("GameStart", gm)
eq("does not overwrite an externally edited timer", gm.ChickenHunterWait, 12)

load(nil, { restore_on_exit = false })
gm = MOCK.makeGameMode({ wait = 45 })
gs = gm.BP_GameState_cLeon
MOCK.fireInitGameState(gm)
gs.GameMode = 1
hook("GameStart", gm)
eq("keeps the zero when restore_on_exit is disabled", gm.ChickenHunterWait, 0)

load()
gm = MOCK.makeGameMode({ wait = 45 })
gs = gm.BP_GameState_cLeon
MOCK.fireInitGameState(gm)
gs.GameMode = 1
gsHook("OnRep_GameMode", gs)
eq("restores through the GameState replication hook", gm.ChickenHunterWait, 45)

load()
gm = MOCK.makeGameMode({ wait = 45 })
MOCK.fireInitGameState(gm)
MOCK.fireLoadMap()
gm.ChickenHunterWait = 45 -- a new map resets the timer server-side
gs = gm.BP_GameState_cLeon
gs.GameMode = 1
hook("GameStart", gm)
eq("map change clears the restore record", gm.ChickenHunterWait, 45)

load()
gm = MOCK.makeGameMode({ wait = 45 })
MOCK.fireInitGameState(gm)
eq("new GameMode instance re-applies", gm.ChickenHunterWait, 0)
local second = MOCK.makeGameMode({ wait = 30, address = 2000 })
MOCK.fireInitGameState(second)
eq("second instance is zeroed too", second.ChickenHunterWait, 0)

----------------------------------------------------------------------------
-- Failure handling
----------------------------------------------------------------------------

load()
gm = MOCK.makeGameMode({ wait = 45, throwOn = "ChickenHunterWait" })
MOCK.fireInitGameState(gm)
eq("a throwing property read does not abort the hook", #MOCK.errors, 0)

load()
gm = MOCK.makeGameMode({ wait = 45, rejectWrite = "ChickenHunterWait" })
MOCK.fireInitGameState(gm)
eq("a rejected write does not abort the hook", #MOCK.errors, 0)
ok("a rejected write is reported once", MOCK.countLog("Update failed") == 1, MOCK.logText())

load({ missingHookPath = GAMEMODE_PATH .. ":GameTimerClear" })
eq("skips a hook that cannot be resolved", MOCK.hookCount(), 6)
ok("schedules a retry", #MOCK.delayed > 0)
MOCK.world.missingHookPath = nil
MOCK.flushDelays()
eq("installs the missing hook on retry", MOCK.hookCount(), 7)

load({ hookRegistrationFails = true })
eq("survives a failing RegisterHook", MOCK.hookCount(), 0)
ok("reports the hook failure", MOCK.logText():find("hook unavailable", 1, true) ~= nil, MOCK.logText())
eq("hook failure does not raise", #MOCK.errors, 0)

----------------------------------------------------------------------------
-- Summary
----------------------------------------------------------------------------

out(string.format("\n%d passed, %d failed", pass, fail))
if fail > 0 then
    out("FAILURES:")
    for _, message in ipairs(failures) do out("  - " .. message) end
end
HARNESS_PASSED = pass
HARNESS_FAILED = fail
