@echo off
chcp 65001 >nul
cd /d "%~dp0"
if not exist node_modules (echo Installing packages... & call npm.cmd install --no-audit --no-fund || exit /b 1)
if "%~1"=="" (node toolsoice_loop.mjs --chat) else (node toolsoice_loop.mjs %*)
