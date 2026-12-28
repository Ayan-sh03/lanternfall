@echo off
rem Runs Lanternfall's parallel local test suite and signs off the current commit on GitHub.
setlocal
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0ci\local-ci.ps1" -Signoff %*
exit /b %ERRORLEVEL%
