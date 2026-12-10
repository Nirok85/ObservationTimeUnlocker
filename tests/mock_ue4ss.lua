-- Mock UE4SS environment for ObservationTimeUnlocker tests.
--
-- The mod file is executed unchanged against this shim: every global the mod
-- touches (print, dofile, StaticFindObject, FName, RegisterHook, the init/load
-- hooks and the delayed-execution helpers) is replaced by a controllable fake.
-- Tests drive scenarios by mutating MOCK.world and MOCK.userConfig.
--
-- This is a test-only file and is not shipped in the release archive.

local real_dofile = dofile
local real_print = print

MOCK = {
    -- The unmodified print, so the test report reaches stdout even though the
    -- mod's print is redirected into MOCK.log.
    realPrint = real_print,
    log = {},
    hooks = {},
    initGameStateCallbacks = {},
    loadMapCallbacks = {},
    delayed = {},
    errors = {},
    userConfig = {},
    missingObjects = {},
    world = {
        session = "private",   -- private | public | tags37 | unavailable | nosettings | badesettings | badtype | tagobject | probeerror | tagunreadable
        gameMode = 3,
        hasSubsystem = true,
        hasSession = true,
        hookRegistrationFails = false,
        missingHookPath = nil,
    },
}

function MOCK.reset()
    MOCK.log = {}
    MOCK.hooks = {}
    MOCK.initGameStateCallbacks = {}
    MOCK.loadMapCallbacks = {}
    MOCK.delayed = {}
    MOCK.errors = {}
    MOCK.userConfig = {}
    MOCK.missingObjects = {}
    MOCK.world = {
        session = "private",
        gameMode = 3,
        hasSubsystem = true,
        hasSession = true,
        hookRegistrationFails = false,
        missingHookPath = nil,
    }
end

function MOCK.clearLog()
    MOCK.log = {}
end

function MOCK.logText()
    return table.concat(MOCK.log, "")
end

function MOCK.countLog(needle)
    local n = 0
    for _, line in ipairs(MOCK.log) do
        if line:find(needle, 1, true) then n = n + 1 end
    end
    return n
end

----------------------------------------------------------------------------
-- Minimal UObject fakes
----------------------------------------------------------------------------

local function classNameObject(name)
    return {
        GetFName = function(self)
            return { ToString = function() return name end }
        end,
    }
end

local function invalidObject()
    return { IsValid = function(self) return false end }
end
MOCK.invalidObject = invalidObject

-- opts:
--   wait            initial ChickenHunterWait (default 45)
--   gameMode        GameState.GameMode (default MOCK.world.gameMode)
--   authority       HasAuthority (default true)
--   class           class name (default "BP_GameMode_cLeon_C")
--   address         object address (default 1000)
--   gameStateValid  GameState.IsValid (default true)
--   noGameState     omit BP_GameState_cLeon entirely
--   throwOn         property name whose read raises an error
--   throwOnWrite    property name whose write raises an error
--   rejectWrite     property name whose write is silently ignored
--
-- Properties live in `data` behind __index/__newindex so the fault injection
-- above also fires for keys that already hold a value (a raw Lua table would
-- bypass __newindex for those, silently hiding the failure being tested).
function MOCK.makeGameMode(opts)
    opts = opts or {}
    local data = {
        ChickenHunterWait = opts.wait == nil and 45 or opts.wait,
    }

    local gs = {
        _valid = opts.gameStateValid ~= false,
        GameMode = opts.gameMode == nil and MOCK.world.gameMode or opts.gameMode,
    }
    gs.IsValid = function(self) return self._valid == true end
    if not opts.noGameState then
        data.BP_GameState_cLeon = gs
    end
    gs.AuthorityGameMode = nil -- set below once gm exists

    local methods = {
        IsValid = function(self) return true end,
        HasAuthority = function(self) return opts.authority ~= false end,
        GetAddress = function(self) return opts.address or 1000 end,
        GetClass = function(self) return classNameObject(opts.class or "BP_GameMode_cLeon_C") end,
    }

    local gm = setmetatable({}, {
        __index = function(_, key)
            if key == opts.throwOn then
                error("simulated read failure for " .. tostring(key), 0)
            end
            if methods[key] ~= nil then return methods[key] end
            return data[key]
        end,
        __newindex = function(_, key, value)
            if key == opts.throwOnWrite then
                error("simulated write failure for " .. tostring(key), 0)
            end
            if key == opts.rejectWrite then
                return -- silently ignored, like an engine-protected property
            end
            data[key] = value
        end,
    })

    gs.AuthorityGameMode = gm
    return gm, gs
end

----------------------------------------------------------------------------
-- Session reflection fakes
----------------------------------------------------------------------------

