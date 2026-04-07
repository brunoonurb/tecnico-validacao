"""
Proxy HTTPS/HTTP completo usando mitmproxy
Captura: metodo, URL completa, query params, headers, body, response
"""

from mitmproxy import http, ctx
import urllib.parse
import datetime
import json
import os

LOG_FILE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "rotas_capturadas.log")

# Hosts para ignorar (reduz ruido)
IGNORAR = {
    "clients2.google.com", "update.googleapis.com",
    "safebrowsing.googleapis.com", "ocsp.pki.goog",
    "ctldl.windowsupdate.com", "settings-win.data.microsoft.com",
}

RESET  = "\033[0m"
CYAN   = "\033[96m"
YELLOW = "\033[93m"
GREEN  = "\033[92m"
BLUE   = "\033[94m"
GRAY   = "\033[90m"
RED    = "\033[91m"
PURPLE = "\033[95m"

def cor_metodo(metodo):
    return {
        "GET":    GREEN,
        "POST":   CYAN,
        "PUT":    YELLOW,
        "DELETE": RED,
        "PATCH":  PURPLE,
    }.get(metodo, RESET)

def salvar(linha):
    with open(LOG_FILE, "a", encoding="utf-8") as f:
        f.write(linha + "\n")

def fmt_json(texto):
    try:
        obj = json.loads(texto)
        return json.dumps(obj, indent=2, ensure_ascii=False)
    except Exception:
        return texto

class Capturador:

    def request(self, flow: http.HTTPFlow):
        req    = flow.request
        host   = req.pretty_host
        metodo = req.method

        if host in IGNORAR:
            return

        url    = req.pretty_url
        parsed = urllib.parse.urlparse(url)
        path   = parsed.path
        query  = parsed.query
        ts     = datetime.datetime.now().strftime("%Y-%m-%d %H:%M:%S")

        cor = cor_metodo(metodo)

        # ── Linha principal ─────────────────────────────────
        separador = "=" * 60
        principal = f"[{ts}] {metodo} {url}"
        print(f"\n{GRAY}{separador}{RESET}")
        print(f"{cor}{principal}{RESET}")
        salvar("")
        salvar(separador)
        salvar(principal)

        # ── Query params ────────────────────────────────────
        if query:
            print(f"{BLUE}  -- Query Params --{RESET}")
            salvar("  -- Query Params --")
            for k, vs in urllib.parse.parse_qs(query, keep_blank_values=True).items():
                for v in vs:
                    linha = f"    {urllib.parse.unquote(k)} = {urllib.parse.unquote(v)}"
                    print(f"{BLUE}{linha}{RESET}")
                    salvar(linha)

        # ── Headers relevantes ──────────────────────────────
        headers_relevantes = ["content-type", "authorization", "x-api-key",
                               "x-auth-token", "accept", "origin", "referer"]
        hdrs = {k.lower(): v for k, v in req.headers.items()}
        filtrados = {k: v for k, v in hdrs.items() if k in headers_relevantes}
        if filtrados:
            print(f"{GRAY}  -- Headers --{RESET}")
            salvar("  -- Headers --")
            for k, v in filtrados.items():
                linha = f"    {k}: {v}"
                print(f"{GRAY}{linha}{RESET}")
                salvar(linha)

        # ── Body ────────────────────────────────────────────
        if req.content:
            try:
                body_str = req.content.decode("utf-8", errors="replace").strip()
                if body_str:
                    formatado = fmt_json(body_str)
                    print(f"{YELLOW}  -- Body --{RESET}")
                    salvar("  -- Body --")
                    for linha in formatado[:2000].splitlines():
                        print(f"{YELLOW}    {linha}{RESET}")
                        salvar(f"    {linha}")
                    if len(formatado) > 2000:
                        print(f"{YELLOW}    ... [truncado]{RESET}")
                        salvar("    ... [truncado]")
            except Exception:
                pass

    def response(self, flow: http.HTTPFlow):
        host = flow.request.pretty_host
        if host in IGNORAR:
            return

        resp   = flow.response
        status = resp.status_code
        cor    = GREEN if 200 <= status < 300 else (YELLOW if status < 500 else RED)

        linha = f"  << Response: {status} {resp.reason}"
        print(f"{cor}{linha}{RESET}")
        salvar(linha)

        # Mostra body da resposta se for JSON e pequeno
        ct = resp.headers.get("content-type", "")
        if "json" in ct and resp.content:
            try:
                body_str = resp.content.decode("utf-8", errors="replace").strip()
                if body_str and len(body_str) < 3000:
                    formatado = fmt_json(body_str)
                    salvar("  -- Response Body --")
                    for linha in formatado.splitlines():
                        salvar(f"    {linha}")
            except Exception:
                pass

addons = [Capturador()]
