-- ObservationTimeUnlocker - session helpers.
--
-- This module is deliberately self-contained: ObservationTimeUnlocker does NOT
-- require another mod's shared library, so it can be installed on its own or
-- next to SizeScoreMod without module-name or version conflicts.
--
-- MIT License. Copyright (c) 2026 ObservationTimeUnlocker contributors.

local Session = {}

local function IsValid(object)
    return object ~= nil and object:IsValid()
end
Session.IsValid = IsValid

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

-- Resolves the privacy of the live Default online session.
--
-- Returns a status and a human-readable reason:
--   "private" - the session is private AND does not carry the "no mods" tag
--   "public"  - a session exists, but it is not private or mods are not allowed
--   "unknown" - no session, or the reflection layout is not what we expect
--
-- "unknown" is kept separate from "public" on purpose: an unavailable session
-- subsystem (offline play, LAN, a game patch) must not be reported as a
-- deliberate "no", and it must never silently count as a "yes". Callers decide
-- what to do with it, and the default policy fails closed.
--
-- BP_GameState_cLeon:CheckLobbySupportsMods treats SearchTag_37 as the
-- "no mods" marker: tag present => mods disabled, tag absent => mods permitted.
local function PrivacyProbe(context)
    local library = StaticFindObject("/Script/Engine.Default__SubsystemBlueprintLibrary")
    local class = StaticFindObject("/Script/OnlineSubsystemBlueprints.OnlineSessionSubsystem")
    if not IsValid(library) or not IsValid(class) then
        return "unknown", "online session subsystem unavailable"
    end
    local subsystem = library:GetGameInstanceSubsystem(context, class)
    if not IsValid(subsystem) then
        return "unknown", "no session subsystem instance"
    end
    local session = subsystem:GetSessionSettings(FName("Default"))
    if not IsValid(session) then
        return "unknown", "no Default session settings"
    end
    local settings = session:GetValue().Settings
    local privateKey = FName("IsPrivate")
    local tagKey = FName("SessionTag")
    if not IsValid(settings) or not settings:Contains(privateKey) or not settings:Contains(tagKey) then
        return "unknown", "session settings lack IsPrivate/SessionTag"
    end

    local privacy = settings:Find(privateKey):get().Data
    local tag = settings:Find(tagKey):get().Data
    if privacy.Type ~= 9 then
        return "unknown", "unexpected IsPrivate property type"
    end
    if privacy.AsBool ~= true then
        return "public", "session is not private"
    end
    if tag.Type ~= 6 then
        return "unknown", "unexpected SessionTag property type"
    end
    local tags = tag.AsString
    if tags == nil then
        return "unknown", "SessionTag value unreadable"
    end
    if type(tags) ~= "string" then tags = tags:ToString() end
    if type(tags) ~= "string" then
        return "unknown", "SessionTag value unreadable"
    end
    if tags:lower():find("searchtag_37", 1, true) then
        return "public", "mods not permitted (SearchTag_37 present)"
    end
    return "private", "private session with mods permitted"
end

-- Never throws: a reflection failure degrades to "unknown" with the reason.
function Session.Policy(context)
    local ok, status, reason = pcall(PrivacyProbe, context)
    if not ok then
        return "unknown", "privacy probe failed: " .. tostring(status)
    end
    return status, reason
end

-- Blueprint hooks are keyed by function path. Install once per path; a new
-- world recreates the UFunction, so the installer is a function that can be
-- called repeatedly and reports whether every hook is ready.
function Session.HookInstaller(hooks, onError)
    local installed = {}
    return function()
        local allReady = true
        for path, callback in pairs(hooks) do
            if not installed[path] then
                local ok, result = pcall(function()
                    local fn = StaticFindObject(path)
                    if not IsValid(fn) then return false end
                    local pre = RegisterHook(path, callback)
                    return type(pre) == "number"
                end)
                if not ok then onError(path, result) end
                if ok and result then
                    installed[path] = true
                else
                    allReady = false
                end
            end
        end
        return allReady
    end
end

return Session
