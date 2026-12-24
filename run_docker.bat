@echo off
rem One-click run on Windows: builds the Docker image and runs all 7 steps.
rem Results go to the out\ folder next to this file. Docker Desktop must be running.
cd /d "%~dp0"
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0run_docker.ps1" %*
echo.
pause
