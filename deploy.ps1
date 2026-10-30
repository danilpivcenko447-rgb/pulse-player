# Deployment script for MusicPlayer (Windows x64)
# Использование:
#   .\deploy.ps1                    - Полный цикл: сборка Release -> windeployqt -> упаковка в ZIP
#   .\deploy.ps1 -SkipBuild         - Пропустить компиляцию C++, взять существующий build\MusicPlayer.exe
#   .\deploy.ps1 -QuickSync         - Быстро обновить скрипт Whisper, ресурсы, exe и пересобрать ZIP (без долгого windeployqt)
#   .\deploy.ps1 -ZipOnly           - Только пересобрать ZIP из dist\MusicPlayer
#   .\deploy.ps1 -NoZip             - Только подготовить dist\MusicPlayer (без сжатия ZIP, удобно для тестов)
#   .\deploy.ps1 -WithSubfolder     - Вложить корневую папку MusicPlayer\ внутрь архива (по умолчанию: файлы в корне архива)
param(
    [switch]$SkipBuild,
    [switch]$QuickSync,
    [switch]$ZipOnly,
    [switch]$NoZip,
    [switch]$WithSubfolder
)

$ErrorActionPreference = "Stop"

# Корректная кодировка UTF-8 для красивого вывода кириллицы в консоли PowerShell
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$OutputEncoding = [System.Text.Encoding]::UTF8

$projectRoot = $PSScriptRoot
Set-Location $projectRoot

# Проверяем, не запущен ли плеер, чтобы избежать блокировки файлов
$runningProc = Get-Process MusicPlayer -ErrorAction SilentlyContinue
if ($runningProc) {
    Write-Warning "MusicPlayer.exe сейчас запущен (PID $($runningProc.Id)). Если возникнут ошибки доступа, закройте плеер."
}

# ─── Версия из git или дата ───────────────────────────────────────────────────
$version = ""
try {
    $gitTag = git describe --tags --abbrev=0 2>$null
    if ($LASTEXITCODE -eq 0 -and $gitTag) { $version = $gitTag.Trim() }
} catch {}
if (-not $version) {
    $version = "v" + (Get-Date -Format "yyyy.MM.dd")
}
$zipName = "MusicPlayer-Windows-x64-$version.zip"

Write-Host ""
Write-Host "  MusicPlayer deploy  |  $version" -ForegroundColor Magenta
Write-Host ""

# ─── Пути ─────────────────────────────────────────────────────────────────────
$qtDir    = "C:\Qt\6.12.0\mingw_64"
$mingwDir = "C:\Qt\Tools\mingw1310_64\bin"
$cmakeDir = "C:\Qt\Tools\CMake_64\bin"
$ninjaDir = "C:\Qt\Tools\Ninja"

$distDir  = Join-Path $projectRoot "dist"
$appDir   = Join-Path $distDir "MusicPlayer"
$zipPath  = Join-Path $distDir $zipName
$latestZipPath = Join-Path $distDir "MusicPlayer.zip"
$exeBuild = Join-Path $projectRoot "build\MusicPlayer.exe"

# ─── 1. Проверка окружения ─────────────────────────────────────────────────────
if (-not $ZipOnly -and -not $QuickSync) {
    Write-Host "=== 1. Checking build environment ===" -ForegroundColor Cyan
    if (-not (Test-Path "$qtDir\bin\windeployqt.exe")) {
        Write-Error "Qt не найден в $qtDir. Проверьте путь."
    }
    $env:PATH = "$cmakeDir;$ninjaDir;$mingwDir;$qtDir\bin;" + $env:PATH
}

# ─── 2. Сборка CMake ──────────────────────────────────────────────────────────
if (-not $SkipBuild -and -not $ZipOnly -and -not $QuickSync) {
    Write-Host "=== 2. Building MusicPlayer (Release) ===" -ForegroundColor Cyan
    cmake --build build --config Release --target MusicPlayer
    if ($LASTEXITCODE -ne 0) {
        Write-Error "Сборка завершилась с ошибкой (код $LASTEXITCODE)"
    }
}

