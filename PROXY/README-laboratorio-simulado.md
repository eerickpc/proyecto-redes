# Laboratorio: simular dos equipos en una sola PC

Guía para **probar la versión de varias máquinas** ([stack.yml](stack.yml)) cuando solo se
tiene una computadora. Se crean dos contenedores **Docker-in-Docker** (`equipo-a` y
`equipo-b`); cada uno ejecuta su propio Docker completo y se comporta como una PC
independiente conectada a la misma red. Con ellos se arma un cluster Docker Swarm real.

> ⚠️ Esto sirve para **practicar y verificar** que todo funciona. Para la entrega, el
> proyecto pide **dos equipos físicos** reales: ver [README-varias-maquinas.md](README-varias-maquinas.md).
> Los comandos de Swarm son exactamente los mismos.

## 1. Diagrama

```text
 Windows (tu PC) ── Docker Desktop
   │
   │  localhost:8090 ──► equipo-a:8081 (Nginx)
   │  localhost:9444 ──► equipo-a:9443 (Portainer)
   │
   └── red "redes-lab" (simula el router / la red local)
         ├── equipo-a  (contenedor docker:27-dind, Swarm MANAGER)
         │     ├── Nginx, Portainer, agente
         │     └── backend #2, #3 ...
         └── equipo-b  (contenedor docker:27-dind, Swarm WORKER)
               ├── agente
               └── backend #1, #4 ...
```

| "Equipo" | Qué es | IP en `redes-lab` | Puertos publicados en Windows |
|---|---|---|---|
| `equipo-a` | Contenedor `docker:27-dind`, Swarm manager | 172.22.0.2 (puede variar) | `8090` → 8081 (app), `9444` → 9443 (Portainer) |
| `equipo-b` | Contenedor `docker:27-dind`, Swarm worker | 172.22.0.3 (puede variar) | — |

Se usan los puertos **8090** y **9444** para no chocar con la versión de una máquina
(`docker-compose.yml` usa 8081 y 9443).

## 2. Requisitos

- Windows con **Docker Desktop** abierto.
- Terminal de **WSL (Ubuntu)**; todos los comandos se ejecutan ahí.
- `apache2-utils` para `ab`: `sudo apt install -y apache2-utils`

## 3. Comandos utilizados

### 3.1 Descargar las imágenes necesarias

```bash
docker pull docker:27-dind          # Docker dentro de Docker (cada "equipo")
docker pull portainer/agent:lts     # agente de Portainer para Swarm
```

> Si falla con `httpReadSeeker ... EOF` (corte de red), repetir el comando.

### 3.2 Crear la red y los dos "equipos"

```bash
# Red que hace de "router" entre los equipos
docker network create redes-lab

# Equipo A (manager): publica la app y Portainer hacia Windows
docker run -d --privileged --name equipo-a --hostname equipo-a \
  --network redes-lab -p 8090:8081 -p 9444:9443 \
  -v equipo-a-docker:/var/lib/docker docker:27-dind

# Equipo B (worker)
docker run -d --privileged --name equipo-b --hostname equipo-b \
  --network redes-lab \
  -v equipo-b-docker:/var/lib/docker docker:27-dind

# Esperar a que el Docker interno de cada equipo arranque
for e in equipo-a equipo-b; do
  until docker exec $e docker info >/dev/null 2>&1; do sleep 1; done
  echo "$e listo"
done
```

- `--privileged`: necesario para que Docker pueda correr dentro de un contenedor.
- `--hostname`: el nombre que aparece en el campo **Nodo** de la app.
- `-v equipo-X-docker:/var/lib/docker`: disco propio de cada equipo (imágenes, contenedores).

### 3.3 Pasar las imágenes a los equipos (sin descargar de internet)

```bash
for e in equipo-a equipo-b; do
  docker save nginx:1.28-alpine python:3.12-alpine portainer/portainer-ce:lts portainer/agent:lts \
    | docker exec -i $e docker load -q
done
```

`docker save` exporta las imágenes que ya tiene Windows y `docker load` las importa dentro
de cada equipo. Evita que cada equipo las descargue (y los cortes de red).

### 3.4 Crear el cluster Swarm

```bash
# IP del equipo A dentro de la red redes-lab
IP_A=$(docker inspect -f '{{(index .NetworkSettings.Networks "redes-lab").IPAddress}}' equipo-a)
echo $IP_A

# Equipo A: inicia el cluster como manager
docker exec equipo-a docker swarm init --advertise-addr $IP_A

# Equipo B: se une como worker con el token del manager
TOKEN=$(docker exec equipo-a docker swarm join-token -q worker)
docker exec equipo-b docker swarm join --token $TOKEN $IP_A:2377

# Verificar: ambos en Ready
docker exec equipo-a docker node ls
```

Resultado obtenido:

```text
ID                            HOSTNAME   STATUS    AVAILABILITY   MANAGER STATUS   ENGINE VERSION
36qjo8rko4bk6drddlzwwxgxx *   equipo-a   Ready     Active         Leader           27.5.1
jdl56byg4dttmfq4r528t4c2l     equipo-b   Ready     Active                          27.5.1
```

### 3.5 Desplegar el proxy, los backends y Portainer

