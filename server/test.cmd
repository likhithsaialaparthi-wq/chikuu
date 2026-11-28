@echo off
chcp 65001 >nul
cd /d "%~dp0"
if not exist node_modules (call npm.cmd install --no-audit --no-fund || exit /b 1)
node --test test/*.test.mjs
