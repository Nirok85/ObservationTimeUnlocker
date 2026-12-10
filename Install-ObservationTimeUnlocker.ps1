#Requires -Version 5.1
<#
.SYNOPSIS
    Installs or removes ObservationTimeUnlocker for MECCHA CHAMELEON.

.DESCRIPTION
    Copies Mod/ObservationTimeUnlocker into the game's UE4SS Mods folder and
    enables it in mods.txt. Every modified file is backed up first, and the
    operation is reversible with -Uninstall.

    Run it from a repository checkout or from the extracted release archive.

.PARAMETER GameDir
    Path to the MECCHA CHAMELEON install folder. Auto-detected from Steam when
    omitted. Use this when several copies of the game are installed.

.PARAMETER Uninstall
    Remove the mod and its mods.txt entry. Scripts\config.lua is backed up next
    to the game unless -KeepConfig:$false is passed.

.PARAMETER KeepConfig
    With -Uninstall: keep a copy of a customised Scripts\config.lua (default).

.EXAMPLE
    .\Install-ObservationTimeUnlocker.ps1

.EXAMPLE
    .\Install-ObservationTimeUnlocker.ps1 -GameDir 'D:\SteamLibrary\steamapps\common\MECCHA CHAMELEON'

.EXAMPLE
    .\Install-ObservationTimeUnlocker.ps1 -Uninstall
#>
[CmdletBinding()]
param(
    [string]$GameDir = "",
    [switch]$Uninstall,
    [switch]$KeepConfig = $true
)

$ErrorActionPreference = "Stop"

$ModName = "ObservationTimeUnlocker"
$ModVersion = "1.0.0"
$GameProcessName = "PenguinHotel-Win64-Shipping"
$Ue4ssValidatedVersion = "4.0.0.0"
$LoaderProxies = @("dwmapi.dll", "winmm.dll", "xinput1_3.dll")

function Write-Step([string]$Message) { Write-Host "  $Message" }
function Write-Ok([string]$Message) { Write-Host "  [ok] $Message" -ForegroundColor Green }
function Write-Warn([string]$Message) { Write-Host "  [!] $Message" -ForegroundColor Yellow }

function Get-SteamRoots {
    $roots = New-Object System.Collections.Generic.List[string]
    foreach ($key in @(
        "HKCU:\Software\Valve\Steam",
        "HKLM:\SOFTWARE\WOW6432Node\Valve\Steam",
        "HKLM:\SOFTWARE\Valve\Steam"
    )) {
        if (-not (Test-Path $key)) { continue }
        try {
            $props = Get-ItemProperty -Path $key -ErrorAction Stop
            foreach ($name in @("SteamPath", "InstallPath")) {
                $value = $props.$name
                if ($value -and (Test-Path -LiteralPath $value)) { $roots.Add($value) }
            }
        } catch {
            # A locked or unreadable registry key is not fatal: fall through to the
            # well-known paths below.
        }
    }
    foreach ($fallback in @(
        "C:\Program Files (x86)\Steam",
        "C:\Program Files\Steam",
        "D:\SteamLibrary",
        "E:\SteamLibrary"
    )) {
        if (Test-Path -LiteralPath $fallback) { $roots.Add($fallback) }
    }
    return $roots | Select-Object -Unique
}

