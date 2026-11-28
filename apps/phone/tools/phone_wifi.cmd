@echo off
rem Connect the phone over Wi-Fi debugging, link it to the laptop's Chikuu server
rem and TV app, then install the latest debug build.
rem Phone: Settings > Developer options > Wireless debugging (on).
setlocal
set ADB=C:\dev\android\platform-tools\adb.exe
set APK=%~dp0..\build\app\outputs\flutter-apk\app-debug.apk

echo.
echo On the phone open: Wireless debugging ^> Pair device with pairing code
set /p PAIR=Type the IP address and port shown there (like 192.168.68.50:41234):
if not "%PAIR%"=="" "%ADB%" pair %PAIR%

echo.
echo Now look at the main Wireless debugging screen (IP address and port, a different port).
set /p CONN=Type that IP address and port:
"%ADB%" connect %CONN% || goto :fail
"%ADB%" -s %CONN% wait-for-device

echo.
echo Linking the phone to the laptop server (8787) and TV app (47800)...
"%ADB%" -s %CONN% reverse tcp:8787 tcp:8787
"%ADB%" -s %CONN% reverse tcp:47800 tcp:47800

if exist "%APK%" (
  echo Installing Chikuu...
  "%ADB%" -s %CONN% install -r "%APK%" || goto :fail
  "%ADB%" -s %CONN% shell monkey -p in.nohumans.chikuu.chikuu_phone -c android.intent.category.LAUNCHER 1 >nul
)
echo.
echo Done. Chikuu is open on the phone.
exit /b 0

:fail
echo.
echo Something failed. Check the phone and laptop are on the same Wi-Fi, and Wireless debugging is on.
exit /b 1
