# Proxy inverso – Varias computadoras (Docker Swarm)

Versión para la **demo final**: las réplicas del backend quedan **distribuidas en al
menos dos equipos físicos**, como pide el proyecto. Docker Swarm une los equipos en un
cluster y reparte las réplicas; Nginx balancea entre todas, Portainer muestra las de
todos los equipos y Apache Benchmark (ab) genera tráfico desde otro equipo.

> Para probar en una sola computadora ver [README-una-maquina.md](README-una-maquina.md).

## 1. Diagrama

```text
            EQUIPO C – Cliente (ab, navegador)
                         │ HTTP :8081 / HTTPS :9443
                         ▼
 ┌──────────── Red local 192.168.1.0/24 ───────────────────────────┐
 │                                                                  │
 │  EQUIPO A (manager)                     EQUIPO B (worker)        │
 │ ┌───────────────────────────┐         ┌──────────────────────┐  │
 │ │ Nginx :8081               │         │                      │  │
 │ │   │ round-robin           │ overlay │                      │  │
 │ │   ├─► backend #1, #3 ...  │◄───────►│ backend #2, #4 ...   │  │
 │ │ Portainer :9443           │         │                      │  │
 │ │ agente Portainer          │◄───────►│ agente Portainer     │  │
 │ └───────────────────────────┘         └──────────────────────┘  │
 └──────────────────────────────────────────────────────────────────┘
```

## 2. Inventario

| Equipo | Rol | Sistema | IP | Servicios |
|---|---|---|---|---|
| A | Swarm manager | Ubuntu 24.04 | 192.168.1.__ | Nginx, backend, Portainer, agente |
| B | Swarm worker | Ubuntu 24.04 | 192.168.1.__ | backend, agente |
| C | Cliente | cualquiera con `ab` | 192.168.1.__ | ab, navegador |

| Servicio | Imagen | Puerto | Protocolo |
|---|---|---|---|
| Nginx | `nginx:1.28-alpine` | 8081 | TCP (HTTP) |
| Backend | `python:3.12-alpine` | 5000 (interno) | TCP (HTTP) |
| Portainer CE | `portainer/portainer-ce:lts` | 9443 | TCP (HTTPS) |
| Agente Portainer | `portainer/agent:lts` | 9001 (interno) | TCP |
| Swarm: gestión | Docker Engine | 2377 | TCP |
| Swarm: comunicación entre nodos | | 7946 | TCP + UDP |
| Swarm: red overlay (VXLAN) | | 4789 | UDP |

## 3. Archivos que se usan

### [stack.yml](stack.yml)

Define todo el despliegue del cluster y se levanta con un solo comando
(`docker stack deploy`). Usa el mismo formato que Docker Compose, con la sección `deploy`
para indicar dónde y cuántas veces corre cada servicio.

| Servicio | Qué hace |
|---|---|
| `nginx` | Proxy inverso en el puerto **8081**. `constraints: node.role == manager` lo fija en el equipo A. Su configuración llega como *config* de Swarm (`nginx_conf`). |
| `backend` | `replicas: 2` inicia con 2 instancias. `spread: node.id` las reparte entre los equipos (una en A y otra en B). `endpoint_mode: dnsrr` hace que el nombre `backend` devuelva la IP de cada réplica, para que el balanceo lo haga Nginx. Las variables `{{.Node.Hostname}}` y `{{.Task.Slot}}` le dicen a cada réplica en qué equipo corre y qué número es. Límite de **0.85 CPU** y **256 MB** por réplica. |
| `agent` | Agente de Portainer con `mode: global`: una copia en **cada** equipo, para que Portainer vea los contenedores y el consumo de todos. |
| `portainer` | Interfaz en **9443**, fija en el manager; se conecta a los agentes con `tasks.agent:9001`. |

| Sección | Qué hace |
|---|---|
| `configs` | Envía `nginx.conf` y `app.py` a los equipos que los necesitan. Así no hay que copiar archivos a mano al equipo B ni construir imágenes. |
| `networks` | Dos redes *overlay* (`lbnet`, `agent_net`): redes virtuales que conectan contenedores de distintos equipos como si estuvieran en el mismo. |
| `volumes` | `portainer_data` guarda usuarios y configuración de Portainer. |

