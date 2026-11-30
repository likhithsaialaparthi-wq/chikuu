@echo off
rem Builds the Chikuu phone app for release: one smaller APK per phone CPU type
rem (arm64 for most phones, armeabi-v7a for older ones), then copies both to
rem your Downloads folder with today's date in the name.
rem
rem Live talk (optional): set BACKEND_URL (https only) and APP_KEY in this
rem window first, e.g.  set BACKEND_URL=https://chikuu.nohumans.in
rem They are passed through to the build; never write them into this file.
setlocal
cd /d "%~dp0.."
where flutter >nul 2>&1 || set "PATH=C:\flutter\bin;%PATH%"

set "DEFINES=--dart-define=LIBRARY_URL=https://chikuu.nohumans.in/library/"
if defined BACKEND_URL set DEFINES=%DEFINES% "--dart-define=BACKEND_URL=%BACKEND_URL%"
if defined APP_KEY set DEFINES=%DEFINES% "--dart-define=APP_KEY=%APP_KEY%"
if defined BACKEND_URL if not defined APP_KEY echo Note: APP_KEY is not set, so live talk will be off in this build.

call flutter build apk --release --split-per-abi %DEFINES%
if errorlevel 1 goto :fail

for /f %%d in ('powershell -NoProfile -Command "Get-Date -Format yyyy-MM-dd"') do set STAMP=%%d
set OUT=build\app\outputs\flutter-apk
set DL=%USERPROFILE%\Downloads
copy /y "%OUT%\app-arm64-v8a-release.apk" "%DL%\chikuu-%STAMP%-arm64.apk" >nul || goto :fail
copy /y "%OUT%\app-armeabi-v7a-release.apk" "%DL%\chikuu-%STAMP%-armeabi-v7a.apk" >nul || goto :fail
echo.
echo Done. In your Downloads folder:
echo   chikuu-%STAMP%-arm64.apk        (most phones)
echo   chikuu-%STAMP%-armeabi-v7a.apk  (older phones)
exit /b 0

:fail
echo.
echo The build failed: see the messages above.
exit /b 1
