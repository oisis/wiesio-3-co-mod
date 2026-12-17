# Install witcher3-coop into the game dir (Windows: Steam, GOG, Epic): ASI loader, WitcherNativeBridge, our plugin,
# our scripts. The Windows twin of tools/install.sh: same pins, checks and manifest, so either one can uninstall.
#
#   install.ps1 [-DryRun] [-Uninstall] [-GameDir <game root>]
#
# Without -GameDir the game is found in Steam, GOG or Epic like tools/launch/windows.ps1 does; -GameDir overrides that.
# Pins (version, sha256, url): tools/third_party.txt. Archives live in vendor/ (gitignored). Source: out/ (tools/build.sh).
#
# Manifest <game>\witcher3-coop.install, UTF-8, one line per thing we put there, paths relative to the game dir with '/':
#   <dir>/                  directory we created (trailing slash), listed parent first
#   <file>                  file we added
#   <file><TAB><backup>     file that replaced an existing one; the old file is kept as <backup>
# Uninstall works from the manifest only.
# Dry-run after an existing install shows the uninstall, then predicts against the current state.
param(
    [switch]$DryRun,
    [switch]$Uninstall,
    [string]$GameDir
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 3
Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
$Root = Split-Path -Parent $PSScriptRoot

function Die([string]$msg) { [Console]::Error.WriteLine("error: $msg"); exit 1 }
function Say([string]$msg) { if ($DryRun) { Write-Host "[dry-run] $msg" } else { Write-Host $msg } }
function In-Game([string]$rel) { Join-Path $GameDir $rel }
function Exists([string]$path) { $null -ne (Get-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue) } # a dangling link too
# a game-dir path from the manifest or the pins: relative, '/' only, no '.' or '..' segment
function Test-Rel([string]$rel) { $rel -and $rel -notmatch '^/|^[A-Za-z]:|\\|(^|/)\.\.?(/|$)' }
function Sha256([string]$path) { (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash }

if (-not $GameDir) {
    $paths = & (Join-Path $PSScriptRoot 'launch\windows.ps1') paths
    $GameDir = ($paths | Where-Object { $_ -like 'game *' }) -replace '^game\s+', ''
}
if (-not $GameDir -or -not (Exists (In-Game 'bin/x64_dx12/witcher3.exe'))) { Die "no bin/x64_dx12/witcher3.exe in '$GameDir'" }
$GameDir = Convert-Path -LiteralPath $GameDir # a file-system path for the .NET calls below
$Manifest = In-Game 'witcher3-coop.install'
if (Get-Process -Name witcher3 -ErrorAction SilentlyContinue) { Die 'the game is running, close it first' }

function Remove-Install {
    if (-not (Exists $Manifest)) { Write-Host "nothing installed (no $Manifest)"; return }
    $lines = @([IO.File]::ReadAllLines($Manifest))
    foreach ($line in $lines) {
        $rel, $backup = $line -split "`t", 2
        if (-not (Test-Rel $rel) -or ($backup -and -not (Test-Rel $backup))) { Die "bad manifest line: $line" }
    }
    foreach ($line in $lines) {
        if ($line.EndsWith('/')) { continue }
        $rel, $backup = $line -split "`t", 2
        if (-not $backup) {
            Say "remove $rel"
            if (-not $DryRun -and (Exists (In-Game $rel))) { Remove-Item -LiteralPath (In-Game $rel) -Force }
        } elseif (Exists (In-Game $backup)) {
            # the backup stays until it is moved back, so an interrupted uninstall can simply run again
            Say "restore $backup -> $rel"
            if (-not $DryRun) { Move-Item -LiteralPath (In-Game $backup) -Destination (In-Game $rel) -Force }
        } else {
            Write-Host "  backup $backup missing, kept $rel"
        }
    }
    for ($i = $lines.Count - 1; $i -ge 0; $i--) { # created dirs, deepest first
        if (-not $lines[$i].EndsWith('/')) { continue }
        Say "rmdir $($lines[$i])"
        if (-not $DryRun) {
            try { [IO.Directory]::Delete((In-Game $lines[$i])) } catch { Write-Host "  kept $($lines[$i]) (not empty)" }
        }
    }
    Say 'remove manifest'
    if (-not $DryRun) { Remove-Item -LiteralPath $Manifest -Force }
}

if ($Uninstall) { Remove-Install; exit 0 }

# ---- plan and verify everything before touching the game dir

# WitcherNativeBridge 2.0.2 is built with MSVC 14.40 and crashes on an older VC++ runtime (docs/re/native-bridge.md)
$fix = "`nfix: install the latest VC++ 2015-2022 x64 runtime from https://aka.ms/vs/17/release/vc_redist.x64.exe"
if (-not $env:SystemRoot) {
    Write-Host 'skip runtime check (not Windows)'
} else {
    # a 32-bit PowerShell on 64-bit Windows sees SysWOW64 as System32; the game is 64-bit
    $sys = if ([Environment]::Is64BitOperatingSystem -and -not [Environment]::Is64BitProcess) { 'Sysnative' } else { 'System32' }
    $dll = Join-Path $env:SystemRoot "$sys\msvcp140.dll"
    if (-not (Exists $dll)) { Die "no VC++ runtime ($dll)$fix" }
    $v = (Get-Item -LiteralPath $dll).VersionInfo
    if ($v.FileMajorPart -lt 14 -or ($v.FileMajorPart -eq 14 -and $v.FileMinorPart -lt 40)) {
        Die "msvcp140.dll is $($v.FileMajorPart).$($v.FileMinorPart), WitcherNativeBridge needs >= 14.40$fix"
    }
    Say "verify runtime msvcp140 $($v.FileMajorPart).$($v.FileMinorPart)"
}

$items = New-Object System.Collections.Generic.List[object] # Rel (destination), Src (file), Member (zip member or '')
$notes = ''
foreach ($line in [IO.File]::ReadAllLines((Join-Path $PSScriptRoot 'third_party.txt'))) {
    if ($line.StartsWith('#')) { $notes += '  ' + $line.Substring(1).Trim() + "`n"; continue }
    if (-not $line.Trim()) { $notes = ''; continue }
    $fields = @($line.Trim() -split '\s+')
    if ($fields.Count -ne 6) { Die "bad line in tools/third_party.txt: $line" }
    $name, $version, $sha, $member, $dest, $url = $fields
    if (-not (Test-Rel $dest)) { Die "bad destination in tools/third_party.txt: $dest" }
    $zip = Join-Path $Root "vendor/$name-$version.zip"
    if (-not (Exists $zip)) {
        if ($url -eq '-') { Die "$zip is missing, get it by hand:`n$notes" }
        if (-not $url.StartsWith('https://')) { Die "not an https url: $url" }
        Say "download $url -> $zip"
        if (-not $DryRun) {
            [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
            New-Item -ItemType Directory -Force -Path (Join-Path $Root 'vendor') | Out-Null
            $ProgressPreference = 'SilentlyContinue' # Windows PowerShell 5.1 downloads many times slower with the bar
            try {
                Invoke-WebRequest -Uri $url -OutFile "$zip.part" -UseBasicParsing
                if ((Sha256 "$zip.part") -ne $sha) { Die "sha256 mismatch for $url" }
                Move-Item -LiteralPath "$zip.part" -Destination $zip
            } finally {
                if (Exists "$zip.part") { Remove-Item -LiteralPath "$zip.part" -Force }
            }
        }
    }
    if (Exists $zip) {
        Say "verify $zip"
        if ((Sha256 $zip) -ne $sha) { Die "sha256 mismatch for $zip" }
    }
    $items.Add(@{ Rel = $dest; Src = $zip; Member = $member })
    $notes = ''
}

$out = Join-Path $Root 'out'
if (-not (Exists (Join-Path $out 'witcher3-coop.asi'))) { Die 'out/witcher3-coop.asi missing, run tools/build.sh first' }
$items.Add(@{ Rel = 'bin/x64_dx12/witcher3-coop.asi'; Src = (Join-Path $out 'witcher3-coop.asi'); Member = '' })
$xml = Join-Path (Join-Path $out 'config') 'w3coop.xml'
if (-not (Exists $xml)) { Die 'out/config/w3coop.xml missing, run tools/build.sh first' }
$items.Add(@{ Rel = 'bin/config/r4game/user_config_matrix/pc/w3coop.xml'; Src = $xml; Member = '' }) # options page
$scripts = Join-Path $out 'scripts'
$wsFiles = @(if (Exists $scripts) { Get-ChildItem -LiteralPath $scripts -Recurse -File | Sort-Object FullName })
if (-not ($wsFiles | Where-Object { $_.Extension -eq '.ws' })) { Die 'out/scripts missing, run tools/build.sh first' }
foreach ($f in $wsFiles) {
    $sub = $f.FullName.Substring($scripts.Length + 1) -replace '\\', '/'
    $items.Add(@{ Rel = "mods/modWitcher3Coop/content/scripts/$sub"; Src = $f.FullName; Member = '' })
}

$ours = @(if (Exists $Manifest) { [IO.File]::ReadAllLines($Manifest) })
foreach ($it in $items) {
    # the temporary copy is deleted after use: never overwrite or delete a file of that name that is not ours
    if (Exists (In-Game "$($it.Rel).w3c-tmp")) { Die "$($it.Rel).w3c-tmp already exists, resolve by hand" }
    if (-not (Exists (In-Game "$($it.Rel).w3c-backup"))) { continue }
    # ours from a previous install: the uninstall below restores it first
    if ($ours -cnotcontains "$($it.Rel)`t$($it.Rel).w3c-backup") { Die "backup $($it.Rel).w3c-backup already exists, resolve by hand" }
}

# ---- install
if (Exists $Manifest) { Remove-Install } # a re-install must never back up our own files

function Add-Manifest([string]$entry) {
    Say "write manifest: $($entry -replace "`t", ' <- ')"
    if (-not $DryRun) { [IO.File]::AppendAllText($Manifest, "$entry`n") }
}

# create missing parent dirs of $rel, recording each one; a dry run creates nothing, so it remembers what it announced
$announced = @{}
function Confirm-Dir([string]$rel) {
    if ($rel -eq '' -or (Test-Path -LiteralPath (In-Game $rel) -PathType Container) -or $announced.ContainsKey($rel)) { return }
    $announced[$rel] = $true
    $slash = $rel.LastIndexOf('/')
    if ($slash -gt 0) { Confirm-Dir $rel.Substring(0, $slash) }
    Say "mkdir $rel"
    if (-not $DryRun) { New-Item -ItemType Directory -Path (In-Game $rel) | Out-Null }
    Add-Manifest "$rel/"
}

foreach ($it in $items) {
    $rel = $it.Rel
    $dest = In-Game $rel
    $slash = $rel.LastIndexOf('/')
    if ($slash -gt 0) { Confirm-Dir $rel.Substring(0, $slash) }
    if (Exists $dest) {
        Add-Manifest "$rel`t$rel.w3c-backup" # manifest first: an interrupted run stays uninstallable
        Say "backup $rel -> $rel.w3c-backup"
        if (-not $DryRun) { Move-Item -LiteralPath $dest -Destination "$dest.w3c-backup" -Force } # -Force: hidden files too
    } else {
        Add-Manifest $rel
    }
    $from = $it.Src
    if ($it.Member) { $from = "$($it.Src):$($it.Member)" }
    Say "copy $from -> $rel"
    if ($DryRun) { continue }
    $tmp = "$dest.w3c-tmp" # write then rename: the game never sees a half-written DLL
    try {
        if ($it.Member) {
            $archive = [IO.Compression.ZipFile]::OpenRead($it.Src)
            try {
                $entry = $archive.GetEntry($it.Member)
                if (-not $entry) { Die "no $($it.Member) in $($it.Src)" }
                [IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $tmp, $true)
            } finally { $archive.Dispose() }
        } else {
            Copy-Item -LiteralPath $it.Src -Destination $tmp -Force
        }
        Move-Item -LiteralPath $tmp -Destination $dest -Force
    } finally {
        if (Exists $tmp) { Remove-Item -LiteralPath $tmp -Force }
    }
}

# Logs the plugin and the bridge write at runtime: ours (removed on uninstall) unless they existed before this
# install; a re-install has already uninstalled above, so an existing log belongs to someone else.
foreach ($rel in @('bin/x64_dx12/witcher3-coop.log', 'bin/x64_dx12/WitcherNativeBridge.log')) {
    if (-not (Exists (In-Game $rel))) { Add-Manifest $rel }
}

# The game disables a mod whose scripts failed to compile (e.g. no bridge) and keeps it disabled.
$docs = [Environment]::GetFolderPath('MyDocuments')
$settings = if ($docs) { Join-Path $docs 'The Witcher 3\mods.settings' } else { '' }
if ($settings -and (Exists $settings)) {
    $inSec = $false
    foreach ($l in [IO.File]::ReadAllLines($settings)) {
        $l = $l.Trim()
        if ($l -match '^\[') { $inSec = $l -eq '[modWitcher3Coop]' }
        elseif ($inSec -and $l -match '^enabled=(false|0)$') {
            [Console]::Error.WriteLine("warning: the game has disabled the mod in '$settings'; delete that section (or the file) to re-enable it")
        }
    }
}
