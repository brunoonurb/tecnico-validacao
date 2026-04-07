@echo off
title Monitor Requisicoes HTTP
powershell.exe -ExecutionPolicy Bypass -File "%~dp0monitorar_http.ps1"
pause
