@echo off
setlocal
rem Rebuild native Windows PowerShell module paths, including when called from pwsh.
set "PSModulePath="
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -STA -File "%~dp0menu-ferramentas.ps1"
exit /b %errorlevel%
