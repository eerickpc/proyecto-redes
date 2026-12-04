#!/usr/bin/env python3
"""
Backend de prueba para el proxy inverso.
Cada réplica responde con su identificador de instancia para saber
cuál está atendiendo la petición.

Rutas:
  /          Página HTML con el identificador de la instancia
  /api       Mismo contenido en JSON
  /cpu?n=N   Trabajo de CPU (N rondas de SHA-256) para pruebas de carga pesadas
  /stats     Datos + CPU y memoria del contenedor (para /panel; no cuenta como petición)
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
NODE = os.environ.get("NODE_NAME", "desconocido")  # Equipo físico (PC)
try:
    IP = socket.gethostbyname(INSTANCE_ID)
except OSError:
    IP = "?"


def nombre_contenedor():
    """Nombre que Docker le dio al contenedor (p. ej. nodo-backend-3).
    Se le pregunta al DNS interno de Docker (127.0.0.11) por la IP propia al revés (PTR)."""
    nombre = ".".join(reversed(IP.split("."))) + ".in-addr.arpa"
    qname = b"".join(bytes([len(p)]) + p.encode() for p in nombre.split(".")) + bytes(1)
    consulta = bytes.fromhex("123401000001000000000000") + qname + bytes.fromhex("000c0001")
    for _ in range(10):
        try:
            with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as s:
                s.settimeout(1)
                s.sendto(consulta, ("127.0.0.11", 53))
                r = s.recv(512)
            if r[7] == 0:                      # sin respuestas
                raise OSError
            i = 12 + len(qname) + 4            # salta la cabecera y la pregunta
            while r[i] and r[i] < 0xC0:        # salta el nombre de la respuesta
                i += 1 + r[i]
            i += (2 if r[i] else 1) + 10       # fin del nombre + tipo, clase, TTL, longitud
            partes = []
            while r[i]:
                if r[i] >= 0xC0:               # puntero de compresión: el nombre ya terminó
                    break
                partes.append(r[i + 1:i + 1 + r[i]].decode())
                i += 1 + r[i]
            return partes[0]                   # "nodo-backend-3" (sin ".nodo_default")
        except (OSError, IndexError):
            time.sleep(0.5)
    return INSTANCE_ID[:12]


CONTAINER = nombre_contenedor()                    # nodo-backend-3
# Réplica: "backend-3" (sin el prefijo del proyecto de compose)
SLOT = CONTAINER.split("-", 1)[1] if CONTAINER.count("-") >= 2 else CONTAINER
START = time.time()

_lock = threading.Lock()
_requests = 0


def _leer(ruta):
    try:
        with open(ruta) as f:
            return f.read()
    except OSError:
        return ""


def _cpu_usec():
    for linea in _leer("/sys/fs/cgroup/cpu.stat").splitlines():
        if linea.startswith("usage_usec"):
            return int(linea.split()[1])
    return 0


_cpu = 0.0


def _medir_cpu():
    """Calcula cuánto CPU usó el contenedor (100 % = un núcleo completo) en los últimos 3 s.
    Bajo carga este hilo compite con los que calculan hashes y a veces lee el reloj y el
    contador con retraso; promediar 3 s y no pasar del límite del contenedor evita picos falsos."""
    global _cpu
    muestras = [(time.monotonic(), _cpu_usec())]
    while True:
        time.sleep(1)
        uso = _cpu_usec()
        muestras.append((time.monotonic(), uso))
        muestras = muestras[-4:]                      # ventana de 3 s
        (t0, u0), (t1, u1) = muestras[0], muestras[-1]
        cpu = (u1 - u0) / 1e6 / (t1 - t0) * 100
        limite = _leer("/sys/fs/cgroup/cpu.max").split()
        if limite and limite[0] != "max":
            cpu = min(cpu, int(limite[0]) / int(limite[1]) * 100)
        _cpu = cpu


def recursos():
    """CPU (% de un núcleo) y memoria del contenedor, leídos de su cgroup."""
    cpu = _cpu
    limite = _leer("/sys/fs/cgroup/cpu.max").split()
    mem = _leer("/sys/fs/cgroup/memory.current").strip()
    mem_max = _leer("/sys/fs/cgroup/memory.max").strip()
    return {
        "cpu_pct": round(cpu, 1),
        "cpu_limite_pct": round(int(limite[0]) / int(limite[1]) * 100) if limite and limite[0] != "max" else None,
        "mem_mb": round(int(mem) / 2**20, 1) if mem.isdigit() else None,
        "mem_limite_mb": round(int(mem_max) / 2**20) if mem_max.isdigit() else None,
    }


def info():
    return {
        "instancia": INSTANCE_ID,
        "contenedor": CONTAINER,
        "replica": SLOT,
        "nodo": NODE,
        "ip": IP,
        "peticiones_atendidas": _requests,
        "uptime_s": round(time.time() - START, 1),
    }


HTML = """<!doctype html><html lang="es"><head><meta charset="utf-8">
<title>{replica} ({nodo})</title>
<style>
 body{{font-family:system-ui,sans-serif;background:#0f172a;color:#e2e8f0;
      display:grid;place-items:center;height:100vh;margin:0}}
 .card{{background:#1e293b;padding:2rem 3rem;border-radius:12px;
        border-top:6px solid hsl({hue},70%,55%)}}
 h1{{margin:0 0 1rem;color:hsl({hue},70%,65%)}} td{{padding:.25rem 1rem}}
 td:first-child{{color:#94a3b8}}
</style></head><body><div class="card">
<h1>{replica}</h1><table>
<tr><td>Contenedor</td><td><b>{contenedor}</b></td></tr>
<tr><td>ID del contenedor</td><td>{instancia}</td></tr>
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
        self.send_header("X-Container", CONTAINER)
        self.send_header("X-Node", NODE)
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        global _requests
        url = urlparse(self.path)
        if url.path == "/health":
            return self._send(200, "ok", "text/plain")
        if url.path == "/stats":
            return self._send(200, json.dumps(dict(info(), **recursos())), "application/json")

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
            hue = int(hashlib.md5((NODE + CONTAINER).encode()).hexdigest(), 16) % 360
            return self._send(200, HTML.format(hue=hue, **d), "text/html; charset=utf-8")

        self._send(404, "no encontrado", "text/plain")

    def log_message(self, *args):
        pass  # sin log por petición (afecta el rendimiento en pruebas de carga)


if __name__ == "__main__":
    print(f"Backend {CONTAINER} ({INSTANCE_ID}) en nodo {NODE}, puerto {PORT}", flush=True)
    # Por defecto solo acepta 5 conexiones en cola; con carga alta (ab -c 200)
    # rechaza el resto y Nginx responde 502. Se amplía la cola.
    threading.Thread(target=_medir_cpu, daemon=True).start()
    ThreadingHTTPServer.request_queue_size = 1024
    ThreadingHTTPServer.daemon_threads = True
    ThreadingHTTPServer(("0.0.0.0", PORT), Handler).serve_forever()
