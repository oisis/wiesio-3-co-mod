@echo off
rem Double-click or cmd entry point for install.ps1 (bypasses the default script execution policy).
rem Arguments pass through: install.cmd -DryRun, install.cmd -Uninstall, install.cmd -GameDir "D:\GOG\The Witcher 3".
rem Full path: never a powershell from the current folder. Sysnative: a 32-bit cmd still starts the 64-bit PowerShell,
rem which sees the 64-bit VC++ runtime the game uses.
setlocal
set "PS=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
if exist "%SystemRoot%\Sysnative\WindowsPowerShell\v1.0\powershell.exe" set "PS=%SystemRoot%\Sysnative\WindowsPowerShell\v1.0\powershell.exe"
"%PS%" -NoProfile -ExecutionPolicy Bypass -File "%~dp0install.ps1" %*
set "RC=%ERRORLEVEL%"
rem a double-click has no arguments: keep the window open to read the result
if "%~1"=="" pause
exit /b %RC%
