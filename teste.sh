#!/bin/bash

# ============================================================
# Configurações
# ============================================================
WATCH_DIR="${1:-.}"
API_BASE="https://documentacao.lwtecnologia.com.br/api/v2"
API_USER="c54f2508-608c-450b-ab95-4eab-3930848"
API_PASS="agidke-9e8838b848d6dd9257b22cb5966ecc6b7ef98fdc7f7724aabfe0644950ed40dc15931b0517413856234e9bb2bb2a280a81f403bda4ceeb48440affdaba197af429526f5b5e6d3758e3828ee7f4a51bc6dc2cad0cd0ead759dad44cfc0cf12e6c920f525c8d639b6599be854c74f8ef6828b700e81669b97b00ef2bb%d005d1309869f38c00cfd77716d49023"
IDENTIFICADOR_MAQUINA="MAQUINA_01"   # deixe "" para não enviar

# Impressora Zebra — conexão direta TCP
IMPRESSORA_IP="192.168.1.100"        # ← ajuste para o IP da sua Zebra
IMPRESSORA_PORTA=9100                # porta padrão Zebra

INTERVALO_WMI=1                      # segundos entre polls WMI
LOG_FILE="./impressora_monitor.log"  # deixe "" para desativar

# ============================================================
# Log
# ============================================================
log() {
  local nivel="$1"
  local msg="$2"
  local linha="[$(date '+%Y-%m-%d %H:%M:%S')] [$nivel] $msg"
  echo "$linha"
  if [[ -n "$LOG_FILE" ]]; then
    echo "$linha" >> "$LOG_FILE"
  fi
}

# ============================================================
# Valida placa (padrão antigo: ABC1234 | Mercosul: ABC1D23)
# ============================================================
is_placa() {
  local base="${1%.*}"
  base="${base^^}"
  [[ "$base" =~ ^[A-Z]{3}[0-9][A-Z0-9][0-9]{2}$ ]]
}

# ============================================================
# norm_texto — remove acentos e substitui não-ASCII por ?
# Replica a função norm() do zplTemplate.ts
# ============================================================
norm_texto() {
  local texto="$1"
  # tenta iconv (disponível no Git Bash/WSL)
  if command -v iconv &>/dev/null; then
    echo "$texto" | iconv -f utf-8 -t ascii//TRANSLIT 2>/dev/null | sed "s/'/?/g"
  else
    # fallback: troca manualmente os mais comuns
    echo "$texto" \
      | sed 's/[áàãâä]/a/g; s/[ÁÀÃÂÄ]/A/g' \
      | sed 's/[éèêë]/e/g; s/[ÉÈÊË]/E/g' \
      | sed 's/[íìîï]/i/g; s/[ÍÌÎÏ]/I/g' \
      | sed 's/[óòõôö]/o/g; s/[ÓÒÕÔÖ]/O/g' \
      | sed 's/[úùûü]/u/g; s/[ÚÙÛÜ]/U/g' \
      | sed 's/[ç]/c/g; s/[Ç]/C/g'
  fi
}

# ============================================================
# gerar_zpl — replica exata de gerarZplEtiquetaProcesso (zplTemplate.ts)
# ============================================================
gerar_zpl() {
  local empresa="$1"
  local placa="$2"
  local data="$3"
  local marcaModelo="$4"
  local cor="$5"
  local localLacre="$6"
  local chassi="$7"

  local n_empresa n_placa n_data n_marcaModelo n_cor n_localLacre n_chassi
  n_empresa=$(norm_texto "$empresa")
  n_placa=$(norm_texto "$placa")
  n_data=$(norm_texto "$data")
  n_marcaModelo=$(norm_texto "$marcaModelo")
  n_cor=$(norm_texto "$cor")
  n_localLacre=$(norm_texto "$localLacre")
  n_chassi=$(norm_texto "$chassi")

  local linhaMarcaCor="${n_marcaModelo} - ${n_cor}"
  local linhaPlacaData="Placa: ${n_placa} - Data: ${n_data}"

  printf '%s' \
    "^XA" \
    "^PW812" \
    "^LL711" \
    "^CI0" \
    "^MMT" \
    "^LH20,20" \
    "^FO20,15^A0N,38,32^FB732,1,0,C,0^FD${n_empresa}^FS" \
    "^FO20,62^A0N,30,26^FB732,1,0,C,0^FD${linhaPlacaData}^FS" \
    "^FO20,100^A0N,28,24^FB732,2,0,C,0^FD${linhaMarcaCor}^FS" \
    "^FO20,165^A0N,22,18^FB732,5,0,C,0^FDLocal Lacre: ${n_localLacre}^FS" \
    "^FO20,285^A0N,30,26^FB732,1,0,C,0^FD${n_chassi}^FS" \
    "^FO10,325^BY2,2,70^BCN,70,Y,N,N^FD${n_chassi}^FS" \
    "^FO20,415^A0N,26,22^FDQuadra: __________________   Rua __________________^FS" \
    "^FO255,450^BQN,2,6,M^FDMA,${n_chassi}^FS" \
    "^XZ"
}

