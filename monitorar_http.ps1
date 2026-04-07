# ============================================================
# Configurações
# ============================================================
$INTERVALO_SEGUNDOS = 1
$LOG_FILE           = Join-Path $PSScriptRoot "http_monitor.log"
$PORTAS_HTTP        = @(80, 443, 8080, 8443)   # portas monitoradas

# ============================================================
# Log
# ============================================================
function Log($nivel, $msg) {
    $linha = "[$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')] [$nivel] $msg"
    Write-Host $linha
    if ($LOG_FILE) { Add-Content -Path $LOG_FILE -Value $linha -Encoding UTF8 }
}

# ============================================================
# Resolve IP para hostname (melhor legibilidade)
# ============================================================
function Resolve-Host($ip) {
    try {
        return [System.Net.Dns]::GetHostEntry($ip).HostName
    } catch {
        return $ip
    }
}

# ============================================================
# Retorna todas as conexões HTTP de saída ativas
# ============================================================
function Get-ConexoesHttp {
    Get-NetTCPConnection -State Established -ErrorAction SilentlyContinue |
        Where-Object { $PORTAS_HTTP -contains $_.RemotePort }
}

# ============================================================
# Main
# ============================================================
Log "INFO" "Iniciando monitor de requisições HTTP"
Log "INFO" "Portas monitoradas : $($PORTAS_HTTP -join ', ')"
Log "INFO" "Intervalo          : ${INTERVALO_SEGUNDOS}s"
if ($LOG_FILE) { Log "INFO" "Log em arquivo     : $LOG_FILE" }
Write-Host ""

$conexoesVistas = @{}

while ($true) {
    $conexoes = Get-ConexoesHttp

    foreach ($conn in $conexoes) {
        # chave única por conexão
        $chave = "$($conn.LocalAddress):$($conn.LocalPort)->$($conn.RemoteAddress):$($conn.RemotePort)"

        if (-not $conexoesVistas.ContainsKey($chave)) {
            $conexoesVistas[$chave] = $true

            # descobre o processo dono da conexão
            $processo = Get-Process -Id $conn.OwningProcess -ErrorAction SilentlyContinue
            $nomeProcesso = if ($processo) { $processo.Name } else { "PID $($conn.OwningProcess)" }

            # resolve hostname
            $host_remoto = Resolve-Host $conn.RemoteAddress

            $protocolo = if ($conn.RemotePort -eq 443 -or $conn.RemotePort -eq 8443) { "HTTPS" } else { "HTTP" }

            Log "HTTP" "$protocolo | Processo: $nomeProcesso (PID $($conn.OwningProcess)) | Destino: $host_remoto ($($conn.RemoteAddress)):$($conn.RemotePort)"
        }
    }

    # limpa conexões que já encerraram (evita crescer indefinidamente)
    if ($conexoesVistas.Count -gt 5000) {
        $chavesAtivas = $conexoes | ForEach-Object {
            "$($_.LocalAddress):$($_.LocalPort)->$($_.RemoteAddress):$($_.RemotePort)"
        }
        $paraRemover = $conexoesVistas.Keys | Where-Object { $chavesAtivas -notcontains $_ }
        $paraRemover | ForEach-Object { $conexoesVistas.Remove($_) }
    }

    Start-Sleep -Seconds $INTERVALO_SEGUNDOS
}