```bash
cd /mnt/c/Users/usuario/Documents/abyss-tycoon-design/proyecto-redes

# Copiar la carpeta del proyecto al equipo A
docker cp PROXY equipo-a:/proxy

# Desplegar el stack desde el equipo A
docker exec -w /proxy equipo-a docker stack deploy -c stack.yml proxy

# Verificar servicios y en qué equipo quedó cada réplica
docker exec equipo-a docker stack services proxy
docker exec equipo-a docker service ps proxy_backend
```

Resultado obtenido:

```text
NAME              MODE         REPLICAS   IMAGE                        PORTS
proxy_agent       global       2/2        portainer/agent:lts
proxy_backend     replicated   2/2        python:3.12-alpine
proxy_nginx       replicated   1/1        nginx:1.28-alpine            *:8081->80/tcp
proxy_portainer   replicated   1/1        portainer/portainer-ce:lts   *:9443->9443/tcp

NAME              NODE       CURRENT STATE
proxy_backend.1   equipo-b   Running
proxy_backend.2   equipo-a   Running
```

### 3.6 Probar el balanceo entre los dos equipos

```bash
cd /mnt/c/Users/usuario/Documents/abyss-tycoon-design/proyecto-redes/PROXY
bash scripts/distribucion.sh localhost:8090 20
```

```text
== 20 peticiones a http://localhost:8090/api
    10 peticiones -> 3ebc913de02f (equipo-a)
    10 peticiones -> 27d4c50ccadb (equipo-b)
```

También en el navegador: `http://localhost:8090` (al recargar, el campo **Nodo** alterna
entre `equipo-a` y `equipo-b`).

### 3.7 Escalar 2 → 10 → 3

```bash
docker exec equipo-a docker service scale proxy_backend=10

# Réplicas por equipo
docker exec equipo-a docker service ps proxy_backend --filter desired-state=running --format '{{.Node}}' | sort | uniq -c
```

```text
      5 equipo-a
      5 equipo-b
```

```bash
bash scripts/distribucion.sh localhost:8090 40     # 10 instancias distintas, 4 peticiones c/u

docker exec equipo-a docker service scale proxy_backend=3
docker exec equipo-a docker service ps proxy_backend --filter desired-state=running
```

```text
NAME              NODE       CURRENT STATE
proxy_backend.1   equipo-b   Running
proxy_backend.2   equipo-a   Running
proxy_backend.3   equipo-a   Running
```

### 3.8 Prueba de carga con ab

```bash
ab -n 1000 -c 50 -k -s 180 "http://localhost:8090/cpu?n=20000"
```

Resultado obtenido con 3 réplicas (sin errores `Non-2xx`):

```text
Complete requests:      1000
Requests per second:    247.68 [#/sec] (mean)
Time per request:       201.871 [ms] (mean)
```

Repetir con 2, 10 y 3 réplicas y anotar los resultados:

| Réplicas | Requests per second | Time per request (ms) | Non-2xx |
|---|---|---|---|
| 2 | | | |
| 10 | | | |
| 3 | 247.68 | 201.87 | 0 |

> Como los dos "equipos" comparten el mismo procesador físico, la mejora al escalar está
> limitada por los núcleos de tu PC. Con dos PCs reales cada equipo aporta su propio CPU.

### 3.9 Portainer

Abrir `https://localhost:9444` (con **https**). La primera vez Portainer pide un
**setup token**, que imprime en sus logs:

```bash
docker exec equipo-a docker service logs --raw proxy_portainer 2>&1 | grep -o 'setup_token=[0-9a-f]*'
```

Pegar el token y crear el usuario admin **en los primeros 5 minutos**. Si expira
("timed out for security purposes"), reiniciar Portainer y leer el token nuevo:

```bash
docker exec equipo-a docker service update --force proxy_portainer
docker exec equipo-a docker service logs --raw --since 1m proxy_portainer 2>&1 | grep -o 'setup_token=[0-9a-f]*'
```

- **Swarm → Cluster visualizer**: contenedores de `equipo-a` y `equipo-b`.
- **Services → proxy_backend**: réplicas, estado y nodo de cada una.
- **Containers → (réplica) → Stats**: CPU y memoria en tiempo real.

### 3.10 Trabajar "dentro" de un equipo

Para escribir los comandos como si estuvieras sentado en esa PC:

```bash
docker exec -it equipo-a sh
# ya dentro del equipo A:
docker node ls
docker service scale proxy_backend=10
docker service logs -f proxy_nginx
exit
```

## 4. Aplicar cambios en nginx.conf o app.py

Los *configs* de Swarm no se pueden modificar en caliente; hay que volver a copiar y desplegar:

```bash
cd /mnt/c/Users/usuario/Documents/abyss-tycoon-design/proyecto-redes
docker exec equipo-a docker stack rm proxy
sleep 10
docker exec equipo-a rm -rf /proxy
docker cp PROXY equipo-a:/proxy
docker exec -w /proxy equipo-a docker stack deploy -c stack.yml proxy
```

## 5. Apagar y encender el laboratorio

```bash
docker stop equipo-a equipo-b      # apagar (se conserva todo)
docker start equipo-a equipo-b     # encender; el cluster y el stack vuelven solos
```

## 6. Borrar todo el laboratorio

```bash
docker rm -f equipo-a equipo-b
docker volume rm equipo-a-docker equipo-b-docker
docker network rm redes-lab
```
