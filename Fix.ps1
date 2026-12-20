#Requires -Version 7.0
param(
    [Parameter(Mandatory)][string]$GamePath,
    [ValidateSet('Check', 'Install', 'Restore')][string]$Action = 'Check',
    [switch]$ReadableMenus,
    [switch]$ActivatedFanSub
)

$ErrorActionPreference = 'Stop'
if (!$IsWindows) { throw 'This patch requires Windows.' }
$game = (Resolve-Path -LiteralPath $GamePath).ProviderPath
$state = Join-Path $game '.fansub-fusionfix-backup'
$manifest = Join-Path $state 'manifest.json'
$exe = Join-Path $game 'GTAIV.exe'
$loader = Join-Path $game 'dinput8.dll'
$asi = Join-Path $game 'plugins\GTAIV.EFLC.FusionFix.asi'
$cfg = Join-Path $game 'plugins\GTAIV.EFLC.FusionFix.cfg'
$ini = Join-Path $game 'global.ini'
$wrapper = Join-Path $game 'FanSubWrapper.asi'
$disabledWrapper = "$wrapper.off"
$fanSubRequirements = @(
    'UninstallFanSub\unins000.exe',
    'common\text\russian.gxt',
    'pc\textures\fonts_r.wtd',
    'pc\textures\fonts_r_streamed_1.wtd'
)
$byteEncoding = [Text.Encoding]::Latin1
$allowedRestorePaths = @('global.ini', 'plugins\GTAIV.EFLC.FusionFix.cfg', 'plugins\GTAIV.EFLC.FusionFix.asi')

function Read-IniText([string]$Path) {
    $bytes = [IO.File]::ReadAllBytes($Path)
    if ($bytes -contains 0) { throw "Unsupported INI encoding in $Path. Use UTF-8 or an ASCII-compatible encoding." }
    return $byteEncoding.GetString($bytes)
}

function Update-IniValue($Content, $Section, $Key, [scriptblock]$Update) {
    $bomText = $byteEncoding.GetString([byte[]](0xef, 0xbb, 0xbf))
    if ($Content.StartsWith($bomText, [StringComparison]::Ordinal)) {
        return $bomText + (Update-IniValue $Content.Substring(3) $Section $Key $Update)
    }
    $lineBreak = if ($Content.Contains("`r`n") -or !$Content.Contains("`n")) { "`r`n" } else { "`n" }
    $sectionPattern = [regex]::new("(?im)^\[$([regex]::Escape($Section))\][ \t]*(?=\r?$)")
    $sections = $sectionPattern.Matches($Content)
    if ($sections.Count -gt 1) { throw "Duplicate INI section [$Section]." }
    if (!$sections.Count) {
        return $Content.TrimEnd("`r", "`n") + $lineBreak + "[$Section]" + $lineBreak + "$Key=$(& $Update '')" + $lineBreak
    }

    $start = $sections[0].Index + $sections[0].Length
    $end = [regex]::new('(?m)^\[').Match($Content, $start)
    $length = if ($end.Success) { $end.Index - $start } else { $Content.Length - $start }
    $body = $Content.Substring($start, $length)
    $keyPattern = [regex]::new("(?im)^([ \t]*$([regex]::Escape($Key))[ \t]*=[ \t]*)([^\r\n]*)")
    $keys = $keyPattern.Matches($body)
    if ($keys.Count -gt 1) { throw "Duplicate INI key $Section.$Key." }
    if ($keys.Count) {
        $newValue = & $Update $keys[0].Groups[2].Value
        $body = $keyPattern.Replace($body, { param($m) $m.Groups[1].Value + $newValue }, 1)
    } else {
        $body = $lineBreak + "$Key=$(& $Update '')" + $(if ($body) { $body } else { $lineBreak })
    }
    return $Content.Substring(0, $start) + $body + $Content.Substring($start + $length)
}

function Get-HashOrNull([string]$Path) {
    if (Test-Path -LiteralPath $Path -PathType Leaf) { return (Get-FileHash -LiteralPath $Path).Hash }
}

function Assert-GameClosed {
    $running = Get-CimInstance Win32_Process -Filter "Name='GTAIV.exe'"
    if ($running | Where-Object { !$_.ExecutablePath -or $_.ExecutablePath -eq $exe }) {
        throw 'Close GTA IV before changing its files.'
    }
}

