# nginx/

| Archivo | Qué hace |
|---|---|
| `nginx.conf` | Proxy inverso y balanceador de carga. Lo usan la versión de una PC (`docker-compose.yml`, puerto 8081) y el Nginx de cada PC en la versión de dos PCs (`dos-pcs/nodo.yml`, puerto 8082) |

Partes importantes:

| Directiva | Para qué |
|---|---|
| `resolver 127.0.0.11 valid=5s` | Usa el DNS de Docker y lo vuelve a consultar cada 5 s, así detecta las réplicas nuevas o eliminadas al escalar |
| `upstream backend { server backend:5000 resolve ... }` | `backend` resuelve a la IP de **cada** réplica; Nginx reparte por turnos (round-robin) entre todas |
| `zone backend_zone 64k` | Memoria compartida: el turno es el mismo para todos los procesos de Nginx (sin esto casi todo iría a la primera réplica) |
| `max_fails=0` | No descarta una réplica solo porque tarda bajo carga pesada |
| `proxy_read_timeout 180s` | Espera hasta 180 s a que una réplica saturada responda |
| `add_header X-Upstream` | Cabecera con la IP de la réplica que atendió |
| `location /panel/` | Sirve el panel en vivo (`../panel/index.html`) |
| `location = /favicon.ico` | Responde el icono sin gastar un turno del balanceo (si no, al dar F5 siempre caía en la misma réplica) |
| `location = /nginx_status` | Contadores de Nginx (conexiones y peticiones totales); los usa el panel |
