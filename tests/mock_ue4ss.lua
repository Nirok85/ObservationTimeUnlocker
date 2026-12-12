-- Mock UE4SS environment for ObservationTimeUnlocker tests.
--
-- The mod file is executed unchanged against this shim: every global the mod
-- touches (print, require/dofile, StaticFindObject, FName, RegisterHook, the
-- init/load hooks and the delayed-execution helpers) is replaced by a
-- controllable fake. Tests drive scenarios by mutating MOCK.world and
-- MOCK.userConfig.
--
-- The session-settings fake mirrors the REAL UE4SS 4.0.0 shape by default: a
-- plain Lua table of wrapped key/value pairs (RemoteUnrealParam keys and
-- LocalUnrealParam values, both needing :get()). A live in-game audit of the
-- companion SizeScoreMod recorded that shape for this game. `settingsShape =
-- "tmap"` switches to the TMap-like object older UE4SS builds returned.
--
-- Script hooks are modelled the way UE4SS 4.0.0 really stores them: keyed by the
-- object name chain, not by the UFunction instance. They therefore keep firing
-- after a map change and must not be registered twice (LuaMod.cpp,
-- m_script_hook_callbacks + get_object_names).
--
-- This is a test-only file and is not shipped in the release archive.

local real_dofile = dofile
local real_print = print
local real_io = io
local real_require = require

MOCK = {
    -- The unmodified print, so the test report reaches stdout even though the
    -- mod's print is redirected into MOCK.log.
    realPrint = real_print,
    log = {},
    hooks = {},
    unregistered = {},
    -- Every RegisterHook call, including a repeat on a path that is already
    -- hooked. `hooks` is keyed by path, so it can only ever show 7.
    hookRegistrations = 0,
    initGameStateCallbacks = {},
    loadMapCallbacks = {},
    delayed = {},
    errors = {},
    userConfig = {},
    missingObjects = {},
    -- Files main.lua wrote through io.open(path, "w"), path -> { text = ... }.
    writtenFiles = {},
    -- Module names passed to require(), in order (OTU-14).
    requiredModules = {},
    -- Calls to the game's Conv_FOnlineSessionSettingBPToString helper (FIX-04).
    converterCalls = 0,
    world = {},
}

local function freshWorld()
    return {
        -- Session modes: private | public | publicnotag | tags37 | unavailable |
        -- nosettings | badesettings | badtype | badbool | tagobject |
        -- tagunreadable | tagempty | probeerror
        session = "private",
        settingsShape = "table",  -- table (real UE4SS 4.0.0) | tmap (older builds)
        -- ENetMode as Unreal defines it: 0 standalone, 1 dedicated, 2 listen,
        -- 3 client. Anything else is "not a mode" and the mod must treat it as
        -- unknown (FIX-01).
        netMode = 0,
        netModeError = false,     -- GetNetMode raises: the mode is unreadable
        -- Conv_FOnlineSessionSettingBPToString result: a string, "" for nothing,
        -- { object = "text" } for an FString-like object. nil returns "".
        converterResult = nil,
        converterFails = false,
        gameMode = 3,
        hasSubsystem = true,
        hasSession = true,
        -- Identity of the current UWorld, bumped by fireLoadMap. A GameMode
        -- captures the world object that existed when it was created.
        worldAddress = 1,
        hookRegistrationFails = false,
        missingHookPath = nil,
        configFileExists = true,
        configOpenErrno = nil,       -- e.g. 13: the file exists but cannot be read
        configWriteFails = false,    -- io.open(path, "w") fails
        configWriteFailsDuringWrite = false,
        configCloseFails = false,
        failNextWrite = false,       -- one-shot write failure for the next property write
        throwOnRead = nil,           -- property name whose read always raises
        armReadFailureAfterWrite = false, -- next read of ChickenHunterWait raises once
        readFailureArmed = false,
        scheduleFails = false,       -- ExecuteInGameThreadWithDelay raises
        loadMapError = "",           -- non-empty: simulate a failed map load
        quantizeWrite = nil,         -- function(value) -> what the engine stores
        quantizeToFloat32 = false,   -- store ChickenHunterWait as float32
        failHelperRequire = false,   -- require("otu_session"/"config_defaults") raises
    }
end

function MOCK.reset()
    MOCK.log = {}
    MOCK.hooks = {}
    MOCK.unregistered = {}
    MOCK.hookRegistrations = 0
    MOCK.initGameStateCallbacks = {}
    MOCK.loadMapCallbacks = {}
    MOCK.delayed = {}
    MOCK.errors = {}
    MOCK.userConfig = {}
    MOCK.missingObjects = {}
    MOCK.writtenFiles = {}
    MOCK.requiredModules = {}
    MOCK.converterCalls = 0
    MOCK.world = freshWorld()
