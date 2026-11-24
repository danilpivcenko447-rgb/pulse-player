$bytes = [System.IO.File]::ReadAllBytes("C:\Users\даня\AppData\Local\Island\island.exe")
$strAscii = [System.Text.Encoding]::ASCII.GetString($bytes)
$dllMatches = [regex]::Matches($strAscii, "[a-zA-Z0-9_\-\.]+\.dll")
$dllMatches | ForEach-Object { $_.Value.ToLower() } | Select-Object -Unique
