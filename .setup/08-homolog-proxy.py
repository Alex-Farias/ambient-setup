#!/usr/bin/env python3
# =============================================================================
# 08-homolog-proxy.py  —  proxy da homologação para o claude-box (só um caminho)
# =============================================================================
#   Roda DENTRO do container, FORA do ai-jail (iniciado pelo 03 quando
#   CLAUDE_BOX_HOMOLOG_URL está definida). Escuta só em 127.0.0.1:PORTA; o jail
#   recebe essa porta por --forward-port e NÃO ganha acesso à rede local.
#
#   Uso: python3 -I 08-homolog-proxy.py http://192.168.0.12/desenv/ 8088
#   O agente acessa http://127.0.0.1:8088/desenv/...
#
#   Regras:
#     - só passa caminho igual ao prefixo (/desenv) ou abaixo dele (/desenv/...);
#       o resto recebe 403. "..", barra invertida e codificações (%2e%2e, %252e)
#       são decodificadas antes da checagem e recusadas.
#     - só métodos HTTP comuns (sem CONNECT).
#     - Location e links absolutos em respostas de texto são reescritos para o
#       endereço do proxy, para a navegação continuar passando por ele.
#     - cada requisição vira uma linha no log (stderr -> /tmp/homolog-proxy.log).
#
#   LOGIN AUTOMÁTICO (usuário e senha em 2 linhas no stdin; o 03 entrega assim):
#     - o proxy faz POST em <prefixo>/login.csp (username, password) e guarda a
#       sessão (cookies) AQUI, fora do jail: o agente não recebe Set-Cookie nem
#       vê a senha; os cookies que o agente mandar são ignorados.
#     - sucesso = resposta com location.href e sem formLogin.
#     - página com formLogin (sessão expirada/logout) -> refaz o login e repete
#       a requisição uma vez.
#     - se o sistema pedir para derrubar outra sessão (disconnectSession), o
#       proxy NÃO força: responde 409. Para forçar, HOMOLOG_FORCE=1.
#     - o agente não pode chamar login.csp diretamente (403).
#
#   LOGOUT AO SAIR: com login automático, ao receber SIGTERM/SIGINT (o 03 envia
#   quando o Claude fecha) o proxy encerra a sessão no sistema, para a próxima
#   abertura não tomar 409. O "Sair" do sistema é um hyperevent do Caché:
#   POST <prefixo>-origem /%25CSP.Broker.cls com o token tirado da página.
#   O proxy lê a página inicial logada, acha o token do evento de sair/logout
#   (a função logout() da página) e faz esse POST (resultado no log). Se não achar, só registra no log.
#   Só biblioteca padrão do Python.
import http.client, http.server, os, posixpath, re, signal, sys, threading, time
from urllib.parse import urlsplit, unquote, urlencode

HOP = {"connection", "keep-alive", "proxy-connection", "proxy-authenticate",
       "proxy-authorization", "te", "trailer", "trailers", "transfer-encoding", "upgrade"}
METHODS = ("GET", "HEAD", "POST", "PUT", "PATCH", "DELETE", "OPTIONS")
TEXTUAL = ("text/", "application/json", "application/javascript", "application/xml",
           "application/xhtml", "application/x-javascript")

def log(msg):
    sys.stderr.write("%s %s\n" % (time.strftime("%H:%M:%S"), msg)); sys.stderr.flush()

