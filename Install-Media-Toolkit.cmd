@echo off
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Install.ps1" %*
set "MT_EXIT=%ERRORLEVEL%"
pause
exit /b %MT_EXIT%
