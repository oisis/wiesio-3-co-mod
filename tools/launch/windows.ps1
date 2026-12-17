# Launch The Witcher 3 with witcher3-coop on Windows (Steam, GOG, Epic).
#
#   windows.ps1 paths                    show detected paths
#   windows.ps1 [run]                    Steam copy: steam -applaunch; other copies: witcher3.exe directly
#   windows.ps1 run <extra args>         extra game args need an explicit 'run'
#   windows.ps1 logs                     follow script, plugin and ASI loader logs
#   windows.ps1 report                   write witcher3-coop-report-<time>.txt to Documents\The Witcher 3 and show it:
#                                        the mod's log lines, without the relay address, IPv4 addresses or your user
#                                        name in paths (the session code is never logged)
#
# The game is found in Steam, then GOG, then Epic; -GameDir <path> overrides detection.
# Windows loads dinput8.dll from the exe folder by itself, no override needed.
# Background: docs/re/runtime-and-platforms.md (section 1.4).
param(
    [Parameter(Position = 0)][ValidateSet('paths', 'run', 'logs', 'report')][string]$Command = 'run',
    [string]$GameDir,
    [Parameter(ValueFromRemainingArguments = $true)][string[]]$ExtraArgs = @()
)
$ErrorActionPreference = 'Stop'
$AppId = 292030
$DefaultArgs = @('--launcher-skip', '-debugscripts')

function Find-SteamGame {
    $steam = (Get-ItemProperty -Path 'HKCU:\Software\Valve\Steam' -ErrorAction SilentlyContinue).SteamPath
    if (-not $steam) { return $null }
    $vdf = [IO.Path]::Combine($steam, 'steamapps\libraryfolders.vdf')
    if (-not (Test-Path $vdf)) { return $null }
    foreach ($m in Select-String -Path $vdf -Pattern '"path"\s+"(.+)"') {
        $lib = $m.Matches[0].Groups[1].Value -replace '\\\\', '\'
        if (Test-Path -LiteralPath ([IO.Path]::Combine($lib, "steamapps\appmanifest_$AppId.acf"))) {
            return @{ Steam = $steam; Game = [IO.Path]::Combine($lib, 'steamapps\common\The Witcher 3') }
        }
    }
    return $null
}

# Library, registry and manifest paths can name a drive that is gone (a removed disk): Join-Path throws on those,
# [IO.Path]::Combine does not, and Test-Path answers false.
function Test-GameRoot([string]$dir) { $dir -and (Test-Path -LiteralPath ([IO.Path]::Combine($dir, 'bin\x64_dx12\witcher3.exe'))) }

# GOG installers (and Galaxy) write one key per game with its install folder in a 'path' value (docs/re/runtime-and-platforms.md, section 1.4)
function Find-GogGame {
    foreach ($root in 'HKLM:\SOFTWARE\WOW6432Node\GOG.com\Games', 'HKLM:\SOFTWARE\GOG.com\Games') {
        foreach ($key in Get-ChildItem -Path $root -ErrorAction SilentlyContinue) {
            $dir = (Get-ItemProperty -LiteralPath $key.PSPath -ErrorAction SilentlyContinue).path
            if (Test-GameRoot $dir) { return $dir }
        }
    }
    return $null
}

# The Epic launcher keeps one JSON manifest per installed game, with InstallLocation (same section)
function Find-EpicGame {
    $manifests = Join-Path $env:ProgramData 'Epic\EpicGamesLauncher\Data\Manifests'
    foreach ($item in Get-ChildItem -Path $manifests -Filter '*.item' -ErrorAction SilentlyContinue) {
        try { $dir = (Get-Content -LiteralPath $item.FullName -Raw | ConvertFrom-Json).InstallLocation } catch { continue }
        if (Test-GameRoot $dir) { return $dir }
    }
    return $null
}