def main():
    if len(sys.argv) != 3:
        sys.exit("uso: 08-homolog-proxy.py URL_BASE PORTA  (ex.: http://192.168.0.12/desenv/ 8088)")
    base, port = sys.argv[1], int(sys.argv[2])
    u = urlsplit(base)
    if u.scheme not in ("http", "https") or not u.hostname or u.query or u.fragment:
        sys.exit("URL inválida: use http(s)://HOST[:PORTA]/caminho/")
    prefix = "/" + u.path.strip("/")
    if prefix == "/":
        sys.exit("o caminho não pode ser a raiz do site (ex.: /desenv/)")
    up_origin = f"{u.scheme}://{u.netloc}"
    me_origin = f"http://127.0.0.1:{port}"
    # Credencial: 2 linhas no stdin (usuário, senha), como o 03 entrega; assim ela
    # não fica no ambiente do processo. Sem stdin, tenta as variáveis.
    user = pwd = ""
    if not sys.stdin.isatty():
        lines = sys.stdin.read().split("\n")
        if len(lines) >= 2: user, pwd = lines[0].rstrip("\r"), lines[1].rstrip("\r")
    user = user or os.environ.pop("HOMOLOG_USER", "")
    pwd = pwd or os.environ.pop("HOMOLOG_PASS", "")
    force = os.environ.pop("HOMOLOG_FORCE", "") == "1"
    auth = bool(user and pwd)
    login_path = prefix + "/login.csp"
    jar, lock = {}, threading.Lock()
    state = {"logged": False}

    def allowed(raw_path):
        p = raw_path
        for _ in range(4):                      # decodifica até estabilizar
            q = unquote(p)
            if q == p: break
            p = q
        else:
            return False
        if "\\" in p or "\x00" in p or ".." in p.split("/"):
            return False
        n = posixpath.normpath(p)
        return n == prefix or n.startswith(prefix + "/")

    def rewrite(b):
        b = b.replace(up_origin.encode(), me_origin.encode())
        return b.replace(("//" + u.netloc).encode(), ("//127.0.0.1:%d" % port).encode())

    def store_cookies(headers):
        for k, v in headers:
            if k.lower() != "set-cookie": continue
            nv = v.split(";", 1)[0]
            if "=" not in nv: continue
            name, val = nv.split("=", 1)
            low = v.lower()
            if val == "" or "max-age=0" in low or "expires=thu, 01 jan 1970" in low:
                jar.pop(name.strip(), None)
            else:
                jar[name.strip()] = val

    def upstream(method, path, body=None, headers=None):
        h = dict(headers or {})
        h["Host"] = u.netloc
        h["Accept-Encoding"] = "identity"
        if auth and jar:
            h["Cookie"] = "; ".join(f"{k}={v}" for k, v in jar.items())
        if body is not None: h["Content-Length"] = str(len(body))
        C = http.client.HTTPSConnection if u.scheme == "https" else http.client.HTTPConnection
        c = C(u.hostname, u.port, timeout=60)
        c.request(method, path, body=body, headers=h)
        r = c.getresponse(); data = r.read(); hs = r.getheaders(); c.close()
        if auth: store_cookies(hs)
        return r.status, r.reason, hs, data

    def do_login():
        """Devolve (ok, código, mensagem). Chamar com lock."""
        jar.clear(); state["logged"] = False
        upstream("GET", prefix + "/")
        form = {"username": user, "password": pwd}
        if force: form["disconnectSession"] = "1"
        st, _, _, data = upstream("POST", login_path, urlencode(form).encode(),
                                  {"Content-Type": "application/x-www-form-urlencoded; charset=UTF-8",
                                   "X-Requested-With": "XMLHttpRequest"})
        if b"disconnectSession" in data and not force:
            log("login: o sistema pediu para derrubar outra sessão deste usuário; NÃO forçado")
            return False, 409, ("claude-box homolog: este usuário já tem sessão ativa em outro lugar "
                                "(ex.: seu navegador). Saia dela, ou abra o claude-box com HOMOLOG_FORCE=1 "
                                "para derrubá-la.")
        if b"location.href" in data and b"formLogin" not in data:
            state["logged"] = True; log("login: ok"); return True, 200, ""
        log(f"login: falhou (HTTP {st}, {len(data)} bytes)")
        return False, 401, "claude-box homolog: o login automático falhou (usuário/senha do .env?)."

    def do_logout():
        """Encerra a sessão no sistema (hyperevent do Caché). Chamar com lock."""
        if not (auth and state["logged"]): return
        try:
            _, _, _, data = upstream("GET", prefix + "/")
            page = data.decode("utf-8", "replace")
            # o token vem de "function logout(){cspHttpServerMethod('TOKEN');}" (o "Sair")
            m = re.search(r"""function\s+(?:logout|logoff|sair)\s*\([^)]*\)\s*\{\s*cspHttpServerMethod\(\s*['"]([^'"]+)['"]""",
                          page, re.I)
            tok = m.group(1) if m else None
            if not tok:
                log("logout: não achei o token do evento de sair na página; sessão pode ficar ativa"); return
            chd = re.search(r"""CSPCHD['"]?\s*[:=]\s*['"]([^'"]+)['"]""", page)
            form = {"WARGC": "0", "WEVENT": tok, "WLRC": "0", "CSPSHARE": "1"}
            if chd: form["CSPCHD"] = chd.group(1)
            st, _, _, out = upstream("POST", "/" + prefix.strip("/") + "/%25CSP.Broker.cls",
                                     urlencode(form).encode(),
                                     {"Content-Type": "application/x-www-form-urlencoded; charset=UTF-8"})
            state["logged"] = False
            log(f"logout: HTTP {st}, {len(out)} bytes")
        except Exception as e:
            log(f"logout: falhou: {e}")

    def on_exit(signum, frame):
        if lock.acquire(timeout=10):
            try: do_logout()
            finally: lock.release()
        else:
            log("logout: requisição em andamento; abandonei")
        os._exit(0)

    def needs_login(ctype, data):
        return auth and ctype.startswith("text/html") and b'id="formLogin"' in data

    class H(http.server.BaseHTTPRequestHandler):
        protocol_version = "HTTP/1.1"
        def log_message(self, fmt, *a): log(fmt % a)
        def deny(self, code, msg):
            body = (msg + "\n").encode()
            self.send_response(code)
            self.send_header("Content-Type", "text/plain; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self.send_header("Connection", "close")
            self.end_headers()
            self.close_connection = True
            if self.command != "HEAD": self.wfile.write(body)
        def handle_any(self):
            path = urlsplit(self.path).path if self.path.startswith(("http://", "https://")) else self.path.split("?", 1)[0]
            query = self.path.split("?", 1)[1] if "?" in self.path else ""
            if self.command not in METHODS:
                return self.deny(405, "claude-box homolog: método não permitido")
            if not path.startswith("/") or not allowed(path):
                return self.deny(403, f"claude-box homolog: só {prefix}/ é permitido")
            if auth and posixpath.normpath(unquote(path)) == login_path:
                return self.deny(403, "claude-box homolog: o login é feito pelo proxy; login.csp é bloqueado")
            n = int(self.headers.get("Content-Length") or 0)
            body = self.rfile.read(n) if n else None
            hdrs = {}
            for k, v in self.headers.items():
                kl = k.lower()
                if kl in HOP or kl in ("host", "accept-encoding", "content-length"): continue
                if auth and kl == "cookie": continue
                if kl in ("origin", "referer"): v = v.replace(me_origin, up_origin)
                hdrs[k] = v
            target = path + ("?" + query if query else "")
            try:
                with lock:
                    if auth and not state["logged"]:
                        ok, code, msg = do_login()
                        if not ok: return self.deny(code, msg)
                    st, reason, hs, data = upstream(self.command, target, body, hdrs)
                    ctype = dict((k.lower(), v) for k, v in hs).get("content-type", "")
                    if needs_login(ctype, data):
                        log("sessão expirada: refazendo o login")
                        ok, code, msg = do_login()
                        if not ok: return self.deny(code, msg)
                        st, reason, hs, data = upstream(self.command, target, body, hdrs)
                        ctype = dict((k.lower(), v) for k, v in hs).get("content-type", "")
            except Exception as e:
                return self.deny(502, f"claude-box homolog: falha ao falar com {up_origin}: {e}")
            if ctype.startswith(TEXTUAL): data = rewrite(data)
            self.send_response(st, reason)
            for k, v in hs:
                kl = k.lower()
                if kl in HOP or kl == "content-length": continue
                if kl == "set-cookie":
                    if auth: continue                   # a sessão fica no proxy
                    v = "; ".join(x for x in v.split(";") if not x.strip().lower().startswith("domain="))
                if kl == "location": v = v.replace(up_origin, me_origin)
                self.send_header(k, v)
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            if self.command != "HEAD": self.wfile.write(data)
        do_GET = do_HEAD = do_POST = do_PUT = do_PATCH = do_DELETE = do_OPTIONS = handle_any
        def do_CONNECT(self): self.deny(405, "claude-box homolog: CONNECT não permitido")

    srv = http.server.ThreadingHTTPServer(("127.0.0.1", port), H)
    srv.daemon_threads = True
    signal.signal(signal.SIGTERM, on_exit); signal.signal(signal.SIGINT, on_exit)
    log(f"homolog-proxy: {me_origin}{prefix}/ -> {up_origin}{prefix}/"
        + (" (login automático ativo)" if auth else " (sem login automático)"))
    srv.serve_forever()

if __name__ == "__main__":
    main()
