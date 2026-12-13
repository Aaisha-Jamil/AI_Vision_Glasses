@echo off
rem Run from the folder this script is in (the repository root), wherever it was cloned
cd /d "%~dp0"
set REPORT=status_report.txt

echo =================================================== > %REPORT%
echo   AI Vision Glasses - System Diagnostic Report     >> %REPORT%
echo   Time: %date% %time%                              >> %REPORT%
echo =================================================== >> %REPORT%
echo. >> %REPORT%

echo [1] Checking Local IPv4 Address... >> %REPORT%
ipconfig | findstr /i "IPv4" >> %REPORT%
echo. >> %REPORT%

echo [2] Checking if Port 8000 is Listening... >> %REPORT%
netstat -ano | findstr :8000 >> %REPORT%
if errorlevel 1 (
    echo Result: NOTHING is listening on port 8000! >> %REPORT%
) else (
    echo Result: Port 8000 has an active listener! >> %REPORT%
)
echo. >> %REPORT%

echo [3] Checking Python Virtual Environment... >> %REPORT%
set "PY="
if exist ".venv\Scripts\python.exe" set "PY=.venv\Scripts\python.exe"
if not defined PY if exist "venv\Scripts\python.exe" set "PY=venv\Scripts\python.exe"
if defined PY (
    echo Python found: %PY% >> %REPORT%
    "%PY%" -V >> %REPORT% 2>&1
) else (
    echo Python NOT FOUND in .venv\ or venv\ >> %REPORT%
)
echo. >> %REPORT%

echo [4] Checking if Server Responds on Port 8000 (/health)... >> %REPORT%
curl -s -m 3 -w "\nHTTP Status: %%{http_code}\n" http://localhost:8000/health >> %REPORT% 2>&1
echo. >> %REPORT%

echo =================================================== >> %REPORT%
echo Diagnostic complete. >> %REPORT%
type %REPORT%
pause