### [nginx/nginx.conf](nginx/nginx.conf)

Configuración del proxy inverso (el mismo archivo que en la versión de una máquina).

| Directiva | Para qué |
|---|---|
| `resolver 127.0.0.11 valid=5s` | DNS interno de Docker; se vuelve a consultar cada 5 s para detectar réplicas nuevas o eliminadas al escalar. |
| `upstream backend { server backend:5000 resolve; }` | Lista de réplicas (de **todos** los equipos); Nginx reparte entre ellas por turnos (round-robin). |
| `keepalive 64` | Reutiliza conexiones con los backends. |
| `proxy_pass http://backend` | Envía cada petición al grupo de backends. |
| `proxy_set_header X-Real-IP / X-Forwarded-For` | Pasa la IP real del cliente al backend. |
| `proxy_next_upstream error timeout http_502 http_503` | Si una réplica falla (por ejemplo, al reducir de 10 a 3), reintenta en otra. |
| `add_header X-Upstream $upstream_addr` | Encabezado con la IP de la réplica que atendió. |
| `log_format balanceo` | Log con la réplica de cada petición (`docker service logs proxy_nginx`). |
| `location = /nginx_status` | Estadísticas de Nginx. |

### [backend/app.py](backend/app.py)

Aplicación web en Python (solo librería estándar). Cada réplica responde con su
**identificador de instancia**, su **número de réplica** y el **equipo físico** donde corre.

| Ruta | Respuesta |
|---|---|
| `/` | Página "Réplica #N" con instancia, nodo e IP; cada réplica con un color distinto |
| `/api` | Lo mismo en JSON |
| `/cpu?n=50000` | Calcula `n` veces un hash SHA-256 antes de responder (carga pesada) |
| `/health` | Responde `ok` |

### [scripts/distribucion.sh](scripts/distribucion.sh)

Hace N peticiones y cuenta cuántas atendió cada réplica y en qué equipo estaba.
Se ejecuta desde el equipo C:

```bash
bash scripts/distribucion.sh <IP_A>:8081 30
```

```text
   8 peticiones -> 3f2a9c1d7e44 (equipo-a)
   8 peticiones -> 9b81e0c2aa15 (equipo-b)
   7 peticiones -> 51cd77e0f3b2 (equipo-a)
   7 peticiones -> e09a4b3c6d21 (equipo-b)
```

## 4. Procedimiento

### 4.1 Requisitos

- Equipos A y B con **Ubuntu y Docker Engine**: instalado directamente o en una VM con la red
  en **modo puente** (bridge), una VM en cada PC física. La red NAT de WSL / Docker Desktop
  no permite que otro equipo se una al cluster.
- Instalar Docker en A y B:

  ```bash
  curl -fsSL https://get.docker.com | sudo sh
  sudo usermod -aG docker $USER      # cerrar sesión y volver a entrar
  ```

- Si UFW está activo, abrir los puertos en A y B:

  ```bash
  sudo ufw allow 2377/tcp && sudo ufw allow 7946 && sudo ufw allow 4789/udp
  sudo ufw allow 8081/tcp && sudo ufw allow 9443/tcp
  ```

### 4.2 Crear el cluster

En el **equipo A**:

```bash
docker swarm init --advertise-addr <IP_A>
```

Copiar el comando `docker swarm join --token ... <IP_A>:2377` que imprime y ejecutarlo
en el **equipo B**. Verificar en A:

```bash
docker node ls        # A (Leader) y B, ambos Ready
```

### 4.3 Desplegar

En A, con la carpeta `PROXY` copiada (por ejemplo, con `git clone`):

```bash
cd PROXY
docker stack deploy -c stack.yml proxy
docker stack services proxy                 # backend 2/2, nginx 1/1, agent 2/2, portainer 1/1
docker service ps proxy_backend             # una réplica en A y otra en B
```

