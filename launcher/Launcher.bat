@echo off
rem Gravewake playtest launcher: updates to the latest playtest build, then starts it.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0Launcher.ps1" %*
if errorlevel 1 pause
