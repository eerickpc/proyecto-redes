# Proxy inverso – Una sola máquina (Docker Compose)

Versión para **probar todo en una computadora**: Nginx reparte las peticiones entre
varias réplicas del backend, Portainer muestra los contenedores y su consumo, y
Apache Benchmark (ab) genera tráfico pesado.

> Para la demo con las réplicas repartidas en dos equipos físicos ver
> [README-varias-maquinas.md](README-varias-maquinas.md).

## 1. Diagrama

```text
        Navegador / ab
              │  HTTP :8081
              ▼
     ┌──────────────────┐
     │  Nginx (proxy)   │  round-robin
     └────────┬─────────┘
     ┌────────┼────────┬──── ... ──┐
     ▼        ▼        ▼           ▼
 backend 1 backend 2 backend 3  backend N     (0.85 CPU c/u)

 Portainer :9443 ──► /var/run/docker.sock  (ve todos los contenedores)
```

## 2. Inventario

| Servicio | Imagen | Puerto | Función |
|---|---|---|---|
| Nginx | `nginx:1.28-alpine` | 8081 → 80 | Proxy inverso / balanceador |
| Backend | `python:3.12-alpine` | 5000 (interno) | Aplicación replicada |
| Portainer CE | `portainer/portainer-ce:lts` | 9443 (HTTPS) | Monitoreo gráfico |
| Apache Benchmark | `apache2-utils` 2.3 | — | Pruebas de carga |

| Equipo | IP | Sistema |
|---|---|---|
| ______ | 192.168.1.__ | Windows + WSL (Ubuntu) + Docker |

## 3. Archivos que se usan

### [docker-compose.yml](docker-compose.yml)

Define los tres servicios y se levanta con un solo comando.

| Servicio | Qué hace |
|---|---|
| `nginx` | Publica el puerto **8081** y monta `nginx/nginx.conf` como su configuración. Es la única puerta de entrada; los backends no se exponen al exterior. |
| `backend` | Usa la imagen oficial de Python y monta `backend/app.py`. `deploy.replicas: 2` inicia con 2 instancias. `deploy.resources.limits` limita cada una a **0.85 CPU** y **256 MB**, para que se note el beneficio de escalar. No tiene `container_name` porque al escalar cada réplica necesita un nombre distinto. |
| `portainer` | Monta `/var/run/docker.sock` para leer el estado de Docker y publica la interfaz en **9443** (HTTPS). Guarda su configuración en el volumen `portainer_data`. |

### [nginx/nginx.conf](nginx/nginx.conf)

Configuración del proxy inverso.

| Directiva | Para qué |
|---|---|
| `resolver 127.0.0.11 valid=5s` | Usa el DNS interno de Docker y vuelve a consultarlo cada 5 s. Así detecta las réplicas nuevas o eliminadas al escalar, sin reiniciar Nginx. |
| `upstream backend { server backend:5000 resolve; }` | El nombre `backend` devuelve la IP de **cada** réplica; Nginx reparte entre todas por turnos (round-robin). `zone` es necesaria para usar `resolve`. |
| `keepalive 64` | Reutiliza conexiones con los backends (más rendimiento). |
| `proxy_pass http://backend` | Envía cada petición al grupo de backends. |
| `proxy_set_header X-Real-IP / X-Forwarded-For` | Pasa la IP real del cliente al backend. |
| `proxy_next_upstream error timeout http_502 http_503` | Si una réplica falla (por ejemplo, al reducir de 10 a 3), reintenta en otra. |
| `add_header X-Upstream $upstream_addr` | Encabezado de respuesta con la IP de la réplica que atendió. |
| `log_format balanceo` | Log que muestra a qué réplica se envió cada petición (`docker compose logs nginx`). |
| `location = /nginx_status` | Estadísticas de Nginx: conexiones activas y peticiones totales. |

### [backend/app.py](backend/app.py)

Aplicación web en Python (solo librería estándar, sin instalar nada). Cada réplica
responde con su **identificador de instancia** (ID del contenedor), así se ve cuál atendió.

| Ruta | Respuesta |
|---|---|
| `/` | Página con la réplica que respondió; cada una tiene un color distinto |
| `/api` | Lo mismo en JSON (instancia, nodo, IP, peticiones atendidas, uptime) |
| `/cpu?n=50000` | Calcula `n` veces un hash SHA-256 antes de responder: simula una operación pesada para las pruebas de carga |
| `/health` | Responde `ok` (verificación de salud) |