function Get-SteamLibraries {
    $libraries = New-Object System.Collections.Generic.List[string]
    foreach ($root in Get-SteamRoots) {
        $libraries.Add($root)
        $vdf = Join-Path $root "steamapps\libraryfolders.vdf"
        if (-not (Test-Path -LiteralPath $vdf)) { continue }
        # Only the "path" values matter here; quoting is escaped in the vdf format.
        foreach ($line in Get-Content -LiteralPath $vdf) {
            if ($line -match '"path"\s+"([^"]+)"') {
                $path = $Matches[1].Replace('\\', '\')
                if (Test-Path -LiteralPath $path) { $libraries.Add($path) }
            }
        }
    }
    return $libraries | Select-Object -Unique
}

function Get-GameCandidates {
    $candidates = New-Object System.Collections.Generic.List[string]
    foreach ($library in Get-SteamLibraries) {
        $candidate = Join-Path $library "steamapps\common\MECCHA CHAMELEON"
        if (Test-Path -LiteralPath $candidate) { $candidates.Add((Resolve-Path -LiteralPath $candidate).Path) }
    }
    return $candidates | Select-Object -Unique
}

function Resolve-GameDir {
    param([string]$Requested)

    if ($Requested) {
        if (-not (Test-Path -LiteralPath $Requested)) {
            throw "Game folder not found: $Requested"
        }
        return (Resolve-Path -LiteralPath $Requested).Path
    }

    $candidates = @(Get-GameCandidates)
    if ($candidates.Count -eq 0) {
        throw "MECCHA CHAMELEON was not found in any Steam library. Pass -GameDir '<game folder>'."
    }

    # Prefer a copy that already has UE4SS provisioned and active, because the mod
    # cannot load without the loader.
    $ready = @($candidates | Where-Object {
        $ue4ss = Join-Path $_ "Chameleon\Binaries\Win64\ue4ss\UE4SS.dll"
        if (-not (Test-Path -LiteralPath $ue4ss)) { return $false }
        $win64 = Join-Path $_ "Chameleon\Binaries\Win64"
        foreach ($proxy in $LoaderProxies) {
            if (Test-Path -LiteralPath (Join-Path $win64 $proxy)) { return $true }
        }
        return $false
    })

    if ($ready.Count -eq 1) { return $ready[0] }
    if ($ready.Count -gt 1) {
        Write-Warn "Several game copies have UE4SS installed:"
        $ready | ForEach-Object { Write-Warn "    $_" }
        Write-Warn "Using the first one. Pass -GameDir '<path>' to choose another."
        return $ready[0]
    }
    # Nothing is provisioned: report against the first copy so the error explains why.
    return $candidates[0]
}

function Assert-GameNotRunning {
    $running = @(Get-Process -Name $GameProcessName -ErrorAction SilentlyContinue)
    if ($running.Count -gt 0) {
        $pids = ($running | ForEach-Object { $_.Id }) -join ", "
        throw "MECCHA CHAMELEON is running (PID: $pids). Close the game and run this script again."
    }
}

function Get-Ue4ssVersion {
    param([string]$Ue4ssDll)
    try {
        $info = (Get-Item -LiteralPath $Ue4ssDll).VersionInfo
        if ($info.FileVersionRaw) { return $info.FileVersionRaw.ToString() }
        if ($info.FileVersion) { return $info.FileVersion.Trim() }
    } catch {
        return $null
    }
    return $null
}

function Assert-Ue4ssReady {
    param([string]$Root)

    $win64 = Join-Path $Root "Chameleon\Binaries\Win64"
    $ue4ssDir = Join-Path $win64 "ue4ss"
    $ue4ssDll = Join-Path $ue4ssDir "UE4SS.dll"

    if (-not (Test-Path -LiteralPath $ue4ssDll)) {
        throw "UE4SS was not found at '$ue4ssDll'. Install UE4SS v$Ue4ssValidatedVersion first; this mod is a Lua script and cannot load without it."
    }
    $version = Get-Ue4ssVersion -Ue4ssDll $ue4ssDll
    if (-not $version) {
        Write-Warn "Could not read the UE4SS version; continuing (validated against $Ue4ssValidatedVersion)."
    } elseif ($version -ne $Ue4ssValidatedVersion) {
        Write-Warn "UE4SS $version detected; this mod was validated against $Ue4ssValidatedVersion. It only uses stable Lua APIs, so it should still work."
    } else {
        Write-Ok "UE4SS $version detected"
    }

    $proxyFound = $null
    foreach ($proxy in $LoaderProxies) {
        if (Test-Path -LiteralPath (Join-Path $win64 $proxy)) { $proxyFound = $proxy; break }
    }
    if ($proxyFound) {
        Write-Ok "UE4SS loader proxy found ($proxyFound)"
    } else {
        Write-Warn "No UE4SS loader proxy DLL (dwmapi.dll, winmm.dll or xinput1_3.dll) next to the game executable. UE4SS will not be injected until one is in place."
    }

    return (Join-Path $ue4ssDir "Mods")
}

function Set-ModsEntry {
    param(
        [string]$ModsDir,
        [string]$Name,
        [int]$Value
    )

    $file = Join-Path $ModsDir "mods.txt"
    if (-not (Test-Path -LiteralPath $file)) {
        throw "mods.txt was not found in '$ModsDir'. UE4SS installation looks incomplete."
    }
    Copy-Item -LiteralPath $file -Destination "$file.$Name.bak" -Force
    Write-Ok "Backed up mods.txt to $(Split-Path -Leaf "$file.$Name.bak")"

    $lines = [System.IO.File]::ReadAllLines($file)
    $pattern = "^\s*" + [regex]::Escape($Name) + "\s*:\s*\d+\s*$"
    $kept = New-Object System.Collections.Generic.List[string]
    foreach ($line in $lines) {
        if ($line -match $pattern) { continue }
        $kept.Add($line)
    }

    $entry = "$Name : $Value"
    $insertAt = -1
    for ($i = 0; $i -lt $kept.Count; $i++) {
        if ($kept[$i] -match '^\s*;\s*Built-in keybinds') { $insertAt = $i; break }
    }
    if ($insertAt -ge 0) {
        # Keep the blank lines that separate the mod list from the built-in
        # keybinds block, so the file stays readable after the edit.
        if ($insertAt -gt 0 -and $kept[$insertAt - 1].Trim() -ne "") {
            $kept.Insert($insertAt, "")
            $insertAt++
        }
        $kept.Insert($insertAt, $entry)
        $kept.Insert($insertAt + 1, "")
    } else {
        # Keep a blank line between the mod list and anything appended after it.
        if ($kept.Count -gt 0 -and $kept[$kept.Count - 1].Trim() -ne "") { $kept.Add("") }
        $kept.Add($entry)
    }

    $encoding = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllLines($file, $kept, $encoding)
    Write-Ok "mods.txt now contains '$entry'"
}

function Get-ModSource {
    # Two layouts are supported: a repository checkout (Mod/<Name>) and the
    # extracted release archive (<Name> next to this script).
    $candidates = @(
        (Join-Path $PSScriptRoot "Mod\$ModName"),
        (Join-Path $PSScriptRoot $ModName)
    )
    foreach ($candidate in $candidates) {
        if (Test-Path -LiteralPath (Join-Path $candidate "Scripts\main.lua")) {
            return (Resolve-Path -LiteralPath $candidate).Path
        }
    }
    throw "The mod files are missing. Run this script from the repository root or from the extracted release archive, next to the '$ModName' folder."
}

function Install-Mod {
    $root = Resolve-GameDir -Requested $GameDir
    Write-Step "Game:  $root"
    Assert-GameNotRunning
    $modsDir = Assert-Ue4ssReady -Root $root
    $source = Get-ModSource

    $target = Join-Path $modsDir $ModName
    if (Test-Path -LiteralPath $target) {
        Write-Step "Replacing the existing installation"
        Remove-Item -LiteralPath $target -Recurse -Force
    }
    Copy-Item -LiteralPath $source -Destination $target -Recurse -Force
    Write-Ok "Copied $ModName -> $target"

    Set-ModsEntry -ModsDir $modsDir -Name $ModName -Value 1

    Write-Host ""
    Write-Host "ObservationTimeUnlocker v$ModVersion installed." -ForegroundColor Green
    Write-Host "Next: launch the game, host a PRIVATE Chicken lobby with mods allowed,"
    Write-Host "      and check UE4SS.log for '[ObservationTimeUnlocker] v$ModVersion loaded'."
}

function Uninstall-Mod {
    $root = Resolve-GameDir -Requested $GameDir
    Write-Step "Game:  $root"
    Assert-GameNotRunning
    $modsDir = Join-Path $root "Chameleon\Binaries\Win64\ue4ss\Mods"
    if (-not (Test-Path -LiteralPath $modsDir)) {
        throw "UE4SS Mods folder not found at '$modsDir'."
    }

    $target = Join-Path $modsDir $ModName
    if (Test-Path -LiteralPath $target) {
        $config = Join-Path $target "Scripts\config.lua"
        if ($KeepConfig -and (Test-Path -LiteralPath $config)) {
            $backup = Join-Path $modsDir "$ModName.config.lua.bak"
            Copy-Item -LiteralPath $config -Destination $backup -Force
            Write-Ok "Kept your config as $(Split-Path -Leaf $backup)"
        }
        Remove-Item -LiteralPath $target -Recurse -Force
        Write-Ok "Removed $target"
    } else {
        Write-Step "Mod folder was not present"
    }

    if (Test-Path -LiteralPath (Join-Path $modsDir "mods.txt")) {
        Set-ModsEntry -ModsDir $modsDir -Name $ModName -Value 0
        # A disabled entry is left in place on purpose: it keeps UE4SS from
        # re-enabling the mod and documents that the folder is gone.
        Write-Step "Left a disabled '$ModName : 0' entry in mods.txt. Delete the line if you prefer."
    }

    Write-Host ""
    Write-Host "ObservationTimeUnlocker removed." -ForegroundColor Green
}

try {
    if ($Uninstall) { Uninstall-Mod } else { Install-Mod }
} catch {
    Write-Host ""
    Write-Host "Installation failed: $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}