# ─── 3. Подготовка dist/MusicPlayer ───────────────────────────────────────────
if (-not $ZipOnly) {
    if (-not (Test-Path $distDir)) {
        New-Item -ItemType Directory -Path $distDir -Force | Out-Null
    }

    if ($QuickSync) {
        Write-Host "=== Quick sync: updating scripts, exe and resources ===" -ForegroundColor Cyan
        if (-not (Test-Path $appDir)) {
            Write-Error "Папка dist\MusicPlayer не найдена. Запустите deploy.ps1 без флага -QuickSync."
        }
        # Обновляем exe, если скомпилирован более свежий
        if (Test-Path $exeBuild) {
            Copy-Item -Force $exeBuild "$appDir\"
            Write-Host "  Synchronized MusicPlayer.exe from build/" -ForegroundColor Gray
        }
    } else {
        Write-Host "=== 3. Preparing dist\MusicPlayer ===" -ForegroundColor Cyan
        if (-not (Test-Path $exeBuild)) {
            Write-Error "build\MusicPlayer.exe не найден. Запустите без -SkipBuild или проверьте сборку."
        }

        if (Test-Path $appDir) { Remove-Item -Recurse -Force $appDir }
        New-Item -ItemType Directory -Path $appDir -Force | Out-Null

        # Основной exe
        Copy-Item $exeBuild "$appDir\"
    }

    # Ресурсы
    if (Test-Path "resources") {
        Copy-Item -Recurse -Force "resources" "$appDir\"
        Write-Host "  Synchronized resources/" -ForegroundColor Gray
    }

    # Python-скрипт Whisper рядом с exe
    if (Test-Path "faster_whisper_words.py") {
        Copy-Item -Force "faster_whisper_words.py" "$appDir\"
        Write-Host "  Synchronized faster_whisper_words.py" -ForegroundColor Gray
    }

    # Guaranteed Qt6SpatialAudio.dll
    if (Test-Path "$qtDir\bin\Qt6SpatialAudio.dll") {
        Copy-Item -Force "$qtDir\bin\Qt6SpatialAudio.dll" "$appDir\"
        Write-Host "  Synchronized Qt6SpatialAudio.dll" -ForegroundColor Gray
    }

    # ─── 4. windeployqt (только при полной подготовке) ─────────────────────────
    if (-not $QuickSync) {
        Write-Host "=== 4. Running windeployqt ===" -ForegroundColor Cyan
        & "$qtDir\bin\windeployqt.exe" --release --compiler-runtime --qmldir "$projectRoot\qml" "$appDir\MusicPlayer.exe"
        if ($LASTEXITCODE -ne 0) {
            Write-Error "windeployqt завершился с ошибкой (код $LASTEXITCODE)"
        }
    }
}

# ─── Гарантированная синхронизация скриптов и exe в режиме ZipOnly ───────────
if ($ZipOnly) {
    if (Test-Path $exeBuild) {
        Copy-Item -Force $exeBuild "$appDir\"
        Write-Host "  Synchronized MusicPlayer.exe into dist" -ForegroundColor Gray
    }
    if (Test-Path "faster_whisper_words.py") {
        Copy-Item -Force "faster_whisper_words.py" "$appDir\"
        Write-Host "  Synchronized faster_whisper_words.py into dist" -ForegroundColor Gray
    }
    if (Test-Path "$qtDir\bin\Qt6SpatialAudio.dll") {
        Copy-Item -Force "$qtDir\bin\Qt6SpatialAudio.dll" "$appDir\"
        Write-Host "  Synchronized Qt6SpatialAudio.dll into dist" -ForegroundColor Gray
    }
}

# ─── Вспомогательные файлы в билде (run.bat и README.txt) ─────────────────────
if (Test-Path $appDir) {
    $runBat = "@echo off`r`nstart """" ""%~dp0MusicPlayer.exe"""
    [System.IO.File]::WriteAllText((Join-Path $appDir "run.bat"), $runBat, [System.Text.Encoding]::ASCII)

    $readmeLines = @(
        "MusicPlayer $version - Windows 10/11 (64-bit)",
        "===========================================================",
        "",
        "Как запустить:",
        "1. Распакуйте архив в любую удобную папку.",
        "2. Запустите MusicPlayer.exe или run.bat.",
        "3. Установка не требуется - все библиотеки Qt и кодеки уже включены.",
        "",
        "Генерация караоке-текста (Whisper):",
        "Для работы кнопки 'Сгенерировать текст (Whisper)':",
        "- Установите Python 3.10+ (добавьте python в PATH)",
        "- Выполните в терминале: pip install -U faster-whisper",
        "- При наличии видеокарты NVIDIA генерация происходит на GPU.",
        "",
        "Приятного прослушивания!"
    )
    $readmeContent = ($readmeLines -join "`r`n") + "`r`n"
    [System.IO.File]::WriteAllText((Join-Path $appDir "README.txt"), $readmeContent, (New-Object System.Text.UTF8Encoding $false))
    Write-Host "  Updated README.txt and run.bat" -ForegroundColor Gray

    # Очистка мусора перед сжатием
    Get-ChildItem -Path "$appDir" -Recurse -Include "__pycache__", "*.pyc", "*.pyo" -ErrorAction SilentlyContinue `
        | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
    Get-ChildItem -Path "$appDir\*" -Recurse -Include *.pdb, *.lib, *.a, *.exp, *.ilk, *.tmp `
        | Remove-Item -Force -ErrorAction SilentlyContinue
}

