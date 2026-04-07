# ============================================================
# Captura rotas HTTP/HTTPS via ETW (sem instalar nada)
# Requer execucao como Administrador
# Funciona para apps que usam WinINet ou WinHTTP (.NET, C++, etc)
# ============================================================

$LOG_FILE  = Join-Path $PSScriptRoot "rotas_capturadas.log"
$ETL_FILE  = "$env:TEMP\http_etw_capture.etl"
$XML_FILE  = "$env:TEMP\http_etw_capture.xml"
$SESSAO    = "CapturadorHTTP"
$INTERVALO = 5   # segundos entre cada leitura do ETL

# ============================================================
# Verifica se esta rodando como Admin
# ============================================================
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
    [Security.Principal.WindowsBuiltInRole]::Administrator)

if (-not $isAdmin) {
    Write-Host ""
    Write-Host "  ERRO: Execute como Administrador." -ForegroundColor Red
    Write-Host "  Clique direito no .bat -> 'Executar como administrador'" -ForegroundColor Yellow
    Write-Host ""
    pause
    exit 1
}

# ============================================================
# Log
# ============================================================
function Log($nivel, $msg) {
    $linha = "[$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')] [$nivel] $msg"
    Write-Host $linha -ForegroundColor $(switch ($nivel) {
        "ROTA"  { "Cyan" }
        "ERRO"  { "Red" }
        "OK"    { "Green" }
        default { "Gray" }
    })
    Add-Content -Path $LOG_FILE -Value $linha -Encoding UTF8
}

# ============================================================
# Para sessao anterior se existir
# ============================================================
function Parar-Sessao {
    logman stop $SESSAO -ets 2>$null | Out-Null
    logman delete $SESSAO 2>$null | Out-Null
}

# ============================================================
# Inicia captura ETW (WinINet + WinHTTP)
# ============================================================
function Iniciar-Captura {
    Parar-Sessao

    # Providers que capturam URLs HTTP/HTTPS antes da criptografia
    $providers = @(
        "Microsoft-Windows-WinINet",           # IE, Edge Legacy, muitos apps Windows
        "Microsoft-Windows-WinHttp",           # WinHTTP (.NET HttpClient no Windows)
        "Microsoft-Windows-WebIO"              # WebIO (apps modernos)
    )

    $cmd = "logman create trace `"$SESSAO`" -ets -o `"$ETL_FILE`" -f bincirc -max 50"
    Invoke-Expression $cmd | Out-Null

    foreach ($p in $providers) {
        logman update trace $SESSAO -ets -p $p 0xffffffffffffffff 0xff 2>$null | Out-Null
    }

    Log "OK" "Captura ETW iniciada"
    Log "OK" "Providers: $($providers -join ', ')"
}

# ============================================================
# Le e parseia o ETL atual
# ============================================================
$rotasVistas = @{}

function Ler-Rotas {
    # Para brevemente, converte, reinicia
    logman stop $SESSAO -ets 2>$null | Out-Null
    Start-Sleep -Milliseconds 300

    if (-not (Test-Path $ETL_FILE)) {
        Iniciar-Captura
        return
    }

    # Converte ETL para XML usando tracerpt (built-in Windows)
    tracerpt $ETL_FILE -o $XML_FILE -of XML -y 2>$null | Out-Null

    Iniciar-Captura   # reinicia captura imediatamente

    if (-not (Test-Path $XML_FILE)) { return }

    # Le o XML e extrai URLs
    try {
        [xml]$xml = Get-Content $XML_FILE -Encoding UTF8 -ErrorAction Stop
    } catch {
        return
    }

    $eventos = $xml.Events.Event
    if (-not $eventos) { return }

    foreach ($evento in $eventos) {
        $dados = $evento.EventData.Data
        if (-not $dados) { continue }

        # Junta todos os campos do evento em uma string para buscar URL
        $texto = ($dados | ForEach-Object { if ($_ -is [string]) { $_ } else { $_.'#text' } }) -join " "

        # Extrai URLs HTTP/HTTPS
        $matches = [regex]::Matches($texto, 'https?://[^\s"''<>\x00-\x1F]+')
        foreach ($m in $matches) {
            $url = $m.Value.TrimEnd(')', ']', ',', ';', '.')
            if ($rotasVistas.ContainsKey($url)) { continue }
            $rotasVistas[$url] = $true

            # Separa host, rota e query
            try {
                $uri      = [System.Uri]$url
                $metodo   = "?"    # ETW nao sempre expoe o metodo
                $host     = $uri.Host
                $rota     = $uri.AbsolutePath
                $query    = $uri.Query

                $saida = "$metodo $($uri.Scheme.ToUpper()) $host$rota"
                if ($query.Length -gt 1) { $saida += $query }

                Log "ROTA" $saida

                if ($query.Length -gt 1) {
                    $query.TrimStart('?').Split('&') | ForEach-Object {
                        $par = $_.Split('=', 2)
                        $k   = [System.Uri]::UnescapeDataString($par[0])
                        $v   = if ($par.Count -gt 1) { [System.Uri]::UnescapeDataString($par[1]) } else { "" }
                        Write-Host "    $k = $v" -ForegroundColor DarkCyan
                        Add-Content -Path $LOG_FILE -Value "    $k = $v" -Encoding UTF8
                    }
                }
            } catch {
                Log "ROTA" $url
            }
        }
    }
}

# ============================================================
# Cleanup ao sair (Ctrl+C)
# ============================================================
$null = Register-EngineEvent -SourceIdentifier PowerShell.Exiting -Action {
    logman stop $SESSAO -ets 2>$null | Out-Null
    logman delete $SESSAO 2>$null | Out-Null
}

# ============================================================
# Main
# ============================================================
Write-Host ""
Write-Host "=================================================" -ForegroundColor DarkGray
Write-Host "  Monitor de Rotas HTTP/HTTPS (ETW - sem instalar)" -ForegroundColor Cyan
Write-Host "  Log: $LOG_FILE" -ForegroundColor DarkGray
Write-Host "  Ctrl+C para parar" -ForegroundColor DarkGray
Write-Host "=================================================" -ForegroundColor DarkGray
Write-Host ""

Iniciar-Captura

while ($true) {
    Start-Sleep -Seconds $INTERVALO
    Ler-Rotas
}
