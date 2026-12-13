@echo off
title AI Vision Glasses Backend Server
rem Run from the folder this script is in (the repository root), wherever it was cloned
cd /d "%~dp0"

echo =====================================================================
echo   AI Vision Glasses - Starting FastAPI Backend Server
echo =====================================================================
echo.

rem Virtual environment: .venv (README) or venv
set "PY="
if exist ".venv\Scripts\python.exe" set "PY=.venv\Scripts\python.exe"
if not defined PY if exist "venv\Scripts\python.exe" set "PY=venv\Scripts\python.exe"
if not defined PY (
    echo [ERROR] No virtual environment found ^(.venv\ or venv\^). See README: Python Backend Setup. > backend_startup.log
    echo [ERROR] No virtual environment found ^(.venv\ or venv\^). See README: Python Backend Setup.
    pause
    exit /b 1
)

echo Starting %PY% audio_input_pipeline\main.py at %date% %time%...
echo Starting %PY% audio_input_pipeline\main.py at %date% %time%... > backend_startup.log

powershell -ExecutionPolicy Bypass -Command "& { & '%PY%' audio_input_pipeline\main.py 2>&1 | Tee-Object -FilePath backend_startup.log }"

echo.
echo Server stopped.
pause
