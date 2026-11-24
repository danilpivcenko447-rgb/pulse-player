# Скрипт регистрации файловых ассоциаций и контекстного меню для Pulse
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

$appPath = Join-Path $PSScriptRoot "Pulse.exe"
if (-not (Test-Path $appPath)) {
    Write-Host "[ОШИБКА] Pulse.exe не найден в папке $PSScriptRoot" -ForegroundColor Red
    pause
    exit 1
}

$iconPath = Join-Path $PSScriptRoot "resources\icon.ico"
if (-not (Test-Path $iconPath)) { $iconPath = "$appPath,0" }

Write-Host "Регистрация ассоциаций Pulse..." -ForegroundColor Cyan

# 1. ProgID
$progId = "HKCU:\Software\Classes\Pulse.AudioFile"
New-Item -Path $progId -Force | Out-Null
Set-ItemProperty -Path $progId -Name "(Default)" -Value "Аудиофайл Pulse"
New-Item -Path "$progId\DefaultIcon" -Force | Out-Null
Set-ItemProperty -Path "$progId\DefaultIcon" -Name "(Default)" -Value "`"$iconPath`""

New-Item -Path "$progId\shell\open\command" -Force | Out-Null
Set-ItemProperty -Path "$progId\shell\open\command" -Name "(Default)" -Value "`"$appPath`" `"%1`""

# 2. Расширения файлов
$extensions = @(".mp3", ".flac", ".wav", ".m4a", ".aac", ".ogg", ".opus", ".wma", ".alac", ".aiff")
foreach ($ext in $extensions) {
    $k = "HKCU:\Software\Classes\$ext"
    New-Item -Path $k -Force | Out-Null
    Set-ItemProperty -Path $k -Name "(Default)" -Value "Pulse.AudioFile"
    New-Item -Path "$k\OpenWithProgids" -Force | Out-Null
    Set-ItemProperty -Path "$k\OpenWithProgids" -Name "Pulse.AudioFile" -Value ([byte[]]@())
}

# 3. Контекстное меню папок
$dirKey = "HKCU:\Software\Classes\Directory\shell\Pulse"
New-Item -Path "$dirKey\command" -Force | Out-Null
Set-ItemProperty -Path $dirKey -Name "(Default)" -Value "Воспроизвести в Pulse"
Set-ItemProperty -Path $dirKey -Name "Icon" -Value "`"$iconPath`""
Set-ItemProperty -Path "$dirKey\command" -Name "(Default)" -Value "`"$appPath`" `"%1`""

$dirBgKey = "HKCU:\Software\Classes\Directory\Background\shell\Pulse"
New-Item -Path "$dirBgKey\command" -Force | Out-Null
Set-ItemProperty -Path $dirBgKey -Name "(Default)" -Value "Воспроизвести папку в Pulse"
Set-ItemProperty -Path $dirBgKey -Name "Icon" -Value "`"$iconPath`""
Set-ItemProperty -Path "$dirBgKey\command" -Name "(Default)" -Value "`"$appPath`" `"%V`""

Write-Host "[УСПЕХ] Ассоциации файлов и меню Проводника зарегистрированы!" -ForegroundColor Green
Write-Host "Все аудиофайлы теперь открываются в Pulse." -ForegroundColor Gray
pause
