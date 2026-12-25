# Both platforms use the same 2D canvas. The standard template includes FastNoiseLite.
param(
    [string]$Godot = $env:GODOT,
    [switch]$Versioned
)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$Godot = & (Join-Path $PSScriptRoot 'resolve_godot.ps1') -Godot $Godot
$folder = Join-Path $root 'build\HD2D'
$archive = Join-Path $root 'build\TunShiTianDi-HD2D.zip'
if ($Versioned) {
    $setting = Select-String '^config/version="([0-9.]+)"' -LiteralPath "$root/project.godot"
    $version = $setting.Matches[0].Groups[1].Value
    $folder = Join-Path $root "build\HD2D-v$version"
    $archive = Join-Path $root "build\TunShiTianDi-HD2D-v$version-Windows-x64.zip"
}
$player = Join-Path $folder 'TunShiTianDi.exe'
$pack = Join-Path $folder 'TunShiTianDi.pck'
$launcher = Join-Path $folder 'play-village.cmd'
New-Item -ItemType Directory -Path $folder -Force | Out-Null
& $Godot --headless --path $root --export-release 'Windows x86_64' $player
if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $pack)) {
    throw "HD-2D export failed ($LASTEXITCODE)"
}
Set-Content -LiteralPath $launcher -Encoding Ascii -Value @(
    '@echo off'
    'start "" "%~dp0TunShiTianDi.exe" -- --hd2d-tour'
)
# Keep local screenshots, saves and old exports out of the published archive.
$relativeFiles = @('README.md', 'CHANGELOG.md', 'LICENSE', 'THIRD_PARTY.md',
    'licenses/Godot-LICENSE.txt', 'licenses/Godot-COPYRIGHT.txt', 'licenses/SourceHanSerif-OFL.txt',
    'licenses/OpenCC-LICENSE.txt',
    'docs/screens/village.png', 'docs/screens/world.png', 'docs/screens/battle.png',
    'tools/BUILD_ANDROID.md')
$relativeFiles += 'docs/战利品掉率.md'
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem
$temporary = "$archive.$([guid]::NewGuid().ToString('N')).tmp"
$zip = [IO.Compression.ZipFile]::Open($temporary, [IO.Compression.ZipArchiveMode]::Create)
try {
    foreach ($path in @($player, $pack, $launcher)) {
        [IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, $path, [IO.Path]::GetFileName($path)) | Out-Null
    }
    foreach ($entry in $relativeFiles) {
        $path = Join-Path $root $entry
        [IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, $path, $entry) | Out-Null
    }
} finally {
    $zip.Dispose()
}
Move-Item -LiteralPath $temporary -Destination $archive -Force
if ($Versioned) {
    $hash = (Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash.ToLowerInvariant()
    "$hash  $([IO.Path]::GetFileName($archive))" | Set-Content -LiteralPath "$archive.sha256" -Encoding ASCII
}
Get-Item -LiteralPath $player,$pack,$archive | Select-Object FullName,Length
