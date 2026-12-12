-- ObservationTimeUnlocker - session helpers.
--
-- This module is deliberately self-contained: ObservationTimeUnlocker does NOT
-- require another mod's shared library, so it can be installed on its own or
-- next to SizeScoreMod without module-name or version conflicts.
--
-- MIT License. Copyright (c) 2026 ObservationTimeUnlocker contributors.

local Session = {}

-- Never throws: a destroyed or foreign object has to degrade to "not valid"
-- instead of aborting the game hook that asked about it. A raw `object:IsValid()`
-- would let a throwing method escape a caller's pcall and kill the whole refresh
-- pass (OTU-12).
local function IsValid(object)
    if object == nil then return false end
    local ok, valid = pcall(function() return object:IsValid() end)
    return ok and valid == true
end
Session.IsValid = IsValid

-- UE4SS returns a pre-hook id and a post-hook id. A mode that cannot be hooked
-- comes back as nil or 0, so only a real id proves the hook was installed.
local function IsHookId(id)
    return type(id) == "number" and id ~= 0
end

-- StaticFindObject that never throws: nil means "not there (yet)".
local function FindFunction(path)
    local ok, object = pcall(StaticFindObject, path)
    if ok and IsValid(object) then return object end
    return nil
end

function Session.HasAuthority(actor)
    local ok, authority = pcall(function()
        return IsValid(actor) and actor:HasAuthority()
    end)
    return ok and authority == true
end

-- Fully qualified class name of a UObject, or nil when it cannot be read.
-- Used to reject anything that is not the Chicken GameMode Blueprint.
function Session.ClassName(object)
    if not IsValid(object) then return nil end
    local ok, name = pcall(function()
        return object:GetClass():GetFName():ToString()
    end)
    if ok and type(name) == "string" then return name end
    return nil
end

local function FindObject(path)
    local ok, object = pcall(StaticFindObject, path)
    if ok then return object end
    return nil
end

-- ---------------------------------------------------------------------------
-- Net mode
--
-- ENetMode exactly as Unreal defines it (EngineBaseTypes.h):
--   0 NM_Standalone, 1 NM_DedicatedServer, 2 NM_ListenServer, 3 NM_Client.
-- The `allow_unverified_session` opt-in uses this to keep a live online host
-- out, so anything that is not one of those four values - an unreadable field,
-- a fractional number, an out-of-range number, an unknown string - is reported
-- as nil ("unknown") and the policy fails closed (FIX-01).
--
-- NM_ListenServer is deliberately NOT treated as "LAN": it only says that this
-- machine is the host, which is equally true of an online lobby. Unreal exposes
-- no reliable world-level LAN flag (ENetMode alone cannot distinguish the two,
-- and FOnlineSessionSettings::bIsLANMatch lives in the session settings that are
-- unreadable in this branch), so a listen host cannot be confirmed as LAN and
-- is skipped instead of guessed.
-- ---------------------------------------------------------------------------

local NET_MODE_NAMES = {
    nm_standalone = 0,
    nm_dedicatedserver = 1,
    nm_listenserver = 2,
    nm_client = 3,
    standalone = 0,
    dedicatedserver = 1,
    dedicated = 1,
    listenserver = 2,
    listen = 2,
    client = 3,
}

local NET_MODE_MAX = 3