# ============================================================
# enviar_zpl_impressora — envia ZPL direto à Zebra via TCP
# ============================================================
enviar_zpl_impressora() {
  local zpl="$1"
  if ! command -v nc &>/dev/null; then
    log "ERRO" "nc (netcat) não encontrado — não é possível enviar ZPL à impressora"
    return 1
  fi
  printf '%s' "$zpl" | nc -w 5 "$IMPRESSORA_IP" "$IMPRESSORA_PORTA"
  local status=$?
  if [[ $status -eq 0 ]]; then
    log "OK" "ZPL enviado → $IMPRESSORA_IP:$IMPRESSORA_PORTA"
  else
    log "ERRO" "Falha ao enviar ZPL para $IMPRESSORA_IP:$IMPRESSORA_PORTA (nc status=$status)"
  fi
  return $status
}

# ============================================================
# json_field — extrai campo de JSON sem jq (fallback)
# ============================================================
json_field() {
  local json="$1"
  local campo="$2"
  # tenta jq primeiro; senão usa grep/sed
  if command -v jq &>/dev/null; then
    echo "$json" | jq -r ".${campo} // empty"
  else
    echo "$json" | grep -oP "\"${campo}\"\\s*:\\s*\"\\K[^\"]*"
  fi
}

# ============================================================
# buscar_e_imprimir — busca dados da etiqueta na API e imprime
# ============================================================
buscar_e_imprimir() {
  local placa="${1^^}"

  log "INFO" "Buscando dados da etiqueta para placa: $placa"

  local http_status response_body
  http_status=$(curl -s \
    -o /tmp/etiqueta_dados.json \
    -w "%{http_code}" \
    -X GET "${API_BASE}/impressao-etiqueta/etiqueta-placa/${placa}" \
    -u "${API_USER}:${API_PASS}" \
    -H "Accept: application/json")

  response_body=$(cat /tmp/etiqueta_dados.json 2>/dev/null)

  if [[ ! "$http_status" =~ ^2 ]]; then
    log "ERRO" "API retornou HTTP $http_status ao buscar etiqueta da placa $placa | $response_body"
    return 1
  fi

  local empresa placa_api data marcaModelo cor localLacre chassi
  empresa=$(json_field "$response_body" "empresa")
  placa_api=$(json_field "$response_body" "placa")
  data=$(json_field "$response_body" "data")
  marcaModelo=$(json_field "$response_body" "marcaModelo")
  cor=$(json_field "$response_body" "cor")
  localLacre=$(json_field "$response_body" "localLacre")
  chassi=$(json_field "$response_body" "chassi")

  log "INFO" "Dados: empresa='$empresa' | placa='$placa_api' | chassi='$chassi' | localLacre='$localLacre'"

  local zpl
  zpl=$(gerar_zpl "$empresa" "$placa_api" "$data" "$marcaModelo" "$cor" "$localLacre" "$chassi")

  enviar_zpl_impressora "$zpl"
}

# ============================================================
# enviar_fila — notifica a API da fila (registro de impressão)
# ============================================================
enviar_fila() {
  local placa="${1^^}"
  local body

  if [[ -n "$IDENTIFICADOR_MAQUINA" ]]; then
    body=$(printf '{"placa":"%s","identificadorMaquina":"%s"}' "$placa" "$IDENTIFICADOR_MAQUINA")
  else
    body=$(printf '{"placa":"%s"}' "$placa")
  fi

  local http_status
  http_status=$(curl -s -o /tmp/fila_response.json -w "%{http_code}" \
    -X POST "${API_BASE}/impressao-etiqueta/fila" \
    -u "${API_USER}:${API_PASS}" \
    -H "Content-Type: application/json" \
    -d "$body")

  local response
  response=$(cat /tmp/fila_response.json 2>/dev/null)

  if [[ "$http_status" =~ ^2 ]]; then
    log "OK" "Fila registrada HTTP $http_status | $response"
  else
    log "ERRO" "Fila HTTP $http_status | $response"
  fi
}

