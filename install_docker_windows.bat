@echo off
rem Install Docker Desktop on Windows (per-user mode, no admin rights needed).
rem Runs install_docker_windows.ps1 even if PowerShell scripts are blocked by default.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0install_docker_windows.ps1"
