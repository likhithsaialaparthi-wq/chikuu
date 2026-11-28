@echo off
chcp 65001 >nul
cd /d "%~dp0"
if not exist node_modules (echo Installing packages... & call npm.cmd install --no-audit --no-fund || exit /b 1)
if not exist .env (echo No .env yet. Run setup.cmd first. & exit /b 1)
node server.mjs
