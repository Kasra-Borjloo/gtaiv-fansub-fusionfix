@echo off
where pwsh.exe > nul 2> nul
if errorlevel 1 (
    echo Install PowerShell 7 from https://github.com/PowerShell/PowerShell/releases
    pause
    exit /b 1
)
pwsh.exe -NoProfile -STA -File "%~dp0Installer.ps1"
if errorlevel 1 pause