end

function MOCK.clearLog()
    MOCK.log = {}
end

function MOCK.logText()
    -- One entry per print() call, so they are joined as lines.
    return table.concat(MOCK.log, "\n")
end

function MOCK.countLog(needle)
    local n = 0
    for _, line in ipairs(MOCK.log) do
        if line:find(needle, 1, true) then n = n + 1 end
    end
    return n
end

function MOCK.countWrittenFiles()
    local total = 0
    for _ in pairs(MOCK.writtenFiles) do total = total + 1 end
    return total
end

-- The engine field is float32; the mock can round writes the same way so tests
-- exercise the representation the mod has to compare against (FIX-03).
function MOCK.float32(value)
    if type(value) ~= "number" then return value end
    local okPack, packed = pcall(string.pack, "f", value)
    if not okPack then return value end
    local okUnpack, rounded = pcall(string.unpack, "f", packed)
    if okUnpack then return rounded end
    return value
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

local function makeWorldObject(address)
    return {
        IsValid = function(self) return true end,
        GetAddress = function(self) return address end,
    }
end
MOCK.makeWorldObject = makeWorldObject

-- opts:
--   wait             initial ChickenHunterWait (default 45); nil with noWait
--   noWait           omit ChickenHunterWait entirely
--   gameMode         GameState.GameMode (default MOCK.world.gameMode)
--   authority        HasAuthority (default true)
--   class            class name (default "BP_GameMode_cLeon_C")
--   address          object address (default 1000)
--   worldAddress     world identity (default MOCK.world.worldAddress at creation)
--   netMode          GameState net mode (default MOCK.world.netMode)
--   gameStateValid   GameState.IsValid (default true)
--   noGameState      omit BP_GameState_cLeon entirely
--   throwOnWrite     property name whose write raises an error
--   rejectWrite      property name whose write is silently ignored
--
-- Properties live in `data` behind __index/__newindex so the fault injection
-- above also fires for keys that already hold a value (a raw Lua table would
-- bypass __newindex for those, silently hiding the failure being tested).
function MOCK.makeGameMode(opts)
    opts = opts or {}
    local data = {}
    if not opts.noWait then
        data.ChickenHunterWait = opts.wait == nil and 45 or opts.wait
    end

    local worldObject = makeWorldObject(
        opts.worldAddress == nil and MOCK.world.worldAddress or opts.worldAddress)
    local gs = {
        _valid = opts.gameStateValid ~= false,
        GameMode = opts.gameMode == nil and MOCK.world.gameMode or opts.gameMode,
    }
    gs.IsValid = function(self) return self._valid == true end
    gs.GetAddress = function(self) return (opts.address or 1000) + 1 end
    gs.GetNetMode = function(self)
        if MOCK.world.netModeError then
            error("simulated net mode read failure", 0)
        end
        if opts.netMode ~= nil then return opts.netMode end
        return MOCK.world.netMode
    end
    if not opts.noGameState then
        data.BP_GameState_cLeon = gs
    end
    gs.AuthorityGameMode = nil -- set below once gm exists

    local methods = {
        IsValid = function(self) return true end,
        HasAuthority = function(self) return opts.authority ~= false end,
        GetAddress = function(self) return opts.address or 1000 end,
        GetWorld = function(self) return worldObject end,
        GetClass = function(self) return classNameObject(opts.class or "BP_GameMode_cLeon_C") end,
    }

    local gm = setmetatable({}, {
        __index = function(_, key)
            if MOCK.world.throwOnRead == key then
                error("simulated read failure for " .. tostring(key), 0)
            end
            if key == "ChickenHunterWait" and MOCK.world.readFailureArmed then
                MOCK.world.readFailureArmed = false
                error("simulated read failure after write", 0)
            end
            if methods[key] ~= nil then return methods[key] end
            return data[key]
        end,
        __newindex = function(_, key, value)
            if MOCK.world.failNextWrite then
                MOCK.world.failNextWrite = false
                error("simulated one-shot write failure for " .. tostring(key), 0)
            end
            if key == opts.throwOnWrite then
                error("simulated write failure for " .. tostring(key), 0)
            end
            if key == opts.rejectWrite then
                return -- silently ignored, like an engine-protected property
            end
            if key == "ChickenHunterWait" and MOCK.world.quantizeToFloat32 then
                value = MOCK.float32(value)
            end
            if key == "ChickenHunterWait" and type(MOCK.world.quantizeWrite) == "function" then
                value = MOCK.world.quantizeWrite(value)
            end
            data[key] = value
            if key == "ChickenHunterWait" and MOCK.world.armReadFailureAfterWrite then
                MOCK.world.armReadFailureAfterWrite = false
                MOCK.world.readFailureArmed = true
            end
        end,
    })

    gs.AuthorityGameMode = gm
    return gm, gs
