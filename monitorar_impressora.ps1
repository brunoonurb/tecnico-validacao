# ============================================================
# Configurações
# ============================================================
param([string]$WatchDir = ".")

$API_BASE             = "https://documentacao.lwtecnologia.com.br/api/v2"
$API_USER             = "c54f2508-608c-450b-ab95-4eab-3930848"
$API_PASS             = "agidke-9e8838b848d6dd9257b22cb5966ecc6b7ef98fdc7f7724aabfe0644950ed40dc15931b0517413856234e9bb2bb2a280a81f403bda4ceeb48440affdaba197af429526f5b5e6d3758e3828ee7f4a51bc6dc2cad0cd0ead759dad44cfc0cf12e6c920f525c8d639b6599be854c74f8ef6828b700e81669b97b00ef2bb%d005d1309869f38c00cfd77716d49023"
$IDENTIFICADOR_MAQUINA = "MAQUINA_01"   # deixe "" para não enviar

$IMPRESSORA_IP        = "192.168.1.100"
$IMPRESSORA_PORTA     = 9100

$INTERVALO_SEGUNDOS   = 1
$LOG_FILE             = Join-Path $PSScriptRoot "impressora_monitor.log"

# ============================================================
# Log
# ============================================================
function Log($nivel, $msg) {
    $linha = "[$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')] [$nivel] $msg"
    Write-Host $linha
    if ($LOG_FILE) { Add-Content -Path $LOG_FILE -Value $linha -Encoding UTF8 }
}

# ============================================================
# Valida placa (padrão antigo: ABC1234 | Mercosul: ABC1D23)
# ============================================================
function Is-Placa($nome) {
    $base = [System.IO.Path]::GetFileNameWithoutExtension($nome).ToUpper()
    return $base -match '^[A-Z]{3}[0-9][A-Z0-9][0-9]{2}$'
}

# ============================================================
# Normaliza texto — remove acentos
# ============================================================
function Norm-Texto($texto) {
    $normalized = $texto.Normalize([System.Text.NormalizationForm]::FormD)
    $sb = New-Object System.Text.StringBuilder
    foreach ($c in $normalized.ToCharArray()) {
        if ([System.Globalization.CharUnicodeInfo]::GetUnicodeCategory($c) -ne `
            [System.Globalization.UnicodeCategory]::NonSpacingMark) {
            [void]$sb.Append($c)
        }
    }
    return $sb.ToString().Normalize([System.Text.NormalizationForm]::FormC)
}

# ============================================================
# Gerar ZPL
# ============================================================
function Gerar-ZPL($empresa, $placa, $data, $marcaModelo, $cor, $localLacre, $chassi) {
    $e  = Norm-Texto $empresa
    $p  = Norm-Texto $placa
    $d  = Norm-Texto $data
    $mm = Norm-Texto $marcaModelo
    $c  = Norm-Texto $cor
    $ll = Norm-Texto $localLacre
    $ch = Norm-Texto $chassi

    $linhaMarcaCor  = "$mm - $c"
    $linhaPlacaData = "Placa: $p - Data: $d"

    return (
        "^XA" +
        "^PW812" +
        "^LL711" +
        "^CI0" +
        "^MMT" +
        "^LH20,20" +
        "^FO20,15^A0N,38,32^FB732,1,0,C,0^FD${e}^FS" +
        "^FO20,62^A0N,30,26^FB732,1,0,C,0^FD${linhaPlacaData}^FS" +
        "^FO20,100^A0N,28,24^FB732,2,0,C,0^FD${linhaMarcaCor}^FS" +
        "^FO20,165^A0N,22,18^FB732,5,0,C,0^FDLocal Lacre: ${ll}^FS" +
        "^FO20,285^A0N,30,26^FB732,1,0,C,0^FD${ch}^FS" +
        "^FO10,325^BY2,2,70^BCN,70,Y,N,N^FD${ch}^FS" +
        "^FO20,415^A0N,26,22^FDQuadra: __________________   Rua __________________^FS" +
        "^FO255,450^BQN,2,6,M^FDMA,${ch}^FS" +
        "^XZ"
    )
}

# ============================================================
# Enviar ZPL via TCP
# ============================================================
function Enviar-ZPL($zpl) {
    try {
        $tcp    = New-Object System.Net.Sockets.TcpClient($IMPRESSORA_IP, $IMPRESSORA_PORTA)
        $stream = $tcp.GetStream()
        $bytes  = [System.Text.Encoding]::ASCII.GetBytes($zpl)
        $stream.Write($bytes, 0, $bytes.Length)
        $stream.Flush()
        $stream.Close()
        $tcp.Close()
        Log "OK" "ZPL enviado → ${IMPRESSORA_IP}:${IMPRESSORA_PORTA}"
        return $true
    } catch {
        Log "ERRO" "Falha ao enviar ZPL para ${IMPRESSORA_IP}:${IMPRESSORA_PORTA} — $_"
        return $false
    }
}

# ============================================================
# Buscar dados na API e imprimir
# ============================================================
function Buscar-E-Imprimir($placa) {
    Log "INFO" "Buscando dados da etiqueta para placa: $placa"

    $credencial = [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes("${API_USER}:${API_PASS}"))
    $headers    = @{ Authorization = "Basic $credencial"; Accept = "application/json" }

    try {
        $resp = Invoke-RestMethod -Method GET `
            -Uri "${API_BASE}/impressao-etiqueta/etiqueta-placa/${placa}" `
            -Headers $headers -ErrorAction Stop
    } catch {
        Log "ERRO" "API retornou erro ao buscar placa $placa — $_"
        return $false
    }

    Log "INFO" "Dados: empresa='$($resp.empresa)' | placa='$($resp.placa)' | chassi='$($resp.chassi)'"

    $zpl = Gerar-ZPL $resp.empresa $resp.placa $resp.data $resp.marcaModelo $resp.cor $resp.localLacre $resp.chassi
    return Enviar-ZPL $zpl
}

# ============================================================
# Registrar na fila da API
# ============================================================
function Enviar-Fila($placa) {
    $credencial = [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes("${API_USER}:${API_PASS}"))
    $headers    = @{ Authorization = "Basic $credencial"; "Content-Type" = "application/json" }

    $body = if ($IDENTIFICADOR_MAQUINA) {
        "{`"placa`":`"$placa`",`"identificadorMaquina`":`"$IDENTIFICADOR_MAQUINA`"}"
    } else {
        "{`"placa`":`"$placa`"}"
    }

    try {
        $resp = Invoke-RestMethod -Method POST `
            -Uri "${API_BASE}/impressao-etiqueta/fila" `
            -Headers $headers -Body $body -ErrorAction Stop
        Log "OK" "Fila registrada | $resp"
    } catch {
        Log "ERRO" "Fila — $_"
    }
}

