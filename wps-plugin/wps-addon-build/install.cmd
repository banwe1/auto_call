@echo off
chcp 65001 >nul
echo ============================================
echo  AutoCall WPS Add-in - Installer
echo  No Node.js required. Just double-click.
echo ============================================
echo.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0install.ps1"
echo.
pause
