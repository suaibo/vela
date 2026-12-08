@echo off
chcp 65001 >nul
title Vela - Always-On English Companion
echo ========================================================
echo   Vela · Always-On English Companion (Desktop Preview)
echo ========================================================
echo.
if not exist "%~dp0build\web\index.html" (
  echo [!] build\web not found. Building Flutter Web first...
  pushd "%~dp0"
  call flutter build web
  popd
)

echo [*] Starting local Vela server at http://127.0.0.1:8765 ...
start "" /B python -m http.server 8765 --directory "%~dp0build\web" --bind 127.0.0.1
timeout /t 1 /nobreak >nul

set "CHROME=%ProgramFiles%\Google\Chrome\Application\chrome.exe"
if exist "%CHROME%" (
  echo [*] Opening Vela in standalone desktop app window...
  start "" "%CHROME%" --app="http://127.0.0.1:8765" --window-size=1280,840
) else (
  echo [*] Opening Vela in your default browser...
  start "" "http://127.0.0.1:8765"
)
echo.
echo [OK] Vela is running! Close this terminal when you finish.
echo.
pause
