@echo off
rem One click: starts the Chikuu server in its own window and opens the Lab page.
rem To stop the server, close the "Chikuu server" window.
cd /d "%~dp0server"
start "Chikuu server" cmd /k start.cmd
timeout /t 4 /nobreak >nul
start "" http://localhost:8787/lab