$steamGame = Find-SteamGame
if (-not $GameDir) {
    $GameDir = if ($steamGame) { $steamGame.Game } else { Find-GogGame }
    if (-not $GameDir) { $GameDir = Find-EpicGame }
    if (-not $GameDir) { throw 'The Witcher 3 not found in Steam, GOG or Epic. Pass -GameDir "<game root>" (the folder with bin\x64_dx12\witcher3.exe).' }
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
    'report' {
        # What docs/release-testing.md asks testers to send, in one file.
        # Next to the game's own logs: a double-clicked windows.cmd closes before its output can be read
        $out = Join-Path $docs "witcher3-coop-report-$(Get-Date -Format 'yyyyMMdd-HHmmss').txt"
        # Every relay name the ini ever named (the plugin takes the last line) and the plugin logged
        $ipv4 = '\d{1,3}(\.\d{1,3}){3}'
        $names = @()
        $ini = Join-Path $bin 'witcher3-coop.ini'
        $log = Join-Path $bin 'witcher3-coop.log'
        if (Test-Path $ini) {
            $names += Select-String -Path $ini -Pattern '^\W*relay\s*=\s*([A-Za-z0-9.-]+)' | ForEach-Object { $_.Matches[0].Groups[1].Value }
        }
        if (Test-Path $log) {
            $names += Select-String -Path $log -Pattern '(config relay=|relay )([A-Za-z0-9.-]+\.[A-Za-z0-9.-]+)( ->|:| not resolved)' |
                ForEach-Object { $_.Matches[0].Groups[2].Value }
        }
        $names = @($names | Where-Object { $_ -and $_ -notmatch "^$ipv4$" } | Sort-Object -Unique |
            Sort-Object -Property Length -Descending)  # longest first: one may hold another
        function Section([string]$title, [string]$path, [scriptblock]$filter) {
            "== $title"
            if (Test-Path $path) { & $filter (Get-Content -Path $path) } else { '(none)' }
        }
        $lines = @(
            "witcher3-coop report $((Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ'))"
            "os: $([Environment]::OSVersion.VersionString), launcher: windows.ps1"
            "game     $GameDir"
            "store    $(if ($isSteam) { 'steam' } else { 'other' })"
            "loader   $(if (Test-Path (Join-Path $bin 'dinput8.dll')) { 'present' } else { 'missing' })"
            "mod      $(if (Test-Path (Join-Path $GameDir 'mods\modWitcher3Coop')) { 'present' } else { 'missing' })"
            Section 'mods.settings' (Join-Path $docs 'mods.settings') { param($l) $l }
            Section 'dinput8.log' (Join-Path $bin 'dinput8.log') { param($l) $l }
            Section 'witcher3-coop.log (last 3000 lines)' (Join-Path $bin 'witcher3-coop.log') { param($l) $l | Select-Object -Last 3000 }
            Section "scriptslog.txt, the mod's lines and errors (last 3000)" (Join-Path $docs 'scriptslog.txt') {
                param($l) $l | Where-Object { $_ -match 'W3C|error' } | Select-Object -Last 3000 }
            # The newest crash report folders and the last crash's fields, as linux.sh writes them. Never the dump,
            # the copy of the save in the folder, sysinfo.json, CrashReporter.log or crashVisitId. The Windows folders
            # are inferred from the Proton prefix (docs/re/runtime-and-platforms.md, section 4).
            '== crash reports (newest 5, UTC names)'
            $queue = Join-Path (Join-Path ([Environment]::GetFolderPath('LocalApplicationData', 'DoNotVerify')) 'REDEngine') 'ReportQueue'
            if (Test-Path $queue) {
                # a locked or vanishing crash file must not cost the rest of the report: errors only here are ignored
                Get-ChildItem -Path $queue -Directory -Filter 'Witcher3_*' -ErrorAction SilentlyContinue | Sort-Object -Property Name -Descending |
                    Select-Object -First 5 | ForEach-Object {
                        $i = Get-Item (Join-Path $_.FullName 'Witcher3.dmp') -ErrorAction SilentlyContinue
                        if ($i) {  # the time as GNU stat's %y prints it
                            $t = $i.LastWriteTime
                            "$($_.Name) $($i.Length) bytes, $($t.ToString('yyyy-MM-dd HH:mm:ss.fffffff'))00 $($t.ToString('zzz').Replace(':', ''))"
                        } else { "$($_.Name) no dump" }
                    }
            }
            '== last crash'
            $crash = Join-Path (Join-Path ([Environment]::GetFolderPath('ApplicationData', 'DoNotVerify')) 'The Witcher 3') 'CrashInfo.json'
            $fields = if (Test-Path $crash) {
                Select-String -Path $crash -AllMatches -CaseSensitive -ErrorAction SilentlyContinue -Pattern '"(timeCrash|crashPatch|crashVersion|isOom|sessionLength|locationName|region)": *("[^"]*"|[^,} \r\n]+)' |
                    ForEach-Object { $_.Matches.Value }
            }
            if ($fields) { $fields } else { '(none)' }
        )
        # The user's name only in paths: C:\Users\<name> or C:/Users/<name> (any case, also a renamed profile folder)
        $lines = $lines | ForEach-Object {
            $s = $_
            foreach ($n in $names) { $s = $s -replace [regex]::Escape($n), 'RELAY' }  # first, any case (-replace)
            $s -replace $ipv4, 'x.x.x.x' -replace '(?i)([\\/])Users([\\/])[^\\/"]+', '$1Users$2USER'
        }
        New-Item -ItemType Directory -Force -Path $docs | Out-Null  # before the game's first start
        Set-Content -Path $out -Value $lines -Encoding UTF8
        "report: $out"
        if ($env:OS -eq 'Windows_NT') { Start-Process explorer.exe "/select,`"$out`"" }
    }
}
