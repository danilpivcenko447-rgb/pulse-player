# Скрипт сборки автономного установщика Pulse (Pulse-Setup.exe)
param(
    [string]$DistDir = "",
    [string]$Version = ""
)

$ErrorActionPreference = "Stop"
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$OutputEncoding = [System.Text.Encoding]::UTF8

$scriptDir = $PSScriptRoot
$projectRoot = Split-Path -Parent $scriptDir

if (-not $DistDir) {
    $DistDir = Join-Path $projectRoot "dist"
}
$appDir = Join-Path $DistDir "Pulse"
$iconPath = Join-Path $projectRoot "resources\icon.ico"
$cscPath = "C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe"

if (-not (Test-Path $cscPath)) {
    Write-Error "Компилятор csc.exe не найден по пути $cscPath"
}

if (-not (Test-Path $appDir) -or -not (Test-Path (Join-Path $appDir "Pulse.exe"))) {
    Write-Error "Папка $appDir не найдена или не содержит Pulse.exe. Сначала выполните сборку проекта."
}

if (-not $Version) {
    try {
        $gitTag = git describe --tags --abbrev=0 2>$null
        if ($LASTEXITCODE -eq 0 -and $gitTag) { $Version = $gitTag.Trim() }
    } catch {}
    if (-not $Version) {
        $Version = "v" + (Get-Date -Format "yyyy.MM.dd")
    }
}

Write-Host ""
Write-Host "=== Сборка установщика Pulse ($Version) ===" -ForegroundColor Magenta
Write-Host ""

# 1. Компиляция Uninstall.exe и копирование в dist/Pulse
Write-Host "1. Компиляция Uninstall.exe..." -ForegroundColor Cyan
$uninstallCs = Join-Path $scriptDir "Uninstall.cs"
$uninstallExe = Join-Path $appDir "Uninstall.exe"

& $cscPath /nologo /target:winexe /optimize+ /platform:x64 `
    /win32icon:"$iconPath" `
    /out:"$uninstallExe" `
    "$uninstallCs"

if ($LASTEXITCODE -ne 0) {
    Write-Error "Ошибка компиляции Uninstall.exe"
}
Write-Host "  Создан деинсталлятор: $uninstallExe" -ForegroundColor Gray

# 2. Очистка временных файлов из папки сборки перед упаковкой
Write-Host "2. Очистка временных файлов..." -ForegroundColor Cyan
Remove-Item -Force -ErrorAction SilentlyContinue `
    "$appDir\pulse_debug.log", `
    "$appDir\out.log", `
    "$appDir\app_out.txt", `
    "$appDir\app_err.txt"

Get-ChildItem -Path "$appDir" -Recurse -Include "__pycache__", "*.pyc", "*.pyo" -ErrorAction SilentlyContinue `
    | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue

# 3. Создание промежуточного zip-архива для упаковки внутрь установщика
Write-Host "3. Создание zip-пакета сборки..." -ForegroundColor Cyan
$payloadZip = Join-Path $DistDir "PulsePayload.zip"
if (Test-Path $payloadZip) {
    Remove-Item -Force $payloadZip -ErrorAction SilentlyContinue
}

$totalBytes = (Get-ChildItem -Path $appDir -Recurse -File | Measure-Object -Property Length -Sum).Sum
$totalMB = [math]::Round($totalBytes / 1MB, 1)

Add-Type -AssemblyName System.IO.Compression.FileSystem
[System.IO.Compression.ZipFile]::CreateFromDirectory($appDir, $payloadZip, [System.IO.Compression.CompressionLevel]::Optimal, $false)

$zipSizeMB = [math]::Round((Get-Item $payloadZip).Length / 1MB, 1)
Write-Host "  Размер сжатого пакета: $zipSizeMB МБ (распакованный: $totalMB МБ)" -ForegroundColor Gray

# Генерируем временный файл метаданных сборки (версия и требуемое место на диске)
$metaCs = Join-Path $DistDir "InstallerMeta.cs"
$metaCode = @"
using System.Reflection;
[assembly: AssemblyTitle("Pulse Setup")]
[assembly: AssemblyProduct("Pulse")]
[assembly: AssemblyInformationalVersion("$Version")]
[assembly: AssemblyDescription("~$totalMB МБ")]
"@
[System.IO.File]::WriteAllText($metaCs, $metaCode, [System.Text.Encoding]::UTF8)

# 4. Компиляция итогового автономного установщика Pulse-Setup.exe
Write-Host "4. Компиляция автономного установщика Pulse-Setup.exe..." -ForegroundColor Cyan
$setupCs = Join-Path $scriptDir "Setup.cs"
$setupExe = Join-Path $DistDir "Pulse-Setup.exe"

if (Test-Path $setupExe) {
    Remove-Item -Force $setupExe -ErrorAction SilentlyContinue
}

& $cscPath /nologo /target:winexe /optimize+ /platform:x64 `
    /win32icon:"$iconPath" `
    /resource:"$payloadZip,PulsePayload.zip" `
    /r:System.IO.Compression.dll `
    /r:System.IO.Compression.FileSystem.dll `
    /r:System.Windows.Forms.dll `
    /r:System.Drawing.dll `
    /out:"$setupExe" `
    "$setupCs" "$metaCs"

if ($LASTEXITCODE -ne 0) {
    Remove-Item -Force $payloadZip -ErrorAction SilentlyContinue
    Remove-Item -Force $metaCs -ErrorAction SilentlyContinue
    Write-Error "Ошибка компиляции Pulse-Setup.exe"
}

# Удаляем временные файлы упаковки
Remove-Item -Force $payloadZip -ErrorAction SilentlyContinue
Remove-Item -Force $metaCs -ErrorAction SilentlyContinue

$setupSizeMB = [math]::Round((Get-Item $setupExe).Length / 1MB, 1)
Write-Host ""
Write-Host "УСПЕХ: Установщик успешно создан!" -ForegroundColor Green
Write-Host "  Файл:   $setupExe" -ForegroundColor Yellow
Write-Host "  Размер: $setupSizeMB МБ" -ForegroundColor Gray
Write-Host "  Папка сборки dist\Pulse сохранена на месте." -ForegroundColor Gray
Write-Host ""
