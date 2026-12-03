# Comandos esenciales – Proxy inverso en dos equipos

Equipo A = manager (tiene la carpeta `PROXY`). Equipo B = worker.
Ambos con Ubuntu (físico o VM en **adaptador puente**) y en la misma red.

## 1. Instalar Docker (A y B)

```bash
curl -fsSL https://get.docker.com | sudo sh
sudo usermod -aG docker $USER && exit      # volver a entrar
sudo apt install -y apache2-utils          # ab (solo donde se harán las pruebas)
```

Si UFW está activo (A y B):

```bash
sudo ufw allow 2377/tcp && sudo ufw allow 7946 && sudo ufw allow 4789/udp
sudo ufw allow 8081/tcp && sudo ufw allow 9443/tcp
```

## 2. Crear el cluster

```bash
# A
ip -4 a | grep inet                         # ver IP_A
docker swarm init --advertise-addr <IP_A>   # imprime el comando join

# B (pegar el comando que imprimió A)
docker swarm join --token <TOKEN> <IP_A>:2377

# A
docker node ls                              # A y B en Ready
```

Token de nuevo: `docker swarm join-token worker`

## 3. Desplegar (A, dentro de PROXY)

```bash
docker stack deploy -c stack.yml proxy
docker stack services proxy
docker service ps proxy_backend             # una réplica en A y otra en B
```

## 4. Portainer

```bash
docker service logs --raw proxy_portainer 2>&1 | grep -o 'setup_token=[0-9a-f]*'
```

Abrir `https://<IP_A>:9443`, pegar el token y crear el admin (máx. 5 min). Si expira:

```bash
docker service update --force proxy_portainer
docker service logs --raw --since 1m proxy_portainer 2>&1 | grep -o 'setup_token=[0-9a-f]*'
```

## 5. Probar y escalar

```bash
# Navegador: http://<IP_A>:8081  (el campo Nodo alterna entre A y B)
bash scripts/distribucion.sh <IP_A>:8081 20

docker service scale proxy_backend=10
docker service ps proxy_backend --filter desired-state=running

docker service scale proxy_backend=3
```

## 6. Carga con ab (desde otro equipo)

```bash
ab -n 2000 -c 100 -k -s 180 "http://<IP_A>:8081/cpu?n=20000"
```

Repetir con 2, 10 y 3 réplicas y comparar `Requests per second` y `Non-2xx`.

## 7. Logs y cambios

```bash
docker service logs -f proxy_nginx          # a qué réplica va cada petición

# Tras editar nginx.conf o app.py:
docker stack rm proxy && sleep 10
docker stack deploy -c stack.yml proxy
```

## 8. Quitar todo

```bash
docker stack rm proxy                       # A
docker swarm leave                          # B
docker swarm leave --force                  # A
```
