@echo off
chcp 65001 >nul
python "%~dp0make_3d.py" "%~dp0..\art\surya\3d" "%USERPROFILE%\Downloads\chikuu-3d\model" %*