end

----------------------------------------------------------------------------
-- Session reflection fakes
----------------------------------------------------------------------------

-- Value struct as the engine marshals it: `.Data` carries Type/AsBool/AsString.
local function sessionFields()
    local mode = MOCK.world.session
    local private = { Data = { Type = 9, AsBool = true } }
    local tag = { Data = { Type = 6, AsString = "SessionTag: FriendInvite" } }
    if mode == "public" or mode == "publicnotag" then private.Data.AsBool = false end
    if mode == "tags37" then tag.Data.AsString = "SearchTag_37,SessionTag: Private" end
    if mode == "badtype" then private.Data.Type = 8 end
    if mode == "badbool" then private.Data.AsBool = nil end
    if mode == "tagobject" then
        tag.Data.AsString = { ToString = function() return "SearchTag_37" end }
    end
    if mode == "tagunreadable" or mode == "publicnotag" then tag.Data.AsString = nil end
    if mode == "tagempty" then tag.Data.AsString = "" end
    local fields = { IsPrivate = private, SessionTag = tag }
    if mode == "crossplay" or mode == "crossplaywithouttag" then
        fields.CrossPlay = { Data = { Type = 9, AsBool = true } }
    elseif mode == "crossplayoff" then
        fields.CrossPlay = { Data = { Type = 9, AsBool = false } }
    elseif mode == "crossplayunreadable" then
        fields.CrossPlay = { Data = { Type = 9 } }
    end
    if mode == "crossplaywithouttag" then fields.SessionTag = nil end
    return fields
end

local function keyWrapper(name)
    return {
        get = function()
            return { ToString = function() return name end }
        end,
    }
end

local function valueWrapper(struct)
    return { get = function() return struct end }
end

-- REAL UE4SS 4.0.0 shape: a plain Lua table of wrapped pairs.
local function makeTableSettings()
    local fields = sessionFields()
    local settings = {}
    for name, struct in pairs(fields) do
        settings[keyWrapper(name)] = valueWrapper(struct)
    end
    return settings
end

-- Older UE4SS shape: a TMap-like object.
local function makeTMapSettings()
    local fields = sessionFields()
    local settings = {
        _entries = fields,
        IsValid = function(self) return true end,
        Contains = function(self, fname)
            local name = fname and fname._name or fname
            return self._entries[name] ~= nil
        end,
        Find = function(self, fname)
            if MOCK.world.session == "probeerror" then
                error("simulated reflection failure", 0)
            end
            local name = fname and fname._name or fname
            local struct = self._entries[name]
            if struct == nil then return nil end
            return { get = function() return struct end }
        end,
    }
    if MOCK.world.session == "badesettings" then
        return {
            IsValid = function() return true end,
            Contains = function() return false end,
            Find = function() return nil end,
        }
    end
    return settings
end

local function makeSettings()
    if MOCK.world.session == "badesettings" and MOCK.world.settingsShape ~= "tmap" then
        return {} -- iterable but empty
    end
    if MOCK.world.settingsShape == "tmap" then
        return makeTMapSettings()
    end
    return makeTableSettings()
end

local function makeSession()
    local settings = makeSettings()
    return {
        IsValid = function(self) return true end,
        GetValue = function(self)
            if MOCK.world.session == "probeerror" then
                error("simulated reflection failure", 0)
            end
            return { Settings = settings }
        end,
    }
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

----------------------------------------------------------------------------
-- Globals
----------------------------------------------------------------------------