function Set-FileFromCopy([string]$Source, [string]$Destination) {
    $temporary = "$Destination.fansub-fusionfix.tmp"
    [IO.File]::Copy($Source, $temporary, $false)
    try { [IO.File]::Move($temporary, $Destination, $true) }
    finally { if (Test-Path -LiteralPath $temporary) { Remove-Item -LiteralPath $temporary } }
}

function Restore-Files($Record) {
    if (!$Record.Files -or ($Record.Files.Path | Select-Object -Unique).Count -ne $Record.Files.Count) {
        throw 'Invalid patch backup manifest.'
    }
    foreach ($file in $Record.Files) {
        if ($file.Path -notin $allowedRestorePaths -or
            $file.Backup -ne "$(Split-Path -Leaf $file.Path).original" -or
            $file.Prepared -ne "$(Split-Path -Leaf $file.Path).prepared") {
            throw 'Unexpected filename in the patch backup manifest.'
        }
        $path = Join-Path $game $file.Path
        $currentHash = Get-HashOrNull $path
        if ($currentHash -ne $file.Before -and $currentHash -ne $file.After) {
            throw "Restore would overwrite a newer change to $($file.Path). Review the files in $state."
        }
        if ($file.Before -and (Get-HashOrNull (Join-Path $state $file.Backup)) -ne $file.Before) {
            throw "Backup verification failed for $($file.Path)."
        }
    }
    if ($Record.EnableWrapper -and (Test-Path -LiteralPath $wrapper)) {
        if ((Test-Path -LiteralPath $disabledWrapper) -or (Get-HashOrNull $wrapper) -ne $Record.WrapperHash) {
            throw 'The FanSub wrapper changed after installation. Review its filenames before restoring.'
        }
        Rename-Item -LiteralPath $wrapper -NewName 'FanSubWrapper.asi.off'
    }
    foreach ($file in $Record.Files) {
        $path = Join-Path $game $file.Path
        if ((Get-HashOrNull $path) -eq $file.Before) { continue }
        if ($file.Before) { Set-FileFromCopy (Join-Path $state $file.Backup) $path }
        else { Remove-Item -LiteralPath $path }
    }
}

if ($Action -eq 'Restore') {
    Assert-GameClosed
    $record = Get-Content -LiteralPath $manifest -Raw | ConvertFrom-Json
    Restore-Files $record
    Remove-Item -LiteralPath $manifest
    foreach ($file in $record.Files) {
        foreach ($name in $file.Backup, $file.Prepared) {
            $path = Join-Path $state $name
            if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path }
        }
    }
    [IO.Directory]::Delete($state)
    Write-Output 'Original files restored.'
    exit
}

$expectedVersions = [ordered]@{ $exe = '1.2.0.59'; $loader = '10.1.3'; $asi = '5.1.3' }
foreach ($file in $expectedVersions.Keys) {
    $installed = Get-Item -LiteralPath $file
    $expected = $expectedVersions[$file]
    if ($installed.VersionInfo.FileVersion -notmatch "^$([regex]::Escape($expected))(?:\.0)?(?:-[a-fA-F0-9]+)?$") {
        throw "Unsupported $($installed.Name) version $($installed.VersionInfo.FileVersion). Expected $expected."
    }
}
foreach ($relative in $fanSubRequirements) {
    if (!(Test-Path -LiteralPath (Join-Path $game $relative) -PathType Leaf)) {
        throw "The FanSub installation is missing $relative. Purchase, install, and activate FanSub through its official installer."
    }
}
$enableWrapper = !(Test-Path -LiteralPath $wrapper -PathType Leaf)
if ($enableWrapper -eq !(Test-Path -LiteralPath $disabledWrapper -PathType Leaf)) {
    throw 'Expected exactly one installed FanSubWrapper.asi or FanSubWrapper.asi.off in the game folder.'
}
$wrapperHash = Get-HashOrNull $(if ($enableWrapper) { $disabledWrapper } else { $wrapper })

