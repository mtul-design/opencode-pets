@echo off
chcp 65001 >nul
set OPENCODE_PETS_HIDE_CONSOLE=1
start "" powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0settings.ps1"