- App: `http://<IP_A>:8081` (al recargar, el campo **Nodo** alterna entre A y B)
- Portainer: `https://<IP_A>:9443`. Pide un **setup token**, que se obtiene con
  `docker service logs --raw proxy_portainer 2>&1 | grep -o 'setup_token=[0-9a-f]*'`.
  Crear el admin en los primeros 5 minutos; si expira:
  `docker service update --force proxy_portainer` y leer el token nuevo.

### 4.4 Escalar 2 → 10 → 3

```bash
docker service scale proxy_backend=10
docker service ps proxy_backend --filter desired-state=running
docker service scale proxy_backend=3
```

### 4.5 Tráfico pesado desde el equipo C

```bash
sudo apt install -y apache2-utils
ab -n 5000 -c 200 -k -s 60 "http://<IP_A>:8081/cpu?n=50000"
```

| Parámetro | Significado |
|---|---|
| `-n 5000` | Total de peticiones |
| `-c 200` | Peticiones simultáneas |
| `-k` | Keep-alive |
| `-s 60` | Tiempo máximo de espera por respuesta (s) |
| `?n=50000` | Trabajo de CPU por petición en el backend |

| Réplicas | Requests per second | Time per request (ms) | Non-2xx |
|---|---|---|---|
| 2 | | | |
| 10 | | | |
| 3 | | | |

Con las réplicas en dos equipos se usan los procesadores de ambos, por lo que el
rendimiento con 10 réplicas debe ser mayor que en una sola máquina.

### 4.6 Portainer

- **Swarm → Cluster visualizer**: qué contenedores corre cada equipo.
- **Services → proxy_backend**: número de réplicas, estado y nodo de cada una; botón
  *Scale* para escalar desde la interfaz.
- **Containers → (réplica) → Stats**: CPU y memoria en tiempo real (abrir mientras corre `ab`).

### 4.7 Ver el balanceo en el log

```bash
docker service logs -f proxy_nginx
```

### 4.8 Quitar todo

```bash
docker stack rm proxy              # en A
docker swarm leave                 # en B
docker swarm leave --force         # en A
```

> Si se modifica `nginx.conf` o `app.py`: `docker stack rm proxy` y volver a desplegar
> (los *configs* de Swarm no se pueden editar en caliente).

## 5. Bitácora de problemas y soluciones

| Problema | Causa | Solución |
|---|---|---|
| El equipo B no se une al cluster | Firewall bloquea 2377 o se usó la IP de WSL/NAT | Abrir puertos (4.1) y usar la IP real de A en la red local |
| Réplicas en B en estado `Running` pero no responden | Puertos 7946 / 4789 bloqueados (red overlay) | Abrir `7946/tcp+udp` y `4789/udp` |
| Todas las respuestas vienen de la misma réplica | `backend` resolvía a una sola IP virtual | `endpoint_mode: dnsrr` en `stack.yml` |
| Tras escalar, Nginx no usaba las réplicas nuevas | Nginx guarda las IPs al arrancar | `resolver 127.0.0.11 valid=5s` + `resolve` en el `upstream` |
| Errores 502 al reducir de 10 a 3 | Peticiones en curso a réplicas eliminadas | `proxy_next_upstream error timeout http_502 http_503` |
| `ab` devolvía miles de `Non-2xx responses` | El servidor de Python solo aceptaba 5 conexiones en cola | `request_queue_size = 1024` en `app.py` |
| Con `/cpu` y `-c 200`, ~60 % de `Non-2xx` y muchas respuestas de 2 ms | Respuestas de más de 60 s cortadas por `proxy_read_timeout`; Nginx descarta la réplica 10 s tras un fallo y, sin réplicas vivas, responde 502 al instante | `max_fails=0` en el `upstream` y `proxy_read_timeout 180s` |
| Error al volver a desplegar tras editar `nginx.conf` | Los *configs* de Swarm son inmutables | `docker stack rm proxy` y desplegar de nuevo |
| Portainer muestra "Client sent an HTTP request to an HTTPS server" | Se abrió con `http://` | Usar `https://<IP_A>:9443` |