# ============================================================
# processar_placa — orquestra: registra fila + imprime etiqueta
# ============================================================
processar_placa() {
  local placa="${1^^}"
  log "INFO" "Placa detectada: $placa"
  enviar_fila "$placa"
  if ! buscar_e_imprimir "$placa"; then
    log "AVISO" "Placa $placa registrada na fila mas NÃO foi impressa — verifique a impressora ou a API"
  fi
}

# ============================================================
# Monitora jobs de impressão via WMI (Win32_PrintJob)
# ============================================================
declare -A JOBS_VISTOS

verificar_jobs_wmi() {
  local raw
  raw=$(powershell.exe -NoProfile -Command "
    Get-WmiObject -Class Win32_PrintJob -ErrorAction SilentlyContinue |
      Select-Object JobId, Document, Name |
      ForEach-Object { Write-Output \"JOB=\$(\$_.JobId)|DOC=\$(\$_.Document)|NAME=\$(\$_.Name)\" }
  " 2>/dev/null | tr -d '\r')

  [[ -z "$raw" ]] && return

  while IFS= read -r linha; do
    [[ -z "$linha" ]] && continue

    local job_id doc
    job_id=$(echo "$linha" | grep -oP '(?<=JOB=)[^|]+')
    doc=$(echo "$linha"    | grep -oP '(?<=DOC=)[^|]+')

    [[ -z "$job_id" ]] && continue

    if [[ -z "${JOBS_VISTOS[$job_id]}" ]]; then
      JOBS_VISTOS["$job_id"]=1
      log "EVENTO" "Job detectado | JobId=$job_id | Doc='$doc'"

      local nome_base="${doc%.*}"
      if is_placa "$nome_base"; then
        processar_placa "$nome_base"
      else
        log "IGNORADO" "'$doc' não é uma placa válida (via WMI)."
      fi
    fi
  done <<< "$raw"
}

# ============================================================
# Polling de arquivos — fallback
# ============================================================
declare -A VISTOS

inicializar_arquivos() {
  while IFS= read -r -d '' f; do
    VISTOS["$f"]=1
  done < <(find "$WATCH_DIR" -maxdepth 1 -type f -print0)
  log "INFO" "Snapshot inicial: ${#VISTOS[@]} arquivo(s) existentes ignorados."
}

verificar_arquivos() {
  while IFS= read -r -d '' ARQUIVO; do
    if [[ -z "${VISTOS[$ARQUIVO]}" ]]; then
      VISTOS["$ARQUIVO"]=1
      NOME=$(basename "$ARQUIVO")
      NOME_BASE="${NOME%.*}"
      log "ARQUIVO" "Novo arquivo detectado: '$NOME'"
      if is_placa "$NOME_BASE"; then
        processar_placa "$NOME_BASE"
      else
        log "IGNORADO" "'$NOME' não é uma placa válida (via arquivo)."
      fi
    fi
  done < <(find "$WATCH_DIR" -maxdepth 1 -type f -print0)
}

# ============================================================
# Main
# ============================================================
log "INFO" "Iniciando monitor de impressão"
log "INFO" "Diretório monitorado : $(realpath "$WATCH_DIR")"
log "INFO" "Impressora Zebra     : $IMPRESSORA_IP:$IMPRESSORA_PORTA"
log "INFO" "Intervalo WMI        : ${INTERVALO_WMI}s"
[[ -n "$LOG_FILE" ]] && log "INFO" "Log em arquivo       : $LOG_FILE"

if command -v powershell.exe &>/dev/null; then
  log "INFO" "Modo: WMI (Win32_PrintJob) + polling de arquivos"
else
  log "AVISO" "powershell.exe não encontrado — apenas polling de arquivos"
fi

command -v jq &>/dev/null && log "INFO" "jq disponível — parse JSON via jq" \
  || log "AVISO" "jq não encontrado — usando fallback grep para parse JSON"

command -v nc &>/dev/null \
  || log "AVISO" "nc (netcat) não encontrado — instale para enviar ZPL à impressora"

inicializar_arquivos

while true; do
  if command -v powershell.exe &>/dev/null; then
    verificar_jobs_wmi
  fi
  verificar_arquivos
  sleep "$INTERVALO_WMI"
done