function MOCK.installGlobals()
    print = function(...)
        local parts = {}
        for i = 1, select("#", ...) do
            parts[#parts + 1] = tostring((select(i, ...)))
        end
        MOCK.log[#MOCK.log + 1] = table.concat(parts, " ")
    end

    -- UE4SS 4.0.0 installs a Unicode-aware module searcher; the test harness
    -- reproduces the same interface by resolving the mod's own modules itself.
    require = function(name)
        MOCK.requiredModules[#MOCK.requiredModules + 1] = name
        if name == "otu_session" or name == "config_defaults" then
            if MOCK.world.failHelperRequire then
                error("simulated require failure for " .. name, 0)
            end
            local main = OTU_MAIN
            local directory = type(main) == "string"
                and main:match("^(.*)[\\/]main%.lua$") or nil
            if directory then return real_dofile(directory .. "/" .. name .. ".lua") end
            error("cannot resolve module " .. tostring(name), 0)
        end
        if name == "config" then return MOCK.userConfig end
        return real_require(name)
    end

    -- config.lua is supplied by the test instead of read from disk.
    dofile = function(path)
        if type(path) == "string" and path:match("[\\/]config%.lua$") then
            return MOCK.userConfig
        end
        return real_dofile(path)
    end

    -- main.lua creates Scripts/config.lua on first launch when it is absent.
    -- Only that one path is virtualised; every other io use still goes to the
    -- real library.
    io = setmetatable({
        open = function(path, mode)
            if type(path) == "string" and path:match("[\\/]config%.lua$") then
                if type(mode) == "string" and mode:find("w", 1, true) then
                    if MOCK.world.configWriteFails then
                        return nil, "Permission denied"
                    end
                    local buffer = { text = "" }
                    buffer.write = function(self, text)
                        if MOCK.world.configWriteFailsDuringWrite then
                            return nil, "simulated disk full"
                        end
                        self.text = self.text .. tostring(text)
                        return self
                    end
                    buffer.close = function(self)
                        if MOCK.world.configCloseFails then return nil, "simulated close failure" end
                        return true
                    end
                    MOCK.writtenFiles[path] = buffer
                    return buffer
                end
                if MOCK.world.configOpenErrno then
                    return nil, "Permission denied", MOCK.world.configOpenErrno
                end
                if MOCK.world.configFileExists then
                    return { close = function() return true end }
                end
                return nil, "No such file or directory", 2
            end
            return real_io.open(path, mode)
        end,
    }, { __index = real_io })

    FName = function(name)
        return { _name = name, ToString = function(self) return self._name end }
    end

    StaticFindObject = function(path)
        if path == "/Script/Engine.Default__KismetSystemLibrary" then
            if MOCK.world.kismetStandalone == nil then return invalidObject() end
            return {
                IsValid = function() return true end,
                IsStandalone = function() return MOCK.world.kismetStandalone end,
            }
        end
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
        if path == "/Script/OnlineSubsystemBlueprints.Default__RedpointOSSv1BlueprintFunctionLibrary" then
            -- The game's own session-setting-to-text helper, used as the
            -- SessionTag fallback when AsString is empty or unreadable (FIX-04).
            return {
                IsValid = function(self) return true end,
                Conv_FOnlineSessionSettingBPToString = function(self, struct)
                    MOCK.converterCalls = MOCK.converterCalls + 1
                    if MOCK.world.converterFails then
                        error("simulated converter failure", 0)
                    end
                    local result = MOCK.world.converterResult
                    if result == nil then return "" end
                    if type(result) == "table" and result.object ~= nil then
                        return { ToString = function() return result.object end }
                    end
                    return result
                end,
            }
        end
        -- Blueprint UFunction stand-in. The real hook registration is keyed by
        -- the function's name chain, so the object only has to exist here.
        return {
            IsValid = function(self) return true end,
            _path = path,
        }
    end

    RegisterHook = function(path, callback)
        if MOCK.world.hookRegistrationFails then
            error("simulated RegisterHook failure", 0)
        end
        MOCK.hookRegistrations = MOCK.hookRegistrations + 1
        MOCK.hooks[path] = callback
        -- UE4SS returns (PreId, PostId). A /Game/... Blueprint function can only
        -- be wrapped as a POST hook, so the pre id is 0 and the post id is real;
        -- that is what the real call looks like and what the installer must cope
        -- with.
        return 0, MOCK.hookRegistrations
    end

    UnregisterHook = function(path, preId, postId)
        MOCK.unregistered[#MOCK.unregistered + 1] = {
            path = path, preId = preId, postId = postId,
        }
    end

    RegisterInitGameStatePostHook = function(callback)
        MOCK.initGameStateCallbacks[#MOCK.initGameStateCallbacks + 1] = callback
    end

    RegisterLoadMapPostHook = function(callback)
        MOCK.loadMapCallbacks[#MOCK.loadMapCallbacks + 1] = callback
    end

    -- Delayed work is queued; tests flush it explicitly.
    ExecuteInGameThreadWithDelay = function(delay, callback)
        if MOCK.world.scheduleFails then
            error("simulated scheduler failure", 0)
        end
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

-- The new world exists from this point on: GameModes created now belong to it,
-- exactly like the real InitGameStatePostHook firing before LoadMapPostHook.
function MOCK.beginMapLoad()
    MOCK.world.worldAddress = MOCK.world.worldAddress + 1
end

function MOCK.fireLoadMap()
    -- A new map means a new UWorld. Script hooks are keyed by names, so they
    -- stay installed; only the world identity changes.
    local worldObject = makeWorldObject(MOCK.world.worldAddress)
    local worldParam = { get = function() return worldObject end }
    for _, callback in ipairs(MOCK.loadMapCallbacks) do
        local ok, err = pcall(callback, nil, worldParam, nil, nil, MOCK.world.loadMapError or "")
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
