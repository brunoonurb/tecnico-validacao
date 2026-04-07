# Setup Python do Zero — Proxy Capturador HTTP/HTTPS

## O que você vai precisar

| Ferramenta | Para que serve |
|---|---|
| Python 3.x | Linguagem para rodar o script |
| pip | Gerenciador de pacotes do Python (já vem com Python) |
| mitmproxy | Proxy que intercepta e descriptografa HTTPS |

---

## Passo 1 — Instalar Python

1. Acesse: **https://www.python.org/downloads/**
2. Clique em **"Download Python 3.x.x"** (versão mais recente)
3. Execute o instalador
4. **IMPORTANTE:** marque a opção **"Add Python to PATH"** antes de instalar

   ```
   [x] Add Python 3.x to PATH   ← marque esta opção
   ```

5. Clique em **"Install Now"**
6. Aguarde finalizar e feche o instalador

### Verificar instalação

Abra o **CMD** e digite:
```
python --version
```
Deve aparecer algo como: `Python 3.12.0`

---

## Passo 2 — Instalar mitmproxy

Abra o **CMD** e execute:
```
python -m pip install mitmproxy
```

Aguarde o download e instalação (pode demorar 1-2 minutos).

### Verificar instalação
```
mitmdump --version
```
Deve aparecer algo como: `Mitmproxy: 10.x.x`

---

## Passo 3 — Rodar o proxy

Basta dar **dois cliques** no arquivo:
```
proxy_captura.bat
```

O script automaticamente:
- Configura o proxy do Windows
- Gera e instala o certificado SSL (primeira vez)
- Começa a capturar todas as requisições

---

## Passo 4 — Instalar o certificado SSL (primeira vez)

Para capturar HTTPS, o Windows precisa confiar no certificado do mitmproxy.
O `proxy_captura.bat` faz isso automaticamente, mas **precisa ser executado como Administrador** na primeira vez.

### Como executar como Administrador:
1. Clique com o **botão direito** em `proxy_captura.bat`
2. Selecione **"Executar como administrador"**
3. Clique em **"Sim"** na janela do UAC

Depois da primeira vez, pode executar normalmente (sem admin).

---

## Exemplo de saída

```
============================================================
[2026-04-07 10:23:01] POST https://api.sistema.com.br/api/veiculo/visualizar
  -- Query Params --
    id = 1234
    tipo = leve
  -- Headers --
    content-type: application/json
    authorization: Bearer eyJhbGci...
  -- Body --
    {
      "placa": "ABC1234",
      "chassi": "9BWZZZ377VT004251"
    }
  << Response: 200 OK
```

---

## Parar o proxy

Pressione **Ctrl+C** na janela do proxy.

O script restaura as configurações de proxy do Windows automaticamente.

---

## Problemas comuns

### "python não é reconhecido"
Python não foi adicionado ao PATH. Reinstale marcando **"Add Python to PATH"**.

### "pip não é reconhecido"
Use sempre `python -m pip` no lugar de `pip`:
```
python -m pip install mitmproxy
```

### HTTPS não aparece / erro de certificado no app
Execute o `proxy_captura.bat` como **Administrador** para instalar o certificado.

### App não passa pelo proxy
Alguns apps ignoram o proxy do sistema. Nesses casos, configure o proxy diretamente nas configurações do app:
- **Host:** `127.0.0.1`
- **Porta:** `8888`

### Porta 8888 ocupada
Edite o `proxy_captura.bat` e substitua `8888` por outra porta (ex: `8889`).

---

## Desinstalar

Para remover o certificado do mitmproxy do Windows:

1. Abra o **CMD como Administrador**
2. Execute:
```
certutil -delstore "ROOT" mitmproxy
```
