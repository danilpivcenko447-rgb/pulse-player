# Автоматическая настройка окружения для Whisper AI караоке в Pulse
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

Write-Host "========================================================" -ForegroundColor Cyan
Write-Host "   Настройка AI-караоке Whisper для плеера Pulse" -ForegroundColor Cyan
Write-Host "========================================================" -ForegroundColor Cyan
Write-Host ""

$pythonCmd = Get-Command python -ErrorAction SilentlyContinue

if (-not $pythonCmd) {
    Write-Host "[ВНИМАНИЕ] Python не найден в системе." -ForegroundColor Yellow
    Write-Host "Проверяем наличие Windows Package Manager (winget)..." -ForegroundColor Gray
    
    $wingetCmd = Get-Command winget -ErrorAction SilentlyContinue
    if ($wingetCmd) {
        Write-Host "Устанавливаем Python 3.11 через winget..." -ForegroundColor Cyan
        & winget install Python.Python.3.11 --silent --accept-package-agreements --accept-source-agreements
        Write-Host ""
        Write-Host "[ИНФО] Python установлен. Пожалуйста, перезапустите этот скрипт." -ForegroundColor Green
        pause
        exit 0
    } else {
        Write-Host "[ОШИБКА] Winget не найден. Установите Python 3.10+ вручную с сайта:" -ForegroundColor Red
        Write-Host "https://www.python.org/downloads/" -ForegroundColor White
        Write-Host "Обязательно включите галочку 'Add Python to PATH' при установке!" -ForegroundColor Yellow
        pause
        exit 1
    }
}

Write-Host "[OK] Python найден: " -NoNewline -ForegroundColor Green
& python --version
Write-Host ""

Write-Host "1. Обновление pip..." -ForegroundColor Cyan
& python -m pip install --upgrade pip

Write-Host ""
Write-Host "2. Установка библиотеки faster-whisper..." -ForegroundColor Cyan
& python -m pip install -U faster-whisper

if ($LASTEXITCODE -eq 0) {
    Write-Host ""
    Write-Host "========================================================" -ForegroundColor Green
    Write-Host "[УСПЕХ] AI-караоке Whisper успешно настроено!" -ForegroundColor Green
    Write-Host "Теперь кнопка 'Сгенерировать караоке' в плеере Pulse" -ForegroundColor White
    Write-Host "будет создавать пословные караоке-субтитры для треков." -ForegroundColor White
    Write-Host "========================================================" -ForegroundColor Green
} else {
    Write-Host ""
    Write-Host "[ОШИБКА] Не удалось установить faster-whisper. Проверьте подключение к сети." -ForegroundColor Red
}

Write-Host ""
pause