local function NormalizeNetMode(raw)
    if type(raw) == "number" then
        -- Only the four real enum values count: 2.5, 7 or NaN is not a mode.
        if raw ~= raw or raw ~= math.floor(raw) then return nil end
        if raw < 0 or raw > NET_MODE_MAX then return nil end
        return math.floor(raw)
    end
    if type(raw) == "string" then
        local key = raw:lower():gsub("%s+", "")
        local byName = NET_MODE_NAMES[key]
        if byName ~= nil then return byName end
        local number = tonumber(raw)
        if number ~= nil then return NormalizeNetMode(number) end
        return nil
    end
    if raw == nil then return nil end
    if type(raw) == "table" or type(raw) == "userdata" then
        local candidates = {}
        pcall(function() candidates[#candidates + 1] = raw.Value end)
        pcall(function() candidates[#candidates + 1] = raw:get() end)
        for _, candidate in ipairs(candidates) do
            if candidate ~= nil and candidate ~= raw then
                local value = NormalizeNetMode(candidate)
                if value ~= nil then return value end
            end
        end
    end
    return nil
end

-- Human-readable mode for the log; "unknown" covers unreadable/invalid values.
local NET_MODE_LABELS = {
    [0] = "standalone",
    [1] = "dedicated server",
    [2] = "listen server",
    [3] = "client",
}

function Session.NetModeName(mode)
    if type(mode) ~= "number" then return "unknown" end
    return NET_MODE_LABELS[mode] or "unknown"
end

function Session.NetMode(object)
    if not IsValid(object) then return nil end
    -- Reflected UE4SS UFunctions are callable userdata.
    local okCall, raw = pcall(function() return object:GetNetMode() end)
    if okCall then
        local mode = NormalizeNetMode(raw)
        if mode ~= nil then return mode end
    end
    local okProperty, property = pcall(function() return object.NetMode end)
    if okProperty then
        local mode = NormalizeNetMode(property)
        if mode ~= nil then return mode end
    end

    -- AActor::GetNetMode is not normally reflected. The Blueprint system
    -- library can still confirm a standalone world by its world context.
    local library = FindObject("/Script/Engine.Default__KismetSystemLibrary")
    if not IsValid(library) then return nil end
    local okStandalone, standalone = pcall(function() return library:IsStandalone(object) end)
    if okStandalone and standalone == true then return 0 end
    return nil
end

-- ---------------------------------------------------------------------------
-- Session privacy
--
-- BP_GameState_cLeon:CheckLobbySupportsMods treats SearchTag_37 as the
-- "no mods" marker.
-- Crossplay also disables mods in the game UI. Game 4.4.0 reports that
-- separately as CrossPlay = true without necessarily adding SearchTag_37.
--
-- `GetSessionSettings(FName("Default")):GetValue().Settings` has two shapes in
-- the wild:
--   * UE4SS 4.0.0 (the build this mod targets): a PLAIN LUA TABLE of wrapped
--     key/value pairs. Keys are RemoteUnrealParam (need :get():ToString()),
--     values are LocalUnrealParam (need :get(), then .Data with .AsBool /
--     .AsString / .Type). A live in-game audit of the companion SizeScoreMod
--     proved this shape for this game; treating the table as a TMap (the old
--     code called :Contains()/:Find() on it) threw and silently classified a
--     valid private lobby as "unknown".
--   * Other UE4SS builds: a TMap-like object with :Contains()/:Find().
--
-- Both are decoded. A field that could be read is authoritative: an explicit
-- `IsPrivate = false` or a `SearchTag_37` tag means "not eligible" even when the
-- other field is unreadable (OTU-03). Only genuinely unreadable/absent values
-- are "unknown", and the default policy fails closed on "unknown".
--
-- "unknown" is kept separate from "public" on purpose: an unavailable session
-- subsystem (offline play, LAN, a game patch) must not be reported as a
-- deliberate "no", and it must never silently count as a "yes".
-- ---------------------------------------------------------------------------

local CONVERTER_PATH = "/Script/OnlineSubsystemBlueprints.Default__RedpointOSSv1BlueprintFunctionLibrary"
local converter

local function setting_name(key)
    local ok, name = pcall(function() return key:get():ToString() end)
    if ok and type(name) == "string" then return name end
    return nil
end

local function setting_struct(param)
    local ok, struct = pcall(function() return param:get() end)
    if ok and struct ~= nil then return struct end
    return nil
end

local function setting_data(struct)
    if struct == nil then return nil end
    local ok, data = pcall(function() return struct.Data end)
    if ok and data ~= nil then return data end
    return nil
end

local function field_bool(struct)
    local data = setting_data(struct)
    if data == nil then return nil end
    local ok, value = pcall(function() return data.AsBool end)
    if ok and type(value) == "boolean" then return value end
    return nil
end

local function field_string(struct)
    local data = setting_data(struct)
    if data == nil then return nil end
    local ok, value = pcall(function() return data.AsString end)
    if not ok or value == nil then return nil end
    if type(value) == "string" then return value end
    local okText, text = pcall(function() return value:ToString() end)
    if okText and type(text) == "string" then return text end
    return nil
end

local function field_type(struct)
    local data = setting_data(struct)
    if data == nil then return nil end
    local ok, value = pcall(function() return data.Type end)
    if ok and type(value) == "number" then return value end
    return nil
end

-- Text value of a returned property, or nil when there is none. UE4SS usually
-- returns an FString as a Lua string, but some builds hand back an object with
-- ToString(), so both shapes are accepted.
local function value_as_text(value)
    if type(value) == "string" then return value end
    if value == nil then return nil end
    local ok, text = pcall(function() return value:ToString() end)
    if ok and type(text) == "string" then return text end
    return nil
end

-- Last-resort conversion through the game's own Blueprint helper. Optional: the
-- class may not exist on another game build, in which case everything degrades
-- to "unknown" instead of throwing.
local function convert_setting_to_text(struct)
    if struct == nil then return nil end
    if not IsValid(converter) then converter = FindObject(CONVERTER_PATH) end
    if not IsValid(converter) then return nil end
    local ok, value = pcall(function()
        return converter:Conv_FOnlineSessionSettingBPToString(struct)
    end)
    if not ok then return nil end
    return value_as_text(value)
end

-- FIX-04: the direct AsString wins when it holds text. In the live game the
-- SessionTag AsString is often empty even though the setting does carry the tag,
-- so an empty or unreadable AsString falls back to the game's own converter and
-- the converted text then goes through the same case-insensitive SearchTag_37
-- check. Only when neither source yields text is the tag "unreadable" (unknown).
local function setting_as_text(struct)
    local direct = field_string(struct)
    if type(direct) == "string" and direct:find("%S") then return direct end
    local converted = convert_setting_to_text(struct)
    if type(converted) == "string" and converted:find("%S") then return converted end
    return nil
end

-- Returns (struct, shape_error). shape_error is true when the settings object
-- could not be iterated at all, which is a reflection problem, not a missing key.
local function read_setting(settings, name)
    local ok, struct = pcall(function()
        -- A TMap-like object is checked first: it is userdata on the real
        -- loader, but a Lua table with the same methods must decode the same way.
        if type(settings.Contains) == "function" and type(settings.Find) == "function" then
            local key = FName(name)
            if not settings:Contains(key) then return nil end
            local param = settings:Find(key)
            if param == nil then return nil end
            return setting_struct(param)
        end
        if type(settings) ~= "table" then
            error("unsupported session settings shape")
        end
        for key, value in pairs(settings) do
            if setting_name(key) == name then
                return setting_struct(value)
            end
        end
        return nil
    end)
    if not ok then return nil, true end
    return struct, false
end

local function PrivacyProbe(context)
    local library = FindObject("/Script/Engine.Default__SubsystemBlueprintLibrary")
    local class = FindObject("/Script/OnlineSubsystemBlueprints.OnlineSessionSubsystem")
    if not IsValid(library) or not IsValid(class) then
        return "unknown", "online session subsystem unavailable", true
    end

    local okSubsystem, subsystem = pcall(function()
        return library:GetGameInstanceSubsystem(context, class)
    end)
    if not okSubsystem or not IsValid(subsystem) then
        return "unknown", "no session subsystem instance", true
    end

    local okSession, session = pcall(function()
        return subsystem:GetSessionSettings(FName("Default"))
    end)
    if not okSession or not IsValid(session) then
        return "unknown", "no Default session settings", true
    end

    local okValue, value = pcall(function() return session:GetValue() end)
    if not okValue or value == nil then
        return "unknown", "session settings could not be read", false
    end
    local okSettings, settings = pcall(function() return value.Settings end)
    if not okSettings or settings == nil then
        return "unknown", "session settings are missing", true
    end

    local privateStruct, privateShapeError = read_setting(settings, "IsPrivate")
    local tagStruct, tagShapeError = read_setting(settings, "SessionTag")
    local crossPlayStruct, crossPlayShapeError = read_setting(settings, "CrossPlay")
    local crossPlayType = field_type(crossPlayStruct)
    local crossPlay = field_bool(crossPlayStruct)
    local crossPlayTypeValid = crossPlayType == nil or crossPlayType == 9
    if crossPlayTypeValid and crossPlay == true then
        return "public", "mods not permitted (CrossPlay enabled)", false
    end
    if privateShapeError and tagShapeError then
        return "unknown", "session settings have an unsupported shape", false
    end
    if privateStruct == nil and tagStruct == nil then
        return "unknown", "session settings lack IsPrivate/SessionTag", false
    end

    local privateType = field_type(privateStruct)
    if privateStruct ~= nil and privateType ~= nil and privateType ~= 9 then
        return "unknown", "unexpected IsPrivate property type", false
    end
    local tagType = field_type(tagStruct)
    if tagStruct ~= nil and tagType ~= nil and tagType ~= 6 then
        return "unknown", "unexpected SessionTag property type", false
    end

    local isPrivate = field_bool(privateStruct)
    if isPrivate == nil and privateStruct ~= nil then
        -- A typed field whose typed value cannot be read may still be readable as
        -- text; a text that says true/false is as authoritative as the bool.
        local text = setting_as_text(privateStruct)
        if type(text) == "string" then
            local lower = text:lower()
            if lower:find("true", 1, true) then
                isPrivate = true
            elseif lower:find("false", 1, true) then
                isPrivate = false
            end
        end
    end

    local tag = setting_as_text(tagStruct)
    local modsBlocked = type(tag) == "string"
        and tag:lower():find("searchtag_37", 1, true) ~= nil

    -- Explicit denial evidence wins, even when the other field failed to decode.
    if isPrivate == false then
        return "public", "session is not private", false
    end
    if modsBlocked then
        return "public", "mods not permitted (SearchTag_37 present)", false
    end
    if crossPlayShapeError or (crossPlayStruct ~= nil
        and (not crossPlayTypeValid or crossPlay == nil)) then
        return "unknown", "CrossPlay value unreadable", false
    end
    if isPrivate ~= true then
        return "unknown", "IsPrivate value unreadable", false
    end
    if type(tag) ~= "string" or tag == "" then
        -- Neither AsString nor the game's converter produced text (FIX-04). An
        -- empty value cannot be told apart from a failed conversion, and the
        -- live game does put a real tag on private lobbies. Fail closed.
        return "unknown", "SessionTag value unreadable or empty", false
    end
    return "private", "private session with mods permitted", false
end

-- Never throws: a reflection failure degrades to "unknown" with the reason.
--
-- Returns (status, reason, offline):
--   status  "private" | "public" | "unknown"
--   offline true when the session could not be inspected AT ALL (no subsystem,
--           no session, no settings), which is what the allow_unverified_session
--           opt-in is allowed to accept for offline standalone play (the caller
--           additionally requires ENetMode 0). A session that exists but whose
--           fields failed to decode is NOT offline.
function Session.Policy(context)
    local ok, status, reason, offline = pcall(PrivacyProbe, context)
    if not ok then
        return "unknown", "privacy probe failed: " .. tostring(status), false
    end
    if type(status) ~= "string" then
        return "unknown", "privacy probe returned no status", false
    end
    return status, tostring(reason), offline == true
end

-- ---------------------------------------------------------------------------
-- Blueprint hook installation
--
-- A /Game/... path resolves to a Blueprint UFunction, which UE4SS can only wrap
-- as a POST hook: the callback runs after the UFunction returns.
--
-- Script hooks are keyed by the object name chain, not by the UFunction
-- instance: UE4SS stores them in m_script_hook_callbacks under
-- get_object_names(function) (function name + outer names) and matches the
-- currently executing UFunction's name chain at dispatch time (LuaMod.cpp,
-- pinned commit 30afe5ff). The names stay the same when a new world recreates
-- the Blueprint objects, so ONE registration keeps firing for the rest of the
-- mod's lifetime, across map loads. Registering the same path again would
-- append a second callback and run every handler twice, so "already registered"
-- is final and no per-world re-registration is needed.
--
-- The only retry that matters is the FIRST one: the UFunction may not exist yet
-- while the world is still streaming in, and RegisterHook needs it to resolve.
--
-- Returns an api table. api.install() is safe to call as often as needed and
-- reports whether every hook is ready.
function Session.HookInstaller(hooks, onError)
    local registered = {}   -- path -> true
    local reported = {}     -- path -> last problem, so each cause is logged once

    local function report(path, message)
        local text = tostring(message)
        if reported[path] == text then return end
        reported[path] = text
        if onError then onError(path, text) end
    end

    local api = {}

    function api.install()
        local allReady = true
        for path, callback in pairs(hooks) do
            local problem
            if registered[path] then
                problem = nil
            elseif not FindFunction(path) then
                -- The usual outcome after a game patch renamed a Blueprint
                -- function. It has to reach onError, otherwise the only thing
                -- the user sees is the version banner (AUD-02).
                problem = "UFunction not found"
            else
                local ok, err = pcall(function()
                    local preId, postId = RegisterHook(path, callback)
                    if not IsHookId(preId) and not IsHookId(postId) then
                        problem = "RegisterHook returned no hook id"
                        return
                    end
                    registered[path] = true
                end)
                if not ok then problem = tostring(err) end
            end
            if problem then
                report(path, problem)
                allReady = false
            else
                reported[path] = nil
            end
        end
        return allReady
    end

    return api
end

return Session
