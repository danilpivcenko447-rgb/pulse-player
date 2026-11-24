# Скрипт удаления файловых ассоциаций и контекстного меню Pulse
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

Write-Host "Удаление ассоциаций Pulse..." -ForegroundColor Cyan

# 1. ProgID
$progId = "HKCU:\Software\Classes\Pulse.AudioFile"
if (Test-Path $progId) {
    Remove-Item -Path $progId -Recurse -Force -ErrorAction SilentlyContinue
}

# 2. Расширения файлов
$extensions = @(".mp3", ".flac", ".wav", ".m4a", ".aac", ".ogg", ".opus", ".wma", ".alac", ".aiff")
foreach ($ext in $extensions) {
    $k = "HKCU:\Software\Classes\$ext"
    if (Test-Path "$k\OpenWithProgids") {
        Remove-ItemProperty -Path "$k\OpenWithProgids" -Name "Pulse.AudioFile" -ErrorAction SilentlyContinue
    }
    $cur = (Get-ItemProperty -Path $k -Name "(Default)" -ErrorAction SilentlyContinue)."(Default)"
    if ($cur -eq "Pulse.AudioFile") {
        Remove-ItemProperty -Path $k -Name "(Default)" -ErrorAction SilentlyContinue
    }
}

# 3. Контекстное меню
$dirKey = "HKCU:\Software\Classes\Directory\shell\Pulse"
if (Test-Path $dirKey) {
    Remove-Item -Path $dirKey -Recurse -Force -ErrorAction SilentlyContinue
}
$dirBgKey = "HKCU:\Software\Classes\Directory\Background\shell\Pulse"
if (Test-Path $dirBgKey) {
    Remove-Item -Path $dirBgKey -Recurse -Force -ErrorAction SilentlyContinue
}

Write-Host "[УСПЕХ] Ассоциации файлов Pulse удалены." -ForegroundColor Green
pause
