@echo off
rem Copies the shared word lists (chikuu\content) into both apps' assets.
rem Run from anywhere after the content changes, then rebuild the APKs.
set ROOT=%~dp0..
for %%A in (phone tv) do (
  if not exist "%ROOT%\apps\%%A\assets\content" mkdir "%ROOT%\apps\%%A\assets\content"
  copy /Y "%ROOT%\content\words.json" "%ROOT%\apps\%%A\assets\content\words.json" >nul
  copy /Y "%ROOT%\content\categories.json" "%ROOT%\apps\%%A\assets\content\categories.json" >nul
)
echo Copied words.json and categories.json into apps\phone and apps\tv.