$priority = @('plugins\GTAIV.EFLC.FusionFix.asi', 'FanSubWrapper.asi')
$iniText = if (Test-Path -LiteralPath $ini) { Read-IniText $ini } else { '' }
if ($iniText -match '(?im)^\s*LoadPlugins\s*=\s*0(?:\s|$)') {
    throw 'Plugin loading is disabled in global.ini. Enable plugin loading before applying the patch.'
}
$newIni = Update-IniValue $iniText 'GlobalSets' 'LoadExtraPlugins' {
    param($old)
    $extras = @($old.Split('|') | ForEach-Object Trim | Where-Object {
        $_ -and ($_.Replace('/', '\') -replace '^\.\\', '') -notin $priority
    })
    if (!$old -and (Test-Path -LiteralPath (Join-Path $game 'modloader\modloader.asi'))) {
        $extras += 'modloader\modloader.asi'
    }
    ($priority + $extras) -join '|'
}
$newCfg = Update-IniValue (Read-IniText $cfg) 'LANGUAGEOVERRIDE' 'Language' { '5' }

if ($Action -eq 'Check') {
    Write-Output 'Supported versions and required FanSub files found. FanSub handles the activation check. No files changed.'
    if (Test-Path -LiteralPath $manifest) { Write-Output 'An installation backup already exists.' }
    exit
}

Assert-GameClosed
if (!$ActivatedFanSub) { throw 'Confirm that you purchased and activated FanSub before installing this patch.' }
if (Test-Path -LiteralPath $state) { throw "A patch backup already exists at $state. Restore it before reinstalling." }
$otherConfigPaths = @('dinput8.ini', 'scripts\global.ini', 'plugins\global.ini', 'update\global.ini')
foreach ($relative in $otherConfigPaths) {
    $file = Join-Path $game $relative
    if ((Test-Path -LiteralPath $file) -and (Select-String -LiteralPath $file -Pattern '^\s*(LoadExtraPlugins|LoadPlugins)\s*=' -Quiet)) {
        throw "A plugin loading override exists in $relative. Merge the order manually as described in the README."
    }
}
New-Item -ItemType Directory -Path $state | Out-Null
$record = [ordered]@{ EnableWrapper = $enableWrapper; WrapperHash = $wrapperHash; Files = @() }

function Stage-File([string]$Relative, [byte[]]$NewData) {
    $path = Join-Path $game $Relative
    $name = Split-Path -Leaf $Relative
    $backup = "$name.original"
    $prepared = "$name.prepared"
    $before = Get-HashOrNull $path
    if ($before) { Copy-Item -LiteralPath $path -Destination (Join-Path $state $backup) }
    [IO.File]::WriteAllBytes((Join-Path $state $prepared), $NewData)
    $record.Files += [ordered]@{
        Path = $Relative; Backup = $backup; Prepared = $prepared
        Before = $before; After = Get-HashOrNull (Join-Path $state $prepared)
    }
}

try {
    Stage-File 'global.ini' ($byteEncoding.GetBytes($newIni))
    Stage-File 'plugins\GTAIV.EFLC.FusionFix.cfg' ($byteEncoding.GetBytes($newCfg))
    if ($ReadableMenus) {
        $copy = Join-Path $state 'menus.asi.tmp'
        try {
            $null = & (Join-Path $PSScriptRoot 'New-ReadableMenus.ps1') -Source $asi -Destination $copy
            Stage-File 'plugins\GTAIV.EFLC.FusionFix.asi' ([IO.File]::ReadAllBytes($copy))
        } finally {
            if (Test-Path -LiteralPath $copy) { Remove-Item -LiteralPath $copy }
        }
    }
    $record | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $manifest -Encoding utf8
    foreach ($file in $record.Files) {
        Set-FileFromCopy (Join-Path $state $file.Prepared) (Join-Path $game $file.Path)
    }
    if ($enableWrapper) { Rename-Item -LiteralPath $disabledWrapper -NewName 'FanSubWrapper.asi' }
} catch {
    if (Test-Path -LiteralPath $manifest) { Restore-Files ([pscustomobject]$record) }
    foreach ($entry in Get-ChildItem -LiteralPath $state -File) { Remove-Item -LiteralPath $entry.FullName }
    [IO.Directory]::Delete($state)
    throw
}
Write-Output 'FanSub and FusionFix load order configured. Start GTA IV from Steam.'
