@echo off
title Larp - mise a jour
cd /d "%~dp0"
echo.
echo   Mise a jour forcee du moteur et des scripts.
echo   Si le moteur change, les pipelines seront recompiles une fois.
echo.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0update.ps1" -Root "%~dp0." -Force
echo.
pause
