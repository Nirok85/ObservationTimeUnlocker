#Requires -Version 5.1
<#
.SYNOPSIS
    Installs or removes ObservationTimeUnlocker for MECCHA CHAMELEON.

.DESCRIPTION
    Copies Mod/ObservationTimeUnlocker into the game's UE4SS Mods folder and
    enables it in mods.txt.

    Both supported UE4SS layouts are detected:

        <Game>\Chameleon\Binaries\Win64\ue4ss\Mods    (UE4SS 4.x, preferred)
        <Game>\Chameleon\Binaries\Win64\Mods         (Mods next to the game exe)

    All readiness checks run before anything is changed: the game executable,
    UE4SS.dll (with the validated 4.0.0.0 version warning), the loader proxy DLL,
    the Mods folder and its mods.txt, the complete mod source tree, write access
    to the Mods folder, and that the game is not running.

    Install and update are transactional (AUDIT OTU-02). The replacement tree is
    staged next to the installed one and compared byte for byte with the source
    before anything is swapped. The previous installation is moved aside, never
    deleted first, and the user's Scripts\config.lua is copied to memory and to a
    durable backup file before the swap. A failure at any later step restores the
    previous tree, the config and mods.txt, removes the staging folder and
    reports which paths, if any, could not be cleaned up.

    enabled.txt is no longer required from the source tree and is removed from
    the installed tree (AUDIT OTU-06). UE4SS 4.0.0 starts every mod that has that
    marker even when mods.txt says ': 0', so mods.txt is the only activation path
    this installer creates.

    Uninstall acts on the Mods folder that actually contains the mod, and edits
    the mods.txt of that same folder (AUDIT FIX-02). A mods.txt in the other
    supported layout is irrelevant. When both folders contain a copy, nothing is
    changed: the script reports both paths and asks for -ModsDir. A mod folder
    that is already gone is still cleaned up by disabling a leftover entry, but
    no new entry is created in a folder that never had one.

    Run it from a repository checkout or from an extracted release archive that
    has this script next to the ObservationTimeUnlocker folder.

.PARAMETER GameDir
    Path to the MECCHA CHAMELEON install folder. Auto-detected from Steam when
    omitted. Use this when several copies of the game are installed.

.PARAMETER Uninstall
    Remove the mod and its mods.txt entry. Scripts\config.lua is backed up next
    to the game unless -KeepConfig:$false is passed. The folder that actually
    contains the mod is used, even when the other UE4SS Mods folder is the one
    with a mods.txt; if both folders contain a copy, the script stops and asks
    for -ModsDir instead of guessing.

.PARAMETER ModsDir
    With -Uninstall: the UE4SS Mods folder to remove the mod from. Needed only
    when both supported layouts contain an installed copy of the mod.

.PARAMETER KeepConfig
    With -Uninstall: keep a copy of a customised Scripts\config.lua (default).

.EXAMPLE
    .\Install-ObservationTimeUnlocker.ps1

.EXAMPLE
    .\Install-ObservationTimeUnlocker.ps1 -GameDir 'D:\SteamLibrary\steamapps\common\MECCHA CHAMELEON'

.EXAMPLE
    .\Install-ObservationTimeUnlocker.ps1 -Uninstall

.EXAMPLE
    .\Install-ObservationTimeUnlocker.ps1 -Uninstall -ModsDir '<Game>\Chameleon\Binaries\Win64\ue4ss\Mods'
#>
[CmdletBinding()]
param(
    [string]$GameDir = "",
    [switch]$Uninstall,
    [string]$ModsDir = "",
    [switch]$KeepConfig = $true
)

$ErrorActionPreference = "Stop"

$ModName = "ObservationTimeUnlocker"
$ModVersion = "1.0.1"
$GameProcessName = "PenguinHotel-Win64-Shipping"
$GameExeName = "PenguinHotel-Win64-Shipping.exe"
$Ue4ssValidatedVersion = "4.0.0.0"
$LoaderProxies = @("dwmapi.dll", "winmm.dll", "xinput1_3.dll")
$RequiredSourceFiles = @("Scripts\main.lua", "Scripts\otu_session.lua", "Scripts\config_defaults.lua")

function Write-Step([string]$Message) { Write-Host "  $Message" }
function Write-Ok([string]$Message) { Write-Host "  [ok] $Message" -ForegroundColor Green }
function Write-Warn([string]$Message) { Write-Host "  [!] $Message" -ForegroundColor Yellow }

