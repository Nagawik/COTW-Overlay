@echo off
rem Stops the overlay (both scripts).
powershell -NoProfile -Command "Get-CimInstance Win32_Process -Filter \"Name='powershell.exe'\" | Where-Object { $_.ProcessId -ne $PID -and ($_.CommandLine -like '*potentiel.ps1*' -or $_.CommandLine -like '*suivi.ps1*') } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force }"
