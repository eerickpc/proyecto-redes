# Proxy inverso con balanceo de carga

Nginx funciona como proxy inverso: recibe todas las peticiones y las reparte por turnos
(round-robin) entre varias réplicas de un backend. Las réplicas se escalan con un comando
(2 → 10 → 3), se monitorean con **Portainer** y se someten a tráfico pesado con
**Apache Benchmark (ab)**.

## Archivos

| Archivo | Qué es |
|---|---|
| `docker-compose.yml` | Versión de **una PC**: Nginx + 2 backends + Portainer |
| [`dos-pcs/`](dos-pcs/) | Versión de **dos PCs físicas** (ver su [README](dos-pcs/README.md)) |
| [`nginx/nginx.conf`](nginx/) | Configuración del proxy inverso; detecta solo las réplicas nuevas o eliminadas |
| [`backend/app.py`](backend/) | Backend en Python; cada respuesta dice qué contenedor y qué PC la atendió |
| [`scripts/distribucion.sh`](scripts/) | Hace N peticiones y cuenta cuántas atendió cada réplica |
| [`panel/index.html`](panel/) | Panel en vivo (`/panel/`): backends por PC, peticiones/s, CPU y memoria de cada uno |

Cada carpeta tiene su propio `README.md` con el detalle de sus archivos.

### Rutas del backend

| Ruta | Respuesta |
|---|---|
| `/` | Página con la réplica que respondió (cada una con su color) |
| `/api` | Lo mismo en JSON: instancia, nodo, IP, peticiones atendidas |
| `/stats` | JSON con los datos + CPU y memoria del contenedor (lo usa el panel; no cuenta como petición) |
| `/cpu?n=50000` | Calcula 50 000 hashes SHA-256 antes de responder (carga pesada de CPU) |
| `/health` | Responde `ok` |

## Una PC

En WSL, dentro de `PROXY`, con Docker Desktop abierto:

```bash
docker compose up -d                                   # Nginx + 2 backends + Portainer
docker compose up -d --scale backend=10                # escalar a 10
ab -n 5000 -c 200 -k -s 60 "http://localhost:8081/cpu?n=50000"
bash scripts/distribucion.sh localhost:8081 1000
docker stats --no-stream
docker compose down
```

- App: `http://localhost:8081` (al recargar cambia la réplica que responde)
- Panel en vivo: `http://localhost:8081/panel/` (dejarlo abierto mientras corre `ab`)
- Portainer: `https://localhost:9443` (con **https**)
- `ab` se instala con `sudo apt install -y apache2-utils`

## Dos PCs

Ver **[dos-pcs/README.md](dos-pcs/README.md)**.
