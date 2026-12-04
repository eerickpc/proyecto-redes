# Proxy inverso en dos PCs físicas (Docker Desktop + docker compose)

Cada PC corre sus propias réplicas del backend con `docker compose`. La **PC A** (servidor)
tiene además el Nginx principal, que reparte las peticiones entre la PC A y la PC B por la red
**según su ocupación** (`least_conn`): cada petición va a la PC con menos peticiones en curso, así
que si una PC se satura, la otra recibe más.
No hace falta Swarm ni cambiar la configuración de WSL: solo Docker Desktop en las dos PCs.

```text
                 Cliente (navegador / ab)
                           │ :8081
                           ▼
 PC A (servidor)  Nginx principal ──┬─────────────► PC B  Nginx del nodo :8082
                                    │                       └─► backends de B
                                    ▼
                  Nginx del nodo :8082
                    └─► backends de A
                  Portainer :9443 ────────────────► PC B  agente Portainer :9001
```

## Archivos

| Archivo | Dónde | Qué hace |
|---|---|---|
| `nodo.yml` | PC A y PC B | Backends + un Nginx local que los balancea (puerto **8082**) + agente de Portainer (**9001**). El nombre de la PC se pasa con `NODE_NAME` |
| `principal.yml` | Solo PC A | Nginx principal (puerto **8081**) + Portainer (**9443**) |
| `nginx-principal.conf` | Solo PC A | Lista de PCs a las que reparte el Nginx principal (por ocupación, `least_conn`); aquí va la **IP de la PC B** |

`nodo.yml` reutiliza `../nginx/nginx.conf` y `../backend/app.py`, los mismos de la versión de una PC.

## Requisitos

- Las dos PCs con **Docker Desktop abierto** y WSL (Ubuntu) con la integración activada.
- La carpeta del proyecto en las dos (`git clone https://github.com/eerickpc/proyecto-redes.git`).
- Las dos conectadas a la **misma red**. Si la red de la escuela no deja que se vean entre sí,
  conectarlas al hotspot de un celular.

## Pasos

### 1. PC B: IP y firewall

En **PowerShell**, anotar la **Dirección IPv4** del adaptador Wi-Fi o Ethernet:

```powershell
ipconfig
```

En **PowerShell como administrador**, abrir los puertos del nodo:

```powershell
New-NetFirewallRule -DisplayName "Proxy nodo" -Direction Inbound -Protocol TCP -LocalPort 8082,9001 -Action Allow
```

### 2. Las dos PCs: levantar el nodo

En **WSL**, dentro de `PROXY/dos-pcs`:

```bash
NODE_NAME=equipo-a docker compose -f nodo.yml up -d      # en la PC A
NODE_NAME=equipo-b docker compose -f nodo.yml up -d      # en la PC B
```

Si en esa PC está corriendo la versión de una PC, apagarla antes con `docker compose down` dentro de `PROXY`.

### 3. PC A: comprobar que ve a la PC B

```bash
curl http://<IP_B>:8082/api        # debe responder "nodo": "equipo-b"
```

### 4. PC A: poner la IP de la PC B y levantar el proxy principal

```bash
sed -i -E 's/[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:8082/<IP_B>:8082/' nginx-principal.conf   # cambia la IP que haya por la de la PC B
docker compose -f principal.yml up -d
bash ../scripts/distribucion.sh localhost:8081 20        # aparecen equipo-a y equipo-b
```

App: `http://localhost:8081` en la PC A, o `http://<IP_A>:8081` desde otra PC.

Panel en vivo con las dos PCs, sus backends, el tráfico y la CPU/memoria de cada uno:
`http://localhost:8081/panel/`.

### 5. Escalar 2 → 10 → 3

| Total | PC A | PC B |
|---|---|---|
| 2 (inicio) | 1 | 1 |
| 10 | `--scale backend=5` | `--scale backend=5` |
| 3 | `--scale backend=2` | `--scale backend=1` |

```bash
NODE_NAME=equipo-a docker compose -f nodo.yml up -d --scale backend=5    # PC A
NODE_NAME=equipo-b docker compose -f nodo.yml up -d --scale backend=5    # PC B
```

### 6. Tráfico pesado y reparto (PC A)

```bash
ab -n 5000 -c 200 -k -s 60 "http://localhost:8081/cpu?n=50000"
bash ../scripts/distribucion.sh localhost:8081 1000
docker stats --no-stream
```

### 7. Portainer (PC A)

Abrir `https://localhost:9443` y crear el admin. Si pide *setup token*:

```bash
docker compose -f principal.yml logs portainer | grep -o 'setup_token=[0-9a-f]*'
```

Agregar la PC B: **Environments → Add environment → Docker Standalone → Start Wizard → Agent**,
nombre `equipo-b`, URL `<IP_B>:9001` → **Connect**. En **Home** aparecen las dos PCs.

### 8. Apagar

```bash
docker compose -f principal.yml down     # PC A
docker compose -f nodo.yml down          # PC A y PC B
```

## Si algo falla

| Síntoma | Solución |
|---|---|
| `curl http://<IP_B>:8082/api` no responde | Revisar el paso 1 en la PC B y la IP; probar `ping <IP_B>`; si no responde, usar hotspot |
| Todo responde `equipo-a` | IP de la PC B mal en `nginx-principal.conf`; corregir y `docker compose -f principal.yml restart nginx` |
| `port is already allocated` | Apagar la versión de una PC: `docker compose down` dentro de `PROXY` |
| El campo Nodo dice `nodo` | Faltó `NODE_NAME=equipo-x` antes de `docker compose` |
| `$'\r': command not found` al correr el script | Clonar de nuevo el repositorio (el `.gitattributes` ya fuerza el formato correcto) |