function Test-BytesEqual {
    param([byte[]]$Left, [byte[]]$Right)
    if ($null -eq $Left -or $null -eq $Right) { return $false }
    if ($Left.Length -ne $Right.Length) { return $false }
    for ($i = 0; $i -lt $Left.Length; $i++) {
        if ($Left[$i] -ne $Right[$i]) { return $false }
    }
    return $true
}

function Test-FileBytesEqual {
    param([string]$LeftPath, [string]$RightPath)
    return (Test-BytesEqual -Left ([System.IO.File]::ReadAllBytes($LeftPath)) -Right ([System.IO.File]::ReadAllBytes($RightPath)))
}

function Remove-PathQuietly {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return $true }
    try {
        Remove-Item -LiteralPath $Path -Recurse -Force -ErrorAction Stop
        return $true
    } catch {
        return $false
    }
}

function Get-UnusedPath {
    # Timestamped transaction folders must never collide with a leftover of an
    # earlier interrupted run. The suffix stays inside the documented pattern
    # (".<name>.backup.<timestamp>") because cleanup matches on the prefix.
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return $Path }
    $index = 2
    while ((Test-Path -LiteralPath "$Path-$index") -and ($index -lt 1000)) { $index++ }
    return "$Path-$index"
}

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

function Get-Ue4ssDllPath {
    # UE4SS 4.x keeps the DLL inside ue4ss\; the older layout has it next to the
    # game executable. Both are accepted, the 4.x location first.
    param([string]$Win64)
    foreach ($candidate in @(
        (Join-Path $Win64 "ue4ss\UE4SS.dll"),
        (Join-Path $Win64 "UE4SS.dll")
    )) {
        if (Test-Path -LiteralPath $candidate -PathType Leaf) { return $candidate }
    }
    return $null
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
        $win64 = Join-Path $_ "Chameleon\Binaries\Win64"
        if (-not (Get-Ue4ssDllPath -Win64 $win64)) { return $false }
        foreach ($proxy in $LoaderProxies) {
            if (Test-Path -LiteralPath (Join-Path $win64 $proxy) -PathType Leaf) { return $true }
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

function Get-ModsFolders {
    <#
    The two documented Mods layouts, in the order UE4SS 4.x prefers:
    <Win64>\ue4ss\Mods first, unless only the legacy <Win64>\UE4SS.dll exists.
    Nothing is changed and no readiness check is done here.
    #>
    param([string]$Win64)

    $ue4ssMods = Join-Path $Win64 "ue4ss\Mods"
    $legacyMods = Join-Path $Win64 "Mods"
    $dllInUe4ss = Test-Path -LiteralPath (Join-Path $Win64 "ue4ss\UE4SS.dll") -PathType Leaf
    $dllNextToExe = Test-Path -LiteralPath (Join-Path $Win64 "UE4SS.dll") -PathType Leaf
    if ($dllNextToExe -and -not $dllInUe4ss) {
        return @($legacyMods, $ue4ssMods)
    }
    return @($ue4ssMods, $legacyMods)
}

function Get-ModsLayout {
    <#
    Locates the UE4SS Mods folder that a running game would load and verifies
    that the loader is actually provisioned (AUDIT OTU-15). This is the install
    path: the layout whose mods.txt exists is the one the loader uses, because
    an install always has to enable the mod there. Nothing on disk is changed.
    #>
    param([string]$Root)

    $win64 = Join-Path $Root "Chameleon\Binaries\Win64"
    $exe = Join-Path $win64 $GameExeName

    if (-not (Test-Path -LiteralPath $exe -PathType Leaf)) {
        throw "The game executable was not found at '$exe'. Pass -GameDir with the MECCHA CHAMELEON folder you actually launch."
    }

    $ue4ssDll = Get-Ue4ssDllPath -Win64 $win64
    if (-not $ue4ssDll) {
        $ue4ssPath = Join-Path $win64 "ue4ss\UE4SS.dll"
        $legacyPath = Join-Path $win64 "UE4SS.dll"
        throw "UE4SS was not found. Looked for '$ue4ssPath' and '$legacyPath'. Install UE4SS v$Ue4ssValidatedVersion first; this mod is a Lua script and cannot load without it."
    }

    $version = Get-Ue4ssVersion -Ue4ssDll $ue4ssDll
    if (-not $version) {
        Write-Warn "Could not read the UE4SS version; continuing (validated against $Ue4ssValidatedVersion)."
    } elseif ($version -ne $Ue4ssValidatedVersion) {
        Write-Warn "UE4SS $version detected; this mod was validated against $Ue4ssValidatedVersion. It only uses stable Lua APIs, so it should still work."
    } else {
        Write-Ok "UE4SS $version detected"
    }

    # A missing proxy is a hard error: without it UE4SS is never injected and
    # the install would report success in a folder that cannot load the mod.
    $proxyFound = $null
    foreach ($proxy in $LoaderProxies) {
        if (Test-Path -LiteralPath (Join-Path $win64 $proxy) -PathType Leaf) { $proxyFound = $proxy; break }
    }
    if (-not $proxyFound) {
        throw "No UE4SS loader proxy DLL was found next to '$exe'. UE4SS must be injected through one of: $($LoaderProxies -join ', '). Copy the proxy that matches your UE4SS installation into '$win64', or reinstall UE4SS."
    }
    Write-Ok "UE4SS loader proxy found ($proxyFound)"

    $candidates = @(Get-ModsFolders -Win64 $win64)
    foreach ($candidate in $candidates) {
        if (-not (Test-Path -LiteralPath $candidate -PathType Container)) { continue }
        if (-not (Test-Path -LiteralPath (Join-Path $candidate "mods.txt") -PathType Leaf)) { continue }
        $resolved = (Resolve-Path -LiteralPath $candidate).Path
        Write-Ok "Mods folder found ($resolved)"
        return [pscustomobject]@{
            Root     = $Root
            Win64    = $win64
            Ue4ssDll = $ue4ssDll
            ModsDir  = $resolved
        }
    }

    $checked = @($candidates | ForEach-Object { "'$_'" }) -join " and "
    throw "No UE4SS Mods folder with a mods.txt was found. Checked $checked. If UE4SS is installed somewhere else, pass -GameDir with the copy you actually launch; otherwise install UE4SS v$Ue4ssValidatedVersion first."
}

function Get-UninstallTarget {
    <#
    Picks the Mods folder -Uninstall acts on (AUDIT FIX-02).

    The folder that actually contains the mod wins; a mods.txt in the other
    layout is irrelevant. Two installed copies are ambiguous: both paths are
    reported and nothing is touched until -ModsDir names one. When no copy
    exists, only a mods.txt that already names the mod is returned, so an
    already-removed mod is cleaned up without creating an entry in the wrong
    file. Returns $null when there is nothing to do.
    #>
    param(
        [string]$Root,
        [string]$RequestedModsDir
    )

    $win64 = Join-Path $Root "Chameleon\Binaries\Win64"
    $folders = @(Get-ModsFolders -Win64 $win64)

    if ($RequestedModsDir) {
        if (-not (Test-Path -LiteralPath $RequestedModsDir -PathType Container)) {
            throw "The -ModsDir folder was not found: '$RequestedModsDir'."
        }
        $requested = (Resolve-Path -LiteralPath $RequestedModsDir).Path.TrimEnd('\')
        $matched = @($folders | Where-Object { $_.TrimEnd('\') -ieq $requested } | Select-Object -First 1)
        if ($matched.Count -eq 0) {
            throw "-ModsDir '$requested' is not a UE4SS Mods folder of this game. Expected one of: $($folders -join ', ')."
        }
        $folders = @($matched[0])
    }

    $installed = New-Object System.Collections.Generic.List[object]
    $entries = New-Object System.Collections.Generic.List[object]
    $entryPattern = "(?m)^\s*" + [regex]::Escape($ModName) + "\s*:\s*\d+\s*$"
    foreach ($folder in $folders) {
        if (-not (Test-Path -LiteralPath $folder -PathType Container)) { continue }
        $resolved = (Resolve-Path -LiteralPath $folder).Path
        $target = Join-Path $resolved $ModName
        if (Test-Path -LiteralPath $target -PathType Container) {
            $installed.Add([pscustomobject]@{ ModsDir = $resolved; Target = $target; HadMod = $true })
            continue
        }
        $modsTxt = Join-Path $resolved "mods.txt"
        if (-not (Test-Path -LiteralPath $modsTxt -PathType Leaf)) { continue }
        if ([regex]::IsMatch([System.IO.File]::ReadAllText($modsTxt), $entryPattern)) {
            $entries.Add([pscustomobject]@{ ModsDir = $resolved; Target = $target; HadMod = $false })
        }
    }

    if ($installed.Count -eq 1) { return $installed[0] }
    if ($installed.Count -gt 1) {
        $paths = @($installed | ForEach-Object { "'$($_.Target)'" }) -join " and "
        throw "ObservationTimeUnlocker is installed in two Mods folders: $paths. Nothing was changed. Pass -ModsDir with the Mods folder to remove (one of: $($folders -join ', '))."
    }
    if ($entries.Count -eq 1) { return $entries[0] }
    if ($entries.Count -gt 1) {
        $paths = @($entries | ForEach-Object { "'$($_.ModsDir)'" }) -join " and "
        throw "The mod folder is gone, but its mods.txt entry exists in two Mods folders: $paths. Nothing was changed. Pass -ModsDir with the one to clean up."
    }
    return $null
}

function Assert-ModsWritable {
    param([string]$ModsDir)
    $probe = Join-Path $ModsDir (".$ModName.write-probe." + [guid]::NewGuid().ToString("N"))
    try {
        [System.IO.File]::WriteAllText($probe, "probe")
    } catch {
        throw "The Mods folder is not writable: '$ModsDir'. Close the game and, if the folder is protected, run this script as administrator. ($($_.Exception.Message))"
    } finally {
        if (Test-Path -LiteralPath $probe) {
            try { [System.IO.File]::Delete($probe) } catch { Write-Warn "Could not remove the write-probe file '$probe'." }
        }
    }
}

function Get-ModSource {
    # Two layouts are supported: a repository checkout (Mod\<Name>) and the
    # extracted release archive (<Name> next to this script).
    $candidates = @(
        (Join-Path $PSScriptRoot "Mod\$ModName"),
        (Join-Path $PSScriptRoot $ModName)
    )
    $incomplete = New-Object System.Collections.Generic.List[string]
    foreach ($candidate in $candidates) {
        if (-not (Test-Path -LiteralPath $candidate -PathType Container)) { continue }
        $missing = @($RequiredSourceFiles | Where-Object {
            -not (Test-Path -LiteralPath (Join-Path $candidate $_) -PathType Leaf)
        })
        if ($missing.Count -eq 0) {
            return (Resolve-Path -LiteralPath $candidate).Path
        }
        $incomplete.Add("'$candidate' is missing: $($missing -join ', ')")
    }
    if ($incomplete.Count -gt 0) {
        throw "The mod source tree is incomplete. $($incomplete -join '; '). Run this script from the repository root, or from an extracted release archive next to the '$ModName' folder."
    }
    throw "The mod files are missing. Run this script from the repository root (Mod\$ModName) or from the extracted release archive (next to the '$ModName' folder)."
}

function Assert-StagedTree {
    # Every file in the staged copy must match its source file byte for byte.
    # This runs before the installed folder is touched, so a bad copy leaves the
    # existing installation in place.
    param([string]$Source, [string]$Staging)

    $sourceRoot = (Resolve-Path -LiteralPath $Source).Path
    $stagingRoot = (Resolve-Path -LiteralPath $Staging).Path
    $sourceFiles = @(Get-ChildItem -LiteralPath $sourceRoot -Recurse -File -Force)
    $stagedFiles = @(Get-ChildItem -LiteralPath $stagingRoot -Recurse -File -Force)

    if ($sourceFiles.Count -ne $stagedFiles.Count) {
        throw "The staged copy contains $($stagedFiles.Count) files but the source has $($sourceFiles.Count). The existing installation was left untouched."
    }
    foreach ($file in $sourceFiles) {
        $relative = $file.FullName.Substring($sourceRoot.Length).TrimStart('\')
        $staged = Join-Path $stagingRoot $relative
        if (-not (Test-Path -LiteralPath $staged -PathType Leaf)) {
            throw "The staged copy is missing '$relative'. The existing installation was left untouched."
        }
        if (-not (Test-FileBytesEqual -LeftPath $file.FullName -RightPath $staged)) {
            throw "The staged copy of '$relative' does not match the source byte for byte. The existing installation was left untouched."
        }
    }
}

function Set-ModsEntry {
    param(
        [string]$ModsDir,
        [string]$Name,
        [int]$Value
    )

    $file = Join-Path $ModsDir "mods.txt"
    if (-not (Test-Path -LiteralPath $file -PathType Leaf)) {
        throw "mods.txt was not found in '$ModsDir'. The UE4SS installation looks incomplete."
    }

    # Keep the FIRST backup only. Overwriting it on every run would replace the
    # pristine file with one that already contains this mod's entry - the exact
    # state the backup exists to recover from. This copy is also the durable
    # rollback copy for the edit below.
    $backup = "$file.$Name.bak"
    if (Test-Path -LiteralPath $backup) {
        Write-Step "Keeping the existing mods.txt backup ($(Split-Path -Leaf $backup))"
    } else {
        Copy-Item -LiteralPath $file -Destination $backup -Force
        Write-Ok "Backed up mods.txt to $(Split-Path -Leaf $backup)"
    }

    $lines = [System.IO.File]::ReadAllLines($file)
    $pattern = "^\s*" + [regex]::Escape($Name) + "\s*:\s*\d+\s*$"

    # Drop this mod's entry, then collapse runs of blank lines and trim trailing
    # ones. Without this, every install/uninstall cycle left one more blank line
    # behind, because the entry is re-inserted together with its separators.
    $kept = New-Object System.Collections.Generic.List[string]
    $previousBlank = $false
    foreach ($line in $lines) {
        if ($line -match $pattern) { continue }
        $isBlank = ($line.Trim() -eq "")
        if ($isBlank -and $previousBlank) { continue }
        $kept.Add($line)
        $previousBlank = $isBlank
    }
    while ($kept.Count -gt 0 -and $kept[$kept.Count - 1].Trim() -eq "") {
        $kept.RemoveAt($kept.Count - 1)
    }

    $entry = "$Name : $Value"
    $insertAt = -1
    for ($i = 0; $i -lt $kept.Count; $i++) {
        if ($kept[$i] -match '^\s*;\s*Built-in keybinds') { $insertAt = $i; break }
    }
    if ($insertAt -ge 0) {
        # Keep exactly one blank line between the mod list and the entry, and one
        # between the entry and the built-in keybinds block.
        if ($insertAt -eq 0 -or $kept[$insertAt - 1].Trim() -ne "") {
            $kept.Insert($insertAt, "")
            $insertAt++
        }
        $kept.Insert($insertAt, $entry)
        if ($insertAt + 1 -ge $kept.Count -or $kept[$insertAt + 1].Trim() -ne "") {
            $kept.Insert($insertAt + 1, "")
        }
    } else {
        # Keep a blank line between the mod list and anything appended after it.
        if ($kept.Count -gt 0 -and $kept[$kept.Count - 1].Trim() -ne "") { $kept.Add("") }
        $kept.Add($entry)
    }

    $encoding = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllLines($file, $kept, $encoding)
    Write-Ok "mods.txt now contains '$entry'"
}

function Install-Mod {
    # ---- preflight: no file is created, moved or deleted before this block ends ----
    $root = Resolve-GameDir -Requested $GameDir
    Write-Step "Game:  $root"
    Assert-GameNotRunning
    $layout = Get-ModsLayout -Root $root
    $modsDir = $layout.ModsDir
    $source = Get-ModSource
    Write-Step "Mod:   $source"
    Assert-ModsWritable -ModsDir $modsDir

    $target = Join-Path $modsDir $ModName
    if ((Test-Path -LiteralPath $target) -and (-not (Test-Path -LiteralPath $target -PathType Container))) {
        throw "The install target exists but is not a folder: '$target'. Move it away and run this script again."
    }
    $hadInstall = Test-Path -LiteralPath $target -PathType Container

    $modsTxt = Join-Path $modsDir "mods.txt"
    $configPathName = "Scripts\config.lua"
    $stamp = Get-Date -Format "yyyyMMdd-HHmmssfff"
    $staging = Join-Path $modsDir ".$ModName.staging.$PID"
    $backupTree = Get-UnusedPath -Path (Join-Path $modsDir ".$ModName.backup.$stamp")
    $configBackup = Get-UnusedPath -Path (Join-Path $modsDir ".$ModName.config.$stamp.bak")

    if (Test-Path -LiteralPath $staging) {
        # The name is reserved for this script and this process id; anything there
        # was left by an interrupted run.
        if (-not (Remove-PathQuietly -Path $staging)) {
            throw "A stale staging folder could not be removed: '$staging'. Delete it and run this script again."
        }
    }

    $targetMoved = $false
    $newTreeInPlace = $false
    $savedConfig = $null
    $configBackupWritten = $false
    $modsTxtBefore = $null
    $removedMarker = $false

    try {
        Write-Step "Staging the new files"
        Copy-Item -LiteralPath $source -Destination $staging -Recurse -Force -ErrorAction Stop
        Assert-StagedTree -Source $source -Staging $staging
        Write-Ok "Verified the staged files byte for byte"

        # UE4SS 4.0.0 starts a mod that has enabled.txt even when mods.txt says
        # ': 0' (AUDIT OTU-06). Never install the marker; mods.txt is the only
        # activation path.
        $stagedMarker = Join-Path $staging "enabled.txt"
        if (Test-Path -LiteralPath $stagedMarker) {
            Remove-Item -LiteralPath $stagedMarker -Force -ErrorAction Stop
            $removedMarker = $true
        }

        if ($hadInstall) {
            Write-Step "Replacing the existing installation"
            $existingConfig = Join-Path $target $configPathName
            if (Test-Path -LiteralPath $existingConfig -PathType Leaf) {
                # Save the user's file twice: in memory for the immediate restore
                # and on disk so an interrupted run cannot lose it.
                $savedConfig = [System.IO.File]::ReadAllBytes($existingConfig)
                [System.IO.File]::WriteAllBytes($configBackup, $savedConfig)
                $configBackupWritten = $true
                Write-Ok "Preserved your Scripts\config.lua"
            }
            [System.IO.Directory]::Move($target, $backupTree)
            $targetMoved = $true
            Write-Step "Moved the previous installation aside"
        }

        [System.IO.Directory]::Move($staging, $target)
        $newTreeInPlace = $true
        Write-Ok "Copied $ModName -> $target"

        if ($null -ne $savedConfig) {
            $newConfig = Join-Path $target $configPathName
            $configDir = Split-Path -Parent $newConfig
            if (-not (Test-Path -LiteralPath $configDir -PathType Container)) {
                New-Item -ItemType Directory -Path $configDir -Force | Out-Null
            }
            [System.IO.File]::WriteAllBytes($newConfig, $savedConfig)
            Write-Ok "Restored your Scripts\config.lua into the new installation"
        }

        # Belt and braces: also remove a marker that was already in the tree.
        $installedMarker = Join-Path $target "enabled.txt"
        if (Test-Path -LiteralPath $installedMarker) {
            Remove-Item -LiteralPath $installedMarker -Force -ErrorAction Stop
            $removedMarker = $true
        }

        $modsTxtBefore = [System.IO.File]::ReadAllBytes($modsTxt)
        Set-ModsEntry -ModsDir $modsDir -Name $ModName -Value 1
    } catch {
        $reason = $_.Exception.Message
        Write-Host ""
        Write-Host "Installation failed: $reason" -ForegroundColor Red
        Write-Host ""
        Write-Host "Rolling back:" -ForegroundColor Yellow
        $leftovers = New-Object System.Collections.Generic.List[string]
        $configKeep = $false

        # 1. mods.txt. The in-memory bytes were read immediately before the edit.
        if ($null -ne $modsTxtBefore) {
            try {
                $currentBytes = [System.IO.File]::ReadAllBytes($modsTxt)
                if (Test-BytesEqual -Left $currentBytes -Right $modsTxtBefore) {
                    Write-Ok "mods.txt was unchanged"
                } else {
                    [System.IO.File]::WriteAllBytes($modsTxt, $modsTxtBefore)
                    Write-Ok "Restored mods.txt"
                }
            } catch {
                Write-Warn "mods.txt could not be restored: $($_.Exception.Message)"
                $leftovers.Add("mods.txt (a copy is '$modsTxt.$ModName.bak')")
            }
        }

        # 2. The installed tree: put the previous folder back, never keep a partial one.
        $treeRestored = $false
        if ($targetMoved -and (Test-Path -LiteralPath $backupTree -PathType Container)) {
            try {
                if (Test-Path -LiteralPath $target) {
                    if (-not (Remove-PathQuietly -Path $target)) {
                        throw "the partially installed files at '$target' could not be removed"
                    }
                }
                [System.IO.Directory]::Move($backupTree, $target)
                $treeRestored = $true
                Write-Ok "Restored the previous installation"
            } catch {
                Write-Warn "The previous installation could not be restored: $($_.Exception.Message)"
                $leftovers.Add("previous installation: '$backupTree' (move it back to '$target')")
            }
        } elseif ($targetMoved) {
            Write-Warn "The backup of the previous installation is missing: '$backupTree'"
            $leftovers.Add("previous installation backup: '$backupTree'")
        } elseif ($newTreeInPlace) {
            if (Remove-PathQuietly -Path $target) {
                $treeRestored = $true
                Write-Ok "Removed the partially installed files"
            } else {
                $leftovers.Add("partially installed files: '$target' (delete that folder)")
            }
        } else {
            $treeRestored = $true
            if ($hadInstall) { Write-Ok "The existing installation was not touched" } else { Write-Ok "No files were installed" }
        }

        # 3. The user's config. The restored tree normally brings it back; write
        # the saved bytes explicitly if it does not.
        if ($null -ne $savedConfig) {
            if ($treeRestored) {
                try {
                    $restoredConfig = Join-Path $target $configPathName
                    $configDir = Split-Path -Parent $restoredConfig
                    if (-not (Test-Path -LiteralPath $configDir -PathType Container)) {
                        New-Item -ItemType Directory -Path $configDir -Force | Out-Null
                    }
                    $configMatches = $false
                    if (Test-Path -LiteralPath $restoredConfig -PathType Leaf) {
                        $configMatches = Test-BytesEqual -Left ([System.IO.File]::ReadAllBytes($restoredConfig)) -Right $savedConfig
                    }
                    if (-not $configMatches) { [System.IO.File]::WriteAllBytes($restoredConfig, $savedConfig) }
                    Write-Ok "Confirmed your Scripts\config.lua"
                } catch {
                    Write-Warn "The saved Scripts\config.lua could not be written back: $($_.Exception.Message)"
                    $configKeep = $true
                }
            } else {
                $configKeep = $true
            }
        }

        # 4. The staging folder and the transient config backup.
        if (Test-Path -LiteralPath $staging) {
            if (Remove-PathQuietly -Path $staging) {
                Write-Ok "Removed the staging folder"
            } else {
                $leftovers.Add("staging folder: '$staging'")
            }
        }
        if ($configBackupWritten) {
            if ($configKeep) {
                $leftovers.Add("your config: '$configBackup' (copy it to '$target\$configPathName')")
            } elseif (-not (Remove-PathQuietly -Path $configBackup)) {
                $leftovers.Add("config backup: '$configBackup'")
            }
        }

        Write-Host ""
        if ($leftovers.Count -eq 0) {
            if ($hadInstall) {
                Write-Host "Rollback complete: the previous installation, your settings and mods.txt are unchanged." -ForegroundColor Yellow
            } else {
                Write-Host "Rollback complete: no files were installed and mods.txt is unchanged." -ForegroundColor Yellow
            }
        } else {
            Write-Host "Rollback incomplete. These paths need attention:" -ForegroundColor Red
            foreach ($item in $leftovers) { Write-Host "  * $item" -ForegroundColor Red }
        }
        $script:ExitCode = 1
        return
    }

    # ---- success: remove transaction leftovers, keep the documented backups ----
    $cleanupLeftovers = New-Object System.Collections.Generic.List[string]
    if (-not (Remove-PathQuietly -Path $staging)) { $cleanupLeftovers.Add($staging) }
    if ($targetMoved -and -not (Remove-PathQuietly -Path $backupTree)) { $cleanupLeftovers.Add($backupTree) }
    if ($configBackupWritten -and -not (Remove-PathQuietly -Path $configBackup)) { $cleanupLeftovers.Add($configBackup) }

    Write-Host ""
    if ($cleanupLeftovers.Count -gt 0) {
        Write-Warn "Installed, but these transaction files could not be removed:"
        foreach ($item in $cleanupLeftovers) { Write-Warn "    $item" }
        Write-Warn "Delete them manually; they are not part of the mod."
    }
    Write-Host "ObservationTimeUnlocker v$ModVersion installed." -ForegroundColor Green
    if ($null -ne $savedConfig) {
        Write-Host "  Your Scripts\config.lua was preserved."
    }
    if ($removedMarker) {
        Write-Host "  enabled.txt is gone: mods.txt alone decides whether the mod starts."
    }
    Write-Host "Next: launch the game, host a PRIVATE Chicken lobby with mods allowed,"
    Write-Host "      and check UE4SS.log for '[ObservationTimeUnlocker] v$ModVersion loaded'."
}

function Uninstall-Mod {
    $root = Resolve-GameDir -Requested $GameDir
    Write-Step "Game:  $root"
    Assert-GameNotRunning

    # Uninstall only needs the Mods folders: a game whose UE4SS setup is already
    # half removed can still be cleaned up. The folder that actually contains the
    # mod decides where mods.txt is edited - not the folder that happens to have
    # a mods.txt (AUDIT FIX-02).
    $plan = Get-UninstallTarget -Root $root -RequestedModsDir $ModsDir
    if ($null -eq $plan) {
        Write-Host ""
        Write-Host "ObservationTimeUnlocker is not installed in any UE4SS Mods folder; nothing was changed." -ForegroundColor Yellow
        return
    }

    $selectedModsDir = $plan.ModsDir
    Write-Step "Mods:  $selectedModsDir"
    $target = $plan.Target
    $modsTxt = Join-Path $selectedModsDir "mods.txt"
    $hasModsTxt = Test-Path -LiteralPath $modsTxt -PathType Leaf
    $stamp = Get-Date -Format "yyyyMMdd-HHmmssfff"
    $trash = Get-UnusedPath -Path (Join-Path $selectedModsDir ".$ModName.backup.$stamp")
    $configBackup = Join-Path $selectedModsDir "$ModName.config.lua.bak"
    $modsTxtBefore = $null
    $movedAside = $false

    if ($plan.HadMod -and (Test-Path -LiteralPath $target) -and (-not (Test-Path -LiteralPath $target -PathType Container))) {
        throw "The mod path is not a folder: '$target'. Remove it by hand and run this script again."
    }

    # Back up the user's config before anything is moved. If this fails, nothing
    # has been removed yet.
    if ($plan.HadMod -and (Test-Path -LiteralPath (Join-Path $target "Scripts\config.lua") -PathType Leaf)) {
        if ($KeepConfig) {
            try {
                Copy-Item -LiteralPath (Join-Path $target "Scripts\config.lua") -Destination $configBackup -Force -ErrorAction Stop
                Write-Ok "Kept your config as $(Split-Path -Leaf $configBackup)"
            } catch {
                throw "Could not save your Scripts\config.lua to '$configBackup': $($_.Exception.Message). Nothing was removed."
            }
        }
    }

    if ($hasModsTxt) {
        $modsTxtBefore = [System.IO.File]::ReadAllBytes($modsTxt)
    }

    try {
        if ($plan.HadMod -and (Test-Path -LiteralPath $target)) {
            # Rename first so a failed mods.txt edit can put the folder back intact.
            [System.IO.Directory]::Move($target, $trash)
            $movedAside = $true
        }
        if ($null -ne $modsTxtBefore) {
            Set-ModsEntry -ModsDir $selectedModsDir -Name $ModName -Value 0
        }
    } catch {
        $reason = $_.Exception.Message
        if ($null -ne $modsTxtBefore) {
            try {
                $currentBytes = [System.IO.File]::ReadAllBytes($modsTxt)
                if (-not (Test-BytesEqual -Left $currentBytes -Right $modsTxtBefore)) {
                    [System.IO.File]::WriteAllBytes($modsTxt, $modsTxtBefore)
                    Write-Ok "Restored mods.txt"
                }
            } catch {
                $reason = "$reason mods.txt could not be restored: $($_.Exception.Message)"
            }
        }
        if ($movedAside -and (Test-Path -LiteralPath $trash)) {
            try {
                [System.IO.Directory]::Move($trash, $target)
                Write-Ok "Restored the mod folder"
            } catch {
                $reason = "$reason The mod folder could not be moved back from '$trash': $($_.Exception.Message)"
            }
        }
        throw "Removal failed and was rolled back: $reason"
    }

    if ($movedAside) {
        if (Remove-PathQuietly -Path $trash) {
            Write-Ok "Removed $target"
        } else {
            Write-Warn "The mod folder was removed from the Mods list but its contents could not be deleted: '$trash'"
        }
    } elseif ($plan.HadMod) {
        Write-Step "Mod folder was not present"
    }

    # Clean transaction folders left by an interrupted install or update.
    $staleFolders = @(Get-ChildItem -LiteralPath $selectedModsDir -Force -Directory -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -like ".$ModName.staging.*" -or $_.Name -like ".$ModName.backup.*" })
    foreach ($folder in $staleFolders) {
        if (Remove-PathQuietly -Path $folder.FullName) {
            Write-Ok "Removed stale transaction folder $($folder.Name)"
        } else {
            Write-Warn "Could not remove stale transaction folder: '$($folder.FullName)'"
        }
    }

    # The summary has to match what really happened on disk (AUDIT FIX-02).
    Write-Host ""
    if ($plan.HadMod) {
        Write-Host "ObservationTimeUnlocker removed from '$selectedModsDir'." -ForegroundColor Green
        if ($hasModsTxt) {
            Write-Host "  mods.txt now has a disabled '$ModName : 0' entry; delete the line if you prefer."
        } else {
            Write-Host "  There was no mods.txt in that folder, so no entry was changed." -ForegroundColor Yellow
        }
    } else {
        Write-Host "ObservationTimeUnlocker was not installed in '$selectedModsDir'." -ForegroundColor Yellow
        if ($hasModsTxt) {
            Write-Host "  Its leftover mods.txt entry was disabled ('$ModName : 0')." -ForegroundColor Green
        } else {
            Write-Host "  Nothing was changed." -ForegroundColor Yellow
        }
    }
}

$script:ExitCode = 0
try {
    if ($ModsDir -and -not $Uninstall) {
        throw "-ModsDir is only valid together with -Uninstall."
    }
    if ($Uninstall) { Uninstall-Mod } else { Install-Mod }
} catch {
    Write-Host ""
    if ($Uninstall) {
        Write-Host "Uninstall failed: $($_.Exception.Message)" -ForegroundColor Red
    } else {
        Write-Host "Installation failed: $($_.Exception.Message)" -ForegroundColor Red
    }
    $script:ExitCode = 1
}
exit $script:ExitCode
