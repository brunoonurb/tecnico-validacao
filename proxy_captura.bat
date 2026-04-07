@echo off
title Proxy Capturador HTTP/HTTPS
color 0B

echo.
echo =================================================
echo   Proxy Capturador HTTP/HTTPS - mitmproxy
echo =================================================
echo.

:: ── 1. Verifica Python ───────────────────────────────────────
python --version >nul 2>&1
if %errorLevel% neq 0 (
    echo [ERRO] Python nao encontrado.
    echo.
    echo  Siga as instrucoes em SETUP_PYTHON.md para instalar.
    echo.
    pause
    exit /b 1
)
echo [OK] Python encontrado

:: ── 2. Verifica / instala mitmproxy ─────────────────────────
python -c "import mitmproxy" >nul 2>&1
if %errorLevel% neq 0 (
    echo [INFO] Instalando mitmproxy...
    pip install mitmproxy --quiet
    if %errorLevel% neq 0 (
        echo [ERRO] Falha ao instalar mitmproxy.
        echo  Tente manualmente: pip install mitmproxy
        pause
        exit /b 1
    )
    echo [OK] mitmproxy instalado
) else (
    echo [OK] mitmproxy ja instalado
)

:: ── 3. Gera certificado (primeira execucao) ──────────────────
set CERT=%USERPROFILE%\.mitmproxy\mitmproxy-ca-cert.cer
if not exist "%CERT%" (
    echo [INFO] Gerando certificado SSL pela primeira vez...
    start /b mitmdump --listen-port 8888 >nul 2>&1
    timeout /t 3 /nobreak >nul
    taskkill /f /im mitmdump.exe >nul 2>&1
    taskkill /f /im python.exe  >nul 2>&1
)

:: ── 4. Instala certificado no Windows (requer admin) ─────────
certutil -store Root | findstr /C:"mitmproxy" >nul 2>&1
if %errorLevel% neq 0 (
    if exist "%CERT%" (
        echo [INFO] Instalando certificado SSL no Windows...
        certutil -addstore -f "ROOT" "%CERT%" >nul 2>&1
        if %errorLevel% equ 0 (
            echo [OK] Certificado instalado - HTTPS sera descriptografado
        ) else (
            echo [AVISO] Execute como Administrador para instalar o certificado SSL
            echo         Sem ele, HTTPS nao sera capturado
        )
    )
) else (
    echo [OK] Certificado SSL ja instalado
)

:: ── 5. Configura proxy do Windows ────────────────────────────
echo [INFO] Configurando proxy do sistema...
powershell -Command "$r='HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings'; Set-ItemProperty $r -Name ProxyEnable -Value 1; Set-ItemProperty $r -Name ProxyServer -Value '127.0.0.1:8888'"
powershell -Command "Add-Type -TypeDefinition 'using System.Runtime.InteropServices; public class W { [DllImport(\"wininet.dll\")] public static extern bool InternetSetOption(int h,int o,int b,int l); }'; [W]::InternetSetOption(0,37,0,0); [W]::InternetSetOption(0,39,0,0)"
echo [OK] Proxy configurado: 127.0.0.1:8888

echo.
echo  Use o app normalmente - as rotas aparecem aqui.
echo  Log salvo em: rotas_capturadas.log
echo  Ctrl+C para parar e restaurar o proxy.
echo.
echo =================================================
echo.

:: ── 6. Roda o proxy ──────────────────────────────────────────
mitmdump --listen-port 8888 --set ssl_insecure=true -s "%~dp0proxy_captura.py"

:: ── 7. Restaura proxy ao sair ────────────────────────────────
echo.
echo [INFO] Restaurando proxy do sistema...
powershell -Command "$r='HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings'; Set-ItemProperty $r -Name ProxyEnable -Value 0"
powershell -Command "Add-Type -TypeDefinition 'using System.Runtime.InteropServices; public class W2 { [DllImport(\"wininet.dll\")] public static extern bool InternetSetOption(int h,int o,int b,int l); }'; [W2]::InternetSetOption(0,37,0,0); [W2]::InternetSetOption(0,39,0,0)"
echo [OK] Proxy restaurado

pause
