@echo off
title Larp - GTA 6
cd /d "%~dp0"

rem ---- lance depuis l interieur du .zip ? --------------------------
echo "%~dp0" | find /i "\AppData\Local\Temp\" >nul && goto inzip
if not exist "%~dp0install.ps1" goto inzip
if not exist "%~dp0bin\larp.exe" goto inzip

rem ---- scripts mis a jour en attente ? -----------------------------
if exist "%~dp0.scripts-new" (
  echo   Installation des scripts mis a jour...
  xcopy "%~dp0.scripts-new\*" "%~dp0" /E /Y /Q >nul
  rmdir /S /Q "%~dp0.scripts-new"
)

rem ---- copie elevee : installe seulement, puis rend la main ----------
if /i "%~1"=="install-only" goto install

rem ---- deja installe et jeu toujours la ? on joue -------------------
if not exist "%~dp0play.cmd" goto first
if not exist "%~dp0game-dir.txt" goto first
set "GD="
for /f "usebackq delims=" %%i in ("%~dp0game-dir.txt") do if not defined GD set "GD=%%i"
if not defined GD goto first
if exist "%GD%\game_scarlett_master.exe" goto play
echo.
echo   Le dossier du jeu n est plus accessible :
echo   "%GD%"
echo   On refait l installation pour redonner le chemin.
echo.

:first
echo.
echo   Larp - premiere utilisation
echo.
echo   Une fenetre va te demander le dossier de GTA 6 : celui qui contient
echo   game_scarlett_master.exe et les fichiers .rpf. Si le jeu est encore
echo   en .rar ou en .iso, extrais-le avant.
echo.
echo   Windows va aussi demander les droits administrateur, une seule fois,
echo   pour le correctif du shader heap NVIDIA. Sans lui le jeu plante juste
echo   apres l ecran de chargement.
echo.
pause

net session >nul 2>&1
if %errorlevel% equ 0 goto install

powershell -NoProfile -Command "Start-Process -FilePath '%~f0' -ArgumentList 'install-only' -Verb RunAs -Wait" 2>nul
if not exist "%~dp0play.cmd" (
  echo.
  echo   Droits administrateur refuses : installation sans le correctif NVIDIA.
  echo.
  powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0install.ps1"
)
goto play

:install
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0install.ps1"
if /i "%~1"=="install-only" exit /b
goto play

:play
if not exist "%~dp0play.cmd" (
  echo.
  echo   Installation incomplete : il n y a rien a lancer.
  echo   Relance ce fichier pour reessayer.
  echo.
  pause
  exit /b 1
)
if exist "%~dp0update.ps1" powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0update.ps1" -Root "%~dp0."
call "%~dp0play.cmd"
exit /b %errorlevel%

:inzip
echo.
echo   Attention : ce fichier a ete lance depuis l interieur du .zip,
echo   ou depuis un dossier temporaire de Windows.
echo.
echo   Dans ce cas Windows ne sort qu une partie des fichiers, dans un
echo   dossier qui sera efface : rien ne peut s installer la.
echo.
echo   A faire :
echo     1. clic droit sur Larp-Partage.zip  -^>  "Extraire tout..."
echo     2. choisis un dossier normal, par exemple  C:\Larp
echo        (pas OneDrive, pas le Bureau, pas Program Files)
echo     3. ouvre C:\Larp et lance jouer.exe depuis la
echo.
pause
exit /b 1
