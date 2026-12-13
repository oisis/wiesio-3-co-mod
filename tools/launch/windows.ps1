# Launch The Witcher 3 with witcher3-coop on Windows (Steam, GOG, Epic).
#
#   windows.ps1 paths                    show detected paths
#   windows.ps1 [run]                    Steam copy: steam -applaunch; other copies: witcher3.exe directly
#   windows.ps1 run <extra args>         extra game args need an explicit 'run'
#   windows.ps1 logs                     follow script, plugin and ASI loader logs
#
# -GameDir <path> selects a non-Steam copy (GOG, Epic) or overrides detection.
# Windows loads dinput8.dll from the exe folder by itself, no override needed.
# Background: docs/re/runtime-and-platforms.md (section 1.4).
param(
    [Parameter(Position = 0)][ValidateSet('paths', 'run', 'logs')][string]$Command = 'run',
    [string]$GameDir,
    [Parameter(ValueFromRemainingArguments = $true)][string[]]$ExtraArgs = @()
)
$ErrorActionPreference = 'Stop'
$AppId = 292030
$DefaultArgs = @('--launcher-skip', '-debugscripts')

function Find-SteamGame {
    $steam = (Get-ItemProperty -Path 'HKCU:\Software\Valve\Steam' -ErrorAction SilentlyContinue).SteamPath
    if (-not $steam) { return $null }
    $vdf = Join-Path $steam 'steamapps\libraryfolders.vdf'
    if (-not (Test-Path $vdf)) { return $null }
    foreach ($m in Select-String -Path $vdf -Pattern '"path"\s+"(.+)"') {
        $lib = $m.Matches[0].Groups[1].Value -replace '\\\\', '\'
        if (Test-Path (Join-Path $lib "steamapps\appmanifest_$AppId.acf")) {
            return @{ Steam = $steam; Game = Join-Path $lib 'steamapps\common\The Witcher 3' }
        }
    }
    return $null
}

$steamGame = Find-SteamGame
if (-not $GameDir) {
    if (-not $steamGame) { throw 'Steam copy not found. Pass -GameDir "<game root>" for GOG or Epic.' }
    $GameDir = $steamGame.Game
}
if (-not (Test-Path $GameDir)) { throw "game dir not found: $GameDir" }
$isSteam = $steamGame -and (Test-Path $steamGame.Game) -and ((Resolve-Path $GameDir).Path -eq (Resolve-Path $steamGame.Game).Path)
$bin = Join-Path $GameDir 'bin\x64_dx12'
$docs = Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'The Witcher 3'

switch ($Command) {
    'paths' {
        "game     $GameDir"
        "store    $(if ($isSteam) { 'steam' } else { 'other (direct exe launch)' })"
        "docs     $docs"
        "loader   $(if (Test-Path (Join-Path $bin 'dinput8.dll')) { 'present' } else { 'missing' })"
        "mod      $(if (Test-Path (Join-Path $GameDir 'mods\modWitcher3Coop')) { 'present' } else { 'missing' })"
    }
    'run' {
        if (-not (Test-Path (Join-Path $bin 'dinput8.dll'))) { Write-Warning "ASI loader missing in $bin" }
        if (-not (Test-Path (Join-Path $GameDir 'mods\modWitcher3Coop'))) { Write-Warning 'mod not installed' }
        # ponytail: PowerShell 5.1 joins -ArgumentList with spaces, unquoted; quote here if an arg ever has spaces
        $gameArgs = $DefaultArgs + $ExtraArgs
        if ($isSteam) {
            Start-Process (Join-Path $steamGame.Steam 'steam.exe') -ArgumentList (@('-applaunch', $AppId) + $gameArgs)
        } else {
            # The exe takes no --launcher-* flags, those belong to REDprelauncher.
            Start-Process (Join-Path $bin 'witcher3.exe') -WorkingDirectory $bin -ArgumentList ($gameArgs | Where-Object { $_ -notlike '--launcher-*' })
        }
    }
    'logs' {
        $files = @(@((Join-Path $docs 'scriptslog.txt'), (Join-Path $bin 'witcher3-coop.log'), (Join-Path $bin 'dinput8.log')) | Where-Object { Test-Path $_ })
        if (-not $files) { throw 'no log files yet' }
        # ponytail: follows the first existing log only; Get-Content -Wait cannot follow several files
        Get-Content -Path $files[0] -Tail 50 -Wait
    }
}
