@echo off
setlocal
powershell.exe -NoProfile -STA -File "%~dp0menu-ferramentas.ps1"
exit /b %errorlevel%
