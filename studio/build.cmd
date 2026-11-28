@echo off
rem Chikuu content studio: keys + checks, tests, voice lines, pack manifests, review checklist.
rem For real audio, first run chikuu\server\start.cmd (with SARVAM_API_KEY in server\.env) in another window.
cd /d "%~dp0.."
set PYTHONIOENCODING=utf-8
python studio\keys_and_collisions.py --quiet || goto :fail
python -m unittest discover -s studio || goto :fail
python studio\tts_build.py || goto :fail
python studio\build_pack.py || goto :fail
python studio\review_checklist.py || goto :fail
echo Content build OK.
exit /b 0
:fail
echo Content build FAILED (see above).
exit /b 1
