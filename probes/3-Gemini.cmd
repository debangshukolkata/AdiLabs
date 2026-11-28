@echo off
rem AdiLabs probe: double-click, wait until it says "Press any key", then take a photo of the window.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0gemini.ps1" %*
echo.
pause