# ============================================================
# Processar placa
# ============================================================
function Processar-Placa($placa) {
    $placa = $placa.ToUpper()
    Log "INFO" "Placa detectada: $placa"
    Enviar-Fila $placa
    if (-not (Buscar-E-Imprimir $placa)) {
        Log "AVISO" "Placa $placa registrada na fila mas NÃO foi impressa — verifique a impressora ou a API"
    }
}

# ============================================================
# Monitorar jobs WMI
# ============================================================
$jobsVistos = @{}

function Verificar-Jobs-WMI {
    $jobs = Get-WmiObject -Class Win32_PrintJob -ErrorAction SilentlyContinue
    if (-not $jobs) { return }

    foreach ($job in $jobs) {
        $id  = $job.JobId
        $doc = $job.Document

        if (-not $jobsVistos.ContainsKey($id)) {
            $jobsVistos[$id] = $true
            Log "EVENTO" "Job detectado | JobId=$id | Doc='$doc'"

            $nomeBase = [System.IO.Path]::GetFileNameWithoutExtension($doc)
            if (Is-Placa $nomeBase) {
                Processar-Placa $nomeBase
            } else {
                Log "IGNORADO" "'$doc' não é uma placa válida (via WMI)."
            }
        }
    }
}

# ============================================================
# Monitorar arquivos (fallback)
# ============================================================
$arquivosVistos = @{}

function Inicializar-Arquivos {
    Get-ChildItem -Path $WatchDir -File | ForEach-Object { $arquivosVistos[$_.FullName] = $true }
    Log "INFO" "Snapshot inicial: $($arquivosVistos.Count) arquivo(s) existentes ignorados."
}

function Verificar-Arquivos {
    Get-ChildItem -Path $WatchDir -File | ForEach-Object {
        if (-not $arquivosVistos.ContainsKey($_.FullName)) {
            $arquivosVistos[$_.FullName] = $true
            Log "ARQUIVO" "Novo arquivo detectado: '$($_.Name)'"
            if (Is-Placa $_.BaseName) {
                Processar-Placa $_.BaseName
            } else {
                Log "IGNORADO" "'$($_.Name)' não é uma placa válida (via arquivo)."
            }
        }
    }
}

# ============================================================
# Main
# ============================================================
Log "INFO" "Iniciando monitor de impressão"
Log "INFO" "Diretório monitorado : $(Resolve-Path $WatchDir)"
Log "INFO" "Impressora Zebra     : ${IMPRESSORA_IP}:${IMPRESSORA_PORTA}"
Log "INFO" "Intervalo            : ${INTERVALO_SEGUNDOS}s"
if ($LOG_FILE) { Log "INFO" "Log em arquivo       : $LOG_FILE" }

Inicializar-Arquivos

while ($true) {
    Verificar-Jobs-WMI
    Verificar-Arquivos
    Start-Sleep -Seconds $INTERVALO_SEGUNDOS
}
