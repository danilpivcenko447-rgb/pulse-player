# Deployment script for MusicPlayer (Windows x64)
$ErrorActionPreference = "Stop"

$projectRoot = $PSScriptRoot
Set-Location $projectRoot

Write-Host "=== 1. Checking build environment ===" -ForegroundColor Cyan
$qtDir = "C:\Qt\6.12.0\mingw_64"
$mingwDir = "C:\Qt\Tools\mingw1310_64\bin"
$cmakeDir = "C:\Qt\Tools\CMake_64\bin"
$ninjaDir = "C:\Qt\Tools\Ninja"

if (-not (Test-Path "$qtDir\bin\windeployqt.exe")) {
    Write-Error "Qt not found in $qtDir"
}

$env:PATH = "$cmakeDir;$ninjaDir;$mingwDir;$qtDir\bin;" + $env:PATH

Write-Host "=== 2. Building MusicPlayer (Release) ===" -ForegroundColor Cyan
cmake --build build --config Release --target MusicPlayer

Write-Host "=== 3. Preparing dist/MusicPlayer ===" -ForegroundColor Cyan
$distDir = Join-Path $projectRoot "dist"
$appDir = Join-Path $distDir "MusicPlayer"
$zipPath = Join-Path $distDir "MusicPlayer-Windows-x64.zip"

if (Test-Path $appDir) {
    Remove-Item -Recurse -Force $appDir
}
New-Item -ItemType Directory -Path $appDir -Force | Out-Null

Copy-Item "build\MusicPlayer.exe" "$appDir\"
if (Test-Path "resources") {
    Copy-Item -Recurse "resources" "$appDir\resources"
}
if (Test-Path "models") {
    Copy-Item -Recurse "models" "$appDir\models"
}

Write-Host "=== 4. Running windeployqt ===" -ForegroundColor Cyan
& "$qtDir\bin\windeployqt.exe" --release --compiler-runtime --qmldir "$projectRoot\qml" "$appDir\MusicPlayer.exe"

Write-Host "=== 5. Compressing into ZIP ===" -ForegroundColor Cyan
if (Test-Path $zipPath) {
    Remove-Item -Force $zipPath
}
Compress-Archive -Path $appDir -DestinationPath $zipPath

Write-Host "`nSUCCESS: Package created!" -ForegroundColor Green
Write-Host "Application folder: $appDir" -ForegroundColor Yellow
Write-Host "Distribution ZIP:   $zipPath" -ForegroundColor Yellow