# ─── 5. Упаковка в ZIP ────────────────────────────────────────────────────────
if ($NoZip) {
    Write-Host ""
    Write-Host "SUCCESS: dist\MusicPlayer собран (упаковка в ZIP пропущена по ключу -NoZip)." -ForegroundColor Green
    Write-Host "  Папка: $appDir" -ForegroundColor Yellow
    exit 0
}

Write-Host "=== 5. Compressing into ZIP ===" -ForegroundColor Cyan

if (-not (Test-Path $appDir)) {
    Write-Error "Папка $appDir не найдена. Проверьте сборку."
}

# Удаляем старый архив с тем же именем
if (Test-Path $zipPath) {
    try {
        Remove-Item -Force $zipPath -ErrorAction Stop
        Write-Host "  Removed old $zipName" -ForegroundColor Gray
    } catch {
        Write-Warning "Не удалось удалить $zipPath. Создаем архив с суффиксом даты..."
        $zipPath = Join-Path $distDir ("MusicPlayer-Windows-x64-" + (Get-Date -Format "yyyyMMdd-HHmmss") + ".zip")
    }
}

# Очищаем устаревшие промежуточные архивы из dist
Get-ChildItem -Path $distDir -Filter "MusicPlayer-Windows-x64-*.zip" -ErrorAction SilentlyContinue `
    | Where-Object { $_.FullName -ne $zipPath } `
    | ForEach-Object {
        try { Remove-Item -Force $_.FullName -ErrorAction Stop } catch {}
    }

Add-Type -AssemblyName System.IO.Compression.FileSystem

$totalBytes = (Get-ChildItem -Path $appDir -Recurse -File | Measure-Object -Property Length -Sum).Sum
$totalMB = [math]::Round($totalBytes / 1MB, 1)
Write-Host "  Исходный размер папки: $totalMB МБ" -ForegroundColor Gray
Write-Host "  Сжатие (Optimal) - подождите..." -ForegroundColor Gray

$includeBaseDir = [bool]$WithSubfolder

$sw = [System.Diagnostics.Stopwatch]::StartNew()
[System.IO.Compression.ZipFile]::CreateFromDirectory(
    $appDir,
    $zipPath,
    [System.IO.Compression.CompressionLevel]::Optimal,
    $includeBaseDir
)
$sw.Stop()

# Создаем копию MusicPlayer.zip для удобства (стабильный файл без дат в имени)
try {
    Copy-Item -Force $zipPath $latestZipPath
    Write-Host "  Created convenience copy: dist\MusicPlayer.zip" -ForegroundColor Gray
} catch {}

# ─── 6. Проверка архива ───────────────────────────────────────────────────────
if (-not (Test-Path $zipPath)) {
    Write-Error "ZIP-архив не создан. Проверьте свободное место на диске."
}

$zipSizeMB = [math]::Round((Get-Item $zipPath).Length / 1MB, 1)
$ratio = if ($totalBytes -gt 0) { [math]::Round((1 - (Get-Item $zipPath).Length / $totalBytes) * 100) } else { 0 }
$zipOk = $true

try {
    $zip = [System.IO.Compression.ZipFile]::OpenRead($zipPath)
    $entries = $zip.Entries | ForEach-Object { $_.FullName -replace '\\', '/' }
    $zip.Dispose()

    $reqPrefix = if ($includeBaseDir) { "MusicPlayer/" } else { "" }
    $requiredFiles = @("${reqPrefix}MusicPlayer.exe", "${reqPrefix}README.txt", "${reqPrefix}faster_whisper_words.py")
    foreach ($req in $requiredFiles) {
        if (-not ($entries -contains $req)) {
            $zipOk = $false
            Write-Host "  ОШИБКА: $req не найден в архиве" -ForegroundColor Red
        }
    }

    Write-Host "  Файлов в архиве: $($entries.Count)" -ForegroundColor Gray
} catch {
    $zipOk = $false
    Write-Host "  ОШИБКА: архив не открывается: $_" -ForegroundColor Red
}

# ─── Итог ─────────────────────────────────────────────────────────────────────
Write-Host ""
if ($zipOk) {
    Write-Host "SUCCESS: дистрибутив готов и проверен!" -ForegroundColor Green
    Write-Host "  Папка приложения:  $appDir" -ForegroundColor Yellow
    Write-Host "  ZIP релиз:         $zipPath" -ForegroundColor Yellow
    Write-Host "  ZIP удобный:       $latestZipPath" -ForegroundColor Yellow
    Write-Host ("  Размер архива:     {0} МБ (сжато с {1} МБ, -{2}%, за {3:N1} с)" `
        -f $zipSizeMB, $totalMB, $ratio, $sw.Elapsed.TotalSeconds) -ForegroundColor Yellow
} else {
    Write-Error "Проверка архива не прошла - см. ошибки выше."
}
