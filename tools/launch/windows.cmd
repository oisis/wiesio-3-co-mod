@echo off
rem Double-click or cmd entry point for windows.ps1 (bypasses the default script execution policy).
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0windows.ps1" %*
if errorlevel 1 pause