Además agrega los encabezados `X-Instance-Id` y `X-Node`, y amplía la cola de
conexiones a 1024 (`request_queue_size`) para soportar mucha concurrencia.

### [scripts/distribucion.sh](scripts/distribucion.sh)

Hace N peticiones a `/api` y cuenta cuántas atendió cada réplica, para demostrar que
el balanceo reparte entre todas.

```bash
bash scripts/distribucion.sh localhost:8081 30
```

```text
  15 peticiones -> 7cf40b9e92e3 (docker)
  15 peticiones -> a81c2d5f0b17 (docker)
```

## 4. Procedimiento

### 4.1 Levantar

```bash
cd PROXY
export HOSTNAME              # opcional: muestra el nombre del equipo en el campo "Nodo"
docker compose up -d
docker compose ps            # nginx, portainer y 2 backends
```

- App: `http://localhost:8081` (recargar: cambia la réplica que responde)
- Portainer: `https://localhost:9443` (con **https**; crear el admin en los primeros
  5 minutos, si expira: `docker compose restart portainer`)

### 4.2 Escalar 2 → 10 → 3

```bash
docker compose up -d --scale backend=10
docker compose up -d --scale backend=3
```

### 4.3 Tráfico pesado con Apache Benchmark

```bash
sudo apt install -y apache2-utils
ab -n 5000 -c 200 -k -s 60 "http://localhost:8081/cpu?n=50000"
```

| Parámetro | Significado |
|---|---|
| `-n 5000` | Total de peticiones |
| `-c 200` | Peticiones simultáneas |
| `-k` | Keep-alive (reutiliza conexiones) |
| `-s 60` | Tiempo máximo de espera por respuesta (s) |
| `?n=50000` | Trabajo de CPU por petición en el backend (no confundir con `-n`) |

Desde otro equipo de la red, cambiar `localhost` por la IP de esta máquina.

| Réplicas | Requests per second | Time per request (ms) | Non-2xx |
|---|---|---|---|
| 2 | | | |
| 10 | | | |
| 3 | | | |

> `Failed requests (Length)` no es un error: `ab` compara el tamaño de cada respuesta con
> la primera, y la página cambia (contador, uptime, réplica). Los errores reales son
> `Non-2xx responses`.

### 4.4 Portainer

- **Home → local → Containers**: réplicas `backend` y su estado.
- **Containers → backend → Stats**: CPU y memoria en tiempo real. Abrirlo mientras corre `ab`;
  cada réplica llega como máximo a ~85 % por el límite de 0.85 CPU.

### 4.5 Apagar

```bash
docker compose down          # agregar -v para borrar también los datos de Portainer
```

## 5. Bitácora de problemas y soluciones

| Problema | Causa | Solución |
|---|---|---|
| `failed to copy: httpReadSeeker ... EOF` al levantar | Descarga de imagen interrumpida | `docker compose pull` y reintentar, o `docker pull` imagen por imagen |
| Portainer muestra "Client sent an HTTP request to an HTTPS server" | Se abrió con `http://` | Usar `https://localhost:9443` |
| `ab: command not found` | No instalado | `sudo apt install -y apache2-utils` |
| `ab` devolvía miles de `Non-2xx responses` (502) | El servidor de Python solo aceptaba 5 conexiones en cola | `request_queue_size = 1024` en `app.py` |
| Tras escalar, Nginx no usaba las réplicas nuevas | Nginx guarda las IPs al arrancar | `resolver 127.0.0.11 valid=5s` + `resolve` en el `upstream` |
| Errores 502 al reducir de 10 a 3 | Peticiones en curso a réplicas eliminadas | `proxy_next_upstream error timeout http_502 http_503` |
| Con `/cpu` y `-c 200`, ~60 % de `Non-2xx` y muchas respuestas de 2 ms | Algunas respuestas superaban los 60 s de `proxy_read_timeout`; al primer fallo Nginx descarta la réplica 10 s (`max_fails=1` por defecto) y, sin réplicas vivas, responde 502 al instante | `max_fails=0` en el `upstream` y `proxy_read_timeout 180s` |
| El campo "Nodo" muestra `docker` | En WSL la variable `HOSTNAME` no se exporta | `export HOSTNAME` antes de `docker compose up -d` |