local function makeSettings()
    local mode = MOCK.world.session
    local settings = { _entries = {} }

    local privateType, privateBool = 9, true
    local tagType, tagValue = 6, "SessionTag: FriendInvite"
    if mode == "public" then privateBool = false end
    if mode == "tags37" then tagValue = "SearchTag_37,SessionTag: Private" end
    if mode == "badtype" then privateType = 8 end
    if mode == "tagobject" then tagValue = { ToString = function(self) return "SearchTag_37" end } end
    if mode == "tagunreadable" then tagValue = nil end

    settings._entries.IsPrivate = { Type = privateType, AsBool = privateBool }
    settings._entries.SessionTag = { Type = tagType, AsString = tagValue }

    settings.Contains = function(self, fname)
        local name = fname and fname._name or fname
        return self._entries[name] ~= nil
    end
    settings.Find = function(self, fname)
        local name = fname and fname._name or fname
        if mode == "probeerror" then
            error("simulated reflection failure", 0)
        end
        local entry = self._entries[name]
        if entry == nil then return nil end
        return {
            get = function() return { Data = entry } end,
        }
    end
    settings.IsValid = function(self) return true end

    if mode == "badesettings" then
        return { IsValid = function() return true end,
                 Contains = function() return false end,
                 Find = function() return nil end }
    end
    return settings
end

local function makeSession()
    local settings = makeSettings()
    local session = {
        IsValid = function(self) return true end,
        GetValue = function(self) return { Settings = settings } end,
    }
    return session
end

local function makeSubsystem()
    local session = makeSession()
    return {
        IsValid = function(self) return true end,
        GetSessionSettings = function(self, fname)
            if MOCK.world.session == "nosettings" then return invalidObject() end
            return session
        end,
    }
end

function MOCK.installGlobals()
    print = function(...)
        local parts = {}
        for i = 1, select("#", ...) do
            parts[#parts + 1] = tostring((select(i, ...)))
        end
        MOCK.log[#MOCK.log + 1] = table.concat(parts, " ")
    end

    -- config.lua is supplied by the test instead of read from disk.
    dofile = function(path)
        if type(path) == "string" and path:match("[\\/]config%.lua$") then
            return MOCK.userConfig
        end
        return real_dofile(path)
    end

    FName = function(name)
        return { _name = name, ToString = function(self) return self._name end }
    end

    StaticFindObject = function(path)
        if path == "/Script/Engine.Default__SubsystemBlueprintLibrary" then
            if not MOCK.world.hasSubsystem or MOCK.world.session == "unavailable" then
                return invalidObject()
            end
            return {
                IsValid = function(self) return true end,
                GetGameInstanceSubsystem = function(self, context, class)
                    return makeSubsystem()
                end,
            }
        end
        if path == "/Script/OnlineSubsystemBlueprints.OnlineSessionSubsystem" then
            if not MOCK.world.hasSubsystem or MOCK.world.session == "unavailable" then
                return invalidObject()
            end
            return { IsValid = function(self) return true end, _class = "OnlineSessionSubsystem" }
        end
        if MOCK.missingObjects[path] or MOCK.world.missingHookPath == path then
            return invalidObject()
        end
        -- Blueprint UFunction stand-in.
        return { IsValid = function(self) return true end, _path = path }
    end

    RegisterHook = function(path, callback)
        if MOCK.world.hookRegistrationFails then
            error("simulated RegisterHook failure", 0)
        end
        MOCK.hooks[path] = callback
        return #MOCK.hooks
    end

    RegisterInitGameStatePostHook = function(callback)
        MOCK.initGameStateCallbacks[#MOCK.initGameStateCallbacks + 1] = callback
    end

    RegisterLoadMapPostHook = function(callback)
        MOCK.loadMapCallbacks[#MOCK.loadMapCallbacks + 1] = callback
    end

    -- Delayed work is queued; tests flush it explicitly.
    ExecuteInGameThreadWithDelay = function(delay, callback)
        MOCK.delayed[#MOCK.delayed + 1] = { delay = delay, callback = callback }
    end

    ExecuteWithDelay = function(delay, callback)
        MOCK.delayed[#MOCK.delayed + 1] = { delay = delay, callback = callback }
    end

    ExecuteInGameThread = function(callback)
        callback()
    end
end

----------------------------------------------------------------------------
-- Driving the mod
----------------------------------------------------------------------------

local function contextFor(object)
    return { get = function() return object end }
end

function MOCK.fireInitGameState(gameMode)
    for _, callback in ipairs(MOCK.initGameStateCallbacks) do
        local ok, err = pcall(callback, contextFor(gameMode))
        if not ok then MOCK.errors[#MOCK.errors + 1] = tostring(err) end
    end
end

function MOCK.fireLoadMap()
    for _, callback in ipairs(MOCK.loadMapCallbacks) do
        local ok, err = pcall(callback)
        if not ok then MOCK.errors[#MOCK.errors + 1] = tostring(err) end
    end
end

function MOCK.fireHook(path, gameMode)
    local callback = MOCK.hooks[path]
    if callback == nil then
        MOCK.errors[#MOCK.errors + 1] = "hook not installed: " .. tostring(path)
        return false
    end
    local ok, err = pcall(callback, contextFor(gameMode))
    if not ok then MOCK.errors[#MOCK.errors + 1] = tostring(err) end
    return ok
end

function MOCK.flushDelays(limit)
    local budget = limit or 100
    while #MOCK.delayed > 0 and budget > 0 do
        local next_item = table.remove(MOCK.delayed, 1)
        local ok, err = pcall(next_item.callback)
        if not ok then MOCK.errors[#MOCK.errors + 1] = tostring(err) end
        budget = budget - 1
    end
    return budget
end

function MOCK.hookCount()
    local n = 0
    for _ in pairs(MOCK.hooks) do n = n + 1 end
    return n
end

return MOCK
