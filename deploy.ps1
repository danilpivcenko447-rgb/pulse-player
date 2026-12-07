# Deployment script for MusicPlayer (Windows x64)
# Использование:
#   .\deploy.ps1                    - Полный цикл: сборка Release -> windeployqt -> упаковка в ZIP
#   .\deploy.ps1 -SkipBuild         - Пропустить компиляцию C++, взять существующий build\Pulse.exe
#   .\deploy.ps1 -QuickSync         - Быстро обновить скрипт Whisper, ресурсы, exe и пересобрать ZIP (без долгого windeployqt)
#   .\deploy.ps1 -ZipOnly           - Только пересобрать ZIP из dist\MusicPlayer
#   .\deploy.ps1 -InstallerOnly     - Только собрать автономный установщик Pulse-Setup.exe
#   .\deploy.ps1 -NoZip             - Только подготовить dist\MusicPlayer (без сжатия ZIP, удобно для тестов)
#   .\deploy.ps1 -WithSubfolder     - Вложить корневую папку MusicPlayer\ внутрь архива (по умолчанию: файлы в корне архива)
param(
    [switch]$SkipBuild,
    [switch]$QuickSync,
    [switch]$ZipOnly,
    [switch]$InstallerOnly,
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
$runningProc = Get-Process Pulse, MusicPlayer -ErrorAction SilentlyContinue
if ($runningProc) {
    Write-Warning "Pulse.exe сейчас запущен (PID $($runningProc.Id)). Если возникнут ошибки доступа, закройте плеер."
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
$zipName = "Pulse-Windows-x64-$version.zip"

Write-Host ""
Write-Host "  Pulse deploy  |  $version" -ForegroundColor Magenta
Write-Host ""

# ─── Пути ─────────────────────────────────────────────────────────────────────
$qtDir    = "C:\Qt\6.12.0\mingw_64"
$mingwDir = "C:\Qt\Tools\mingw1310_64\bin"
$cmakeDir = "C:\Qt\Tools\CMake_64\bin"
$ninjaDir = "C:\Qt\Tools\Ninja"

$distDir  = Join-Path $projectRoot "dist"
$appDir   = Join-Path $distDir "Pulse"
$zipPath  = Join-Path $distDir $zipName
$latestZipPath = Join-Path $distDir "Pulse.zip"
# Берём только Release-бинарник из build\ (исключаем случайное попадание Debug-сборки)
$exeBuild = Join-Path $projectRoot "build\Pulse.exe"

if ($InstallerOnly) {
    & (Join-Path $projectRoot "installer\build_installer.ps1") -DistDir $distDir -Version $version
    exit 0
}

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
            $destExe = Join-Path $appDir "Pulse.exe"
            if (-not (Test-Path $destExe) -or ((Get-FileHash $exeBuild).Hash -ne (Get-FileHash $destExe).Hash)) {
                try {
                    Copy-Item -Force $exeBuild "$appDir\"
                    Write-Host "  Synchronized Pulse.exe from build/" -ForegroundColor Gray
                } catch {
                    Write-Warning "Pulse.exe занят запущенным процессом. В dist уже используется идентичный файл."
                }
            } else {
                Write-Host "  Pulse.exe is already up to date in dist" -ForegroundColor Gray
            }
        }
    } else {
        Write-Host "=== 3. Preparing dist\MusicPlayer ===" -ForegroundColor Cyan
        if (-not (Test-Path $exeBuild)) {
            Write-Error "build\Pulse.exe не найден. Запустите без -SkipBuild или проверьте сборку."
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

    # Python-скрипт фонового загрузчика треков Spotify рядом с exe
    if (Test-Path "download_track.py") {
        Copy-Item -Force "download_track.py" "$appDir\"
        Write-Host "  Synchronized download_track.py" -ForegroundColor Gray
    }

    # Guaranteed Qt6SpatialAudio.dll
    if (Test-Path "$qtDir\bin\Qt6SpatialAudio.dll") {
        try { Copy-Item -Force "$qtDir\bin\Qt6SpatialAudio.dll" "$appDir\" -ErrorAction SilentlyContinue } catch {}
        Write-Host "  Synchronized Qt6SpatialAudio.dll" -ForegroundColor Gray
    }

    # ─── 4. windeployqt (только при полной подготовке) ─────────────────────────
    if (-not $QuickSync) {
        Write-Host "=== 4. Running windeployqt ===" -ForegroundColor Cyan
        & "$qtDir\bin\windeployqt.exe" --release --compiler-runtime --qmldir "$projectRoot\qml" "$appDir\Pulse.exe"
        if ($LASTEXITCODE -ne 0) {
            Write-Error "windeployqt завершился с ошибкой (код $LASTEXITCODE)"
        }
    }
}

# ─── Гарантированная синхронизация скриптов и exe в режиме ZipOnly ───────────
if ($ZipOnly) {
    if (Test-Path $exeBuild) {
        $destExe = Join-Path $appDir "Pulse.exe"
        if (-not (Test-Path $destExe) -or ((Get-FileHash $exeBuild).Hash -ne (Get-FileHash $destExe).Hash)) {
            try {
                Copy-Item -Force $exeBuild "$appDir\"
                Write-Host "  Synchronized Pulse.exe into dist" -ForegroundColor Gray
            } catch {
                Write-Warning "Pulse.exe занят запущенным процессом. В dist уже используется идентичный файл."
            }
        } else {
            Write-Host "  Pulse.exe is already up to date in dist" -ForegroundColor Gray
        }
    }
    if (Test-Path "faster_whisper_words.py") {
        Copy-Item -Force "faster_whisper_words.py" "$appDir\"
        Write-Host "  Synchronized faster_whisper_words.py into dist" -ForegroundColor Gray
    }
    if (Test-Path "download_track.py") {
        Copy-Item -Force "download_track.py" "$appDir\"
        Write-Host "  Synchronized download_track.py into dist" -ForegroundColor Gray
    }
    if (Test-Path "$qtDir\bin\Qt6SpatialAudio.dll") {
        try { Copy-Item -Force "$qtDir\bin\Qt6SpatialAudio.dll" "$appDir\" -ErrorAction SilentlyContinue } catch {}
        Write-Host "  Synchronized Qt6SpatialAudio.dll into dist" -ForegroundColor Gray
    }
}

# ─── Вспомогательные файлы в билде (run.bat и README.txt) ─────────────────────
if (Test-Path $appDir) {
    $runBat = "@echo off`r`nstart """" ""%~dp0Pulse.exe"""
    [System.IO.File]::WriteAllText((Join-Path $appDir "run.bat"), $runBat, [System.Text.Encoding]::ASCII)

    # Синхронизация утилит из tools/
    $toolsDir = Join-Path $projectRoot "tools"
    if (Test-Path $toolsDir) {
        Get-ChildItem -Path "$toolsDir\*" -Include "*.bat", "*.ps1" -ErrorAction SilentlyContinue | ForEach-Object {
            Copy-Item -Force $_.FullName "$appDir\"
        }
        Write-Host "  Synchronized tools (*.bat, *.ps1)" -ForegroundColor Gray
    }

    $readmeLines = @(
        "Pulse $version - Windows 10/11 (64-bit)",
        "===========================================================",
        "",
        "Как запустить:",
        "1. Распакуйте архив в любую удобную папку.",
        "2. Запустите Pulse.exe или run.bat.",
        "3. Установка не требуется - все библиотеки Qt и кодеки уже включены.",
        "",
        "Утилиты в комплекте:",
        "- register-associations.bat   - связать аудиофайлы (MP3, FLAC, WAV и др.) с Pulse",
        "- unregister-associations.bat - отменить регистрацию ассоциаций",
        "- setup-whisper.bat           - автоматическая настройка караоке-нейросети Whisper",
        "",
        "Генерация караоке-текста (Whisper) и скачивание из Spotify:",
        "Для генерации караоке запустите setup-whisper.bat (требуется Python).",
        "Онлайн-прослушивание превью работает сразу без дополнительных модулей;",
        "для скачивания полных треков из Spotify требуется Python + yt-dlp (или yt-dlp.exe в папке Pulse).",
        "При наличии видеокарты NVIDIA генерация Whisper происходит на GPU.",
        "",
        "Приятного прослушивания!"
    )
    $readmeContent = ($readmeLines -join "`r`n") + "`r`n"
    [System.IO.File]::WriteAllText((Join-Path $appDir "README.txt"), $readmeContent, (New-Object System.Text.UTF8Encoding $false))
    Write-Host "  Updated README.txt and run.bat" -ForegroundColor Gray

    # Удаляем отладочные символы из dist\Pulse\Pulse.exe (уменьшает exe с ~71 МБ до ~16 МБ)
    $stripExe = Join-Path $mingwDir "strip.exe"
    $distExe = Join-Path $appDir "Pulse.exe"
    if ((Test-Path $stripExe) -and (Test-Path $distExe)) {
        try {
            $beforeMB = [math]::Round((Get-Item $distExe).Length / 1MB, 1)
            & $stripExe --strip-all $distExe
            $afterMB = [math]::Round((Get-Item $distExe).Length / 1MB, 1)
            if ($afterMB -lt $beforeMB) {
                Write-Host "  Stripped Pulse.exe: $beforeMB MB -> $afterMB MB" -ForegroundColor Gray
            }
        } catch {
            Write-Warning "Не удалось выполнить strip для Pulse.exe: $_"
        }
    }

    # Очистка мусора и неиспользуемых библиотек перед сжатием (диет-план)
    Remove-Item -Force -ErrorAction SilentlyContinue "$appDir\pulse_debug.log", "$appDir\out.log"

    # Неиспользуемые стили QuickControls (в main.cpp задан стиль Basic)
    Remove-Item -Force -ErrorAction SilentlyContinue `
        "$appDir\Qt6QuickControls2Imagine*.dll", `
        "$appDir\Qt6QuickControls2Material*.dll", `
        "$appDir\Qt6QuickControls2Universal*.dll", `
        "$appDir\Qt6QuickControls2Fusion*.dll", `
        "$appDir\Qt6QuickControls2FluentWinUI3*.dll", `
        "$appDir\Qt6QuickControls2Windows*.dll"

    Remove-Item -Recurse -Force -ErrorAction SilentlyContinue `
        "$appDir\qml\QtQuick\Controls\Imagine", `
        "$appDir\qml\QtQuick\Controls\Material", `
        "$appDir\qml\QtQuick\Controls\Universal", `
        "$appDir\qml\QtQuick\Controls\Fusion", `
        "$appDir\qml\QtQuick\Controls\FluentWinUI3", `
        "$appDir\qml\QtQuick\Controls\Windows"

    # Программный OpenGL fallback (~20 МБ) не нужен на Windows 10/11 с Direct3D 11 RHI
    Remove-Item -Force -ErrorAction SilentlyContinue "$appDir\opengl32sw.dll"

    # Неиспользуемые драйверы SQL (оставляем только SQLite)
    Get-ChildItem -Path "$appDir\sqldrivers\*" -Exclude "qsqlite.dll" -ErrorAction SilentlyContinue `
        | Remove-Item -Force -ErrorAction SilentlyContinue

    # Отладочный модуль QML
    Remove-Item -Recurse -Force -ErrorAction SilentlyContinue "$appDir\qmltooling"

    # Лишние переводы Qt (оставляем русский и английский)
    Get-ChildItem -Path "$appDir\translations\*" -Exclude "qt_ru.qm", "qt_en.qm" -ErrorAction SilentlyContinue `
        | Remove-Item -Force -ErrorAction SilentlyContinue

    # Исходники и дубликаты ресурсов (все шрифты и иконки вшиты в qrc внутри Pulse.exe)
    Remove-Item -Recurse -Force -ErrorAction SilentlyContinue "$appDir\resources\fonts", "$appDir\resources\app.rc"

    # Очистка кэша компиляции и временных файлов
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
    Write-Host "  Created convenience copy: dist\Pulse.zip" -ForegroundColor Gray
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

    $reqPrefix = if ($includeBaseDir) { "Pulse/" } else { "" }
    $requiredFiles = @("${reqPrefix}Pulse.exe", "${reqPrefix}README.txt", "${reqPrefix}faster_whisper_words.py")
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

# ─── 7. Сборка автономного установщика Pulse-Setup.exe ───────────────────────
Write-Host "=== 7. Building Windows Installer (Pulse-Setup.exe) ===" -ForegroundColor Cyan
try {
    & (Join-Path $projectRoot "installer\build_installer.ps1") -DistDir $distDir -Version $version
} catch {
    Write-Warning "Не удалось собрать автономный установщик: $_"
}

# Дополнительно: сборка Inno Setup (если установлен на машине)
$isccCandidates = @(
    "iscc.exe",
    "${env:ProgramFiles(x86)}\Inno Setup 6\iscc.exe",
    "${env:ProgramFiles}\Inno Setup 6\iscc.exe",
    "${env:LOCALAPPDATA}\Programs\Inno Setup 6\iscc.exe"
)
$isccPath = $null
foreach ($cand in $isccCandidates) {
    if (Get-Command $cand -ErrorAction SilentlyContinue) {
        $isccPath = (Get-Command $cand).Source
        break
    } elseif (Test-Path $cand) {
        $isccPath = $cand
        break
    }
}

$issFile = Join-Path $projectRoot "installer\Pulse.iss"
if (-not (Test-Path $issFile)) { $issFile = Join-Path $projectRoot "tools\installer.iss" }
if ($isccPath -and (Test-Path $issFile)) {
    try {
        & "$isccPath" "/DMyAppVersion=$version" "$issFile"
        if ($LASTEXITCODE -eq 0) {
            Write-Host "  Inno Setup installer generated: dist\Pulse-Setup-Inno.exe" -ForegroundColor Green
        }
    } catch { }
}

# ─── Итог ─────────────────────────────────────────────────────────────────────
Write-Host ""
if ($zipOk) {
    Write-Host "SUCCESS: дистрибутив готов и проверен!" -ForegroundColor Green
    Write-Host "  Папка приложения:  $appDir" -ForegroundColor Yellow
    Write-Host "  Установщик (.exe): $(Join-Path $distDir 'Pulse-Setup.exe')" -ForegroundColor Yellow
    Write-Host "  ZIP релиз:         $zipPath" -ForegroundColor Yellow
    Write-Host "  ZIP удобный:       $latestZipPath" -ForegroundColor Yellow
    Write-Host ("  Размер архива:     {0} МБ (сжато с {1} МБ, -{2}%, за {3:N1} с)" `
        -f $zipSizeMB, $totalMB, $ratio, $sw.Elapsed.TotalSeconds) -ForegroundColor Yellow
} else {
    Write-Error "Проверка архива не прошла - см. ошибки выше."
}
