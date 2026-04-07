@echo off
title Monitor de Rotas HTTP/HTTPS
:: Reinicia como Administrador automaticamente se necessario
net session >nul 2>&1
if %errorLevel% neq 0 (
    powershell -Command "Start-Process '%~f0' -Verb RunAs"
    exit /b
)
powershell.exe -ExecutionPolicy Bypass -File "%~dp0monitorar_rotas.ps1"
pause
