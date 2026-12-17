@echo off
chcp 65001 >nul
cd /d "%~dp0"
echo ============================================
echo  AutoCall WPS Add-in - Debug Launcher
echo  Requires: Node.js (https://nodejs.org)
echo  First run will download wpsjs, keep online.
echo  Keep this window OPEN while using WPS.
echo ============================================
echo.
call npx --yes wpsjs@2.2.3 debug
echo.
echo (Debug server stopped)
pause
