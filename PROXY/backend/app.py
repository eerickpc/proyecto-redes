#!/usr/bin/env python3
"""
Backend de prueba para el proxy inverso.
Cada réplica responde con su identificador de instancia para saber
cuál está atendiendo la petición.

Rutas:
  /          Página HTML con el identificador de la instancia
  /api       Mismo contenido en JSON
  /cpu?n=N   Trabajo de CPU (N rondas de SHA-256) para pruebas de carga pesadas
  /health    Healthcheck
"""
import hashlib
import json
import os
import socket
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse

PORT = int(os.environ.get("PORT", "5000"))
INSTANCE_ID = socket.gethostname()                 # ID del contenedor
NODE = os.environ.get("NODE_NAME", "desconocido")  # Equipo físico (nodo Swarm)
SLOT = os.environ.get("TASK_SLOT") or INSTANCE_ID[:12]  # Número de réplica (Swarm) o ID corto
try:
    IP = socket.gethostbyname(INSTANCE_ID)
except OSError:
    IP = "?"
START = time.time()

_lock = threading.Lock()
_requests = 0


def info():
    return {
        "instancia": INSTANCE_ID,
        "replica": SLOT,
        "nodo": NODE,
        "ip": IP,
        "peticiones_atendidas": _requests,
        "uptime_s": round(time.time() - START, 1),
    }


HTML = """<!doctype html><html lang="es"><head><meta charset="utf-8">
<title>Backend {replica}</title>
<style>
 body{{font-family:system-ui,sans-serif;background:#0f172a;color:#e2e8f0;
      display:grid;place-items:center;height:100vh;margin:0}}
 .card{{background:#1e293b;padding:2rem 3rem;border-radius:12px;
        border-top:6px solid hsl({hue},70%,55%)}}
 h1{{margin:0 0 1rem;color:hsl({hue},70%,65%)}} td{{padding:.25rem 1rem}}
 td:first-child{{color:#94a3b8}}
</style></head><body><div class="card">
<h1>Réplica #{replica}</h1><table>
<tr><td>Instancia (contenedor)</td><td><b>{instancia}</b></td></tr>
<tr><td>Nodo (equipo físico)</td><td><b>{nodo}</b></td></tr>
<tr><td>IP interna</td><td>{ip}</td></tr>
<tr><td>Peticiones atendidas</td><td>{peticiones_atendidas}</td></tr>
<tr><td>Uptime</td><td>{uptime_s} s</td></tr>
</table></div></body></html>"""


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"  # keep-alive con Nginx

    def _send(self, code, body, ctype):
        data = body.encode()
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(data)))
        self.send_header("X-Instance-Id", INSTANCE_ID)
        self.send_header("X-Node", NODE)
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        global _requests
        url = urlparse(self.path)
        if url.path == "/health":
            return self._send(200, "ok", "text/plain")

        with _lock:
            _requests += 1

        if url.path == "/api":
            return self._send(200, json.dumps(info()), "application/json")

        if url.path == "/cpu":
            n = int(parse_qs(url.query).get("n", ["100000"])[0])
            h = b"redes2"
            for _ in range(n):
                h = hashlib.sha256(h).digest()
            body = dict(info(), rondas=n, hash=h.hex()[:16])
            return self._send(200, json.dumps(body), "application/json")

        if url.path == "/":
            d = info()
            hue = int(hashlib.md5(INSTANCE_ID.encode()).hexdigest(), 16) % 360
            return self._send(200, HTML.format(hue=hue, **d), "text/html; charset=utf-8")

        self._send(404, "no encontrado", "text/plain")

    def log_message(self, *args):
        pass  # sin log por petición (afecta el rendimiento en pruebas de carga)


if __name__ == "__main__":
    print(f"Backend {INSTANCE_ID} (réplica {SLOT}) en nodo {NODE}, puerto {PORT}", flush=True)
    # Por defecto solo acepta 5 conexiones en cola; con carga alta (ab -c 200)
    # rechaza el resto y Nginx responde 502. Se amplía la cola.
    ThreadingHTTPServer.request_queue_size = 1024
    ThreadingHTTPServer.daemon_threads = True
    ThreadingHTTPServer(("0.0.0.0", PORT), Handler).serve_forever()
