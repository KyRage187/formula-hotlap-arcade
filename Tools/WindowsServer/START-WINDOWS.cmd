@echo off
setlocal
cd /d "%~dp0"
set "HOTLAP_MODE="
if exist "build\MaxTrainer.exe" set "HOTLAP_MODE=--prebuilt"
where.exe py.exe >nul 2>nul
if errorlevel 1 (
    python.exe windows-check.py %HOTLAP_MODE% %*
) else (
    py.exe -3 windows-check.py %HOTLAP_MODE% %*
)
set "HOTLAP_EXIT=%ERRORLEVEL%"
if not "%HOTLAP_EXIT%"=="0" echo Test fehlgeschlagen. Bitte Ausgabe oder test-result.txt weitergeben.
pause
exit /b %HOTLAP_EXIT%
