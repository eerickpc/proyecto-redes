# panel/

| Archivo | Qué hace |
|---|---|
| `index.html` | Panel en vivo. Lo sirve el mismo Nginx en `http://localhost:8081/panel/` |

Cada 1.5 s hace varias peticiones a `/stats` a través del proxy. Como Nginx las reparte por
turnos, van llegando respuestas de todas las réplicas de todas las PCs, y con eso dibuja:

- Peticiones por segundo que pasan por el proxy, conexiones activas, número de PCs y backends
  (de `/nginx_status`), y una gráfica del último minuto.
- Una tarjeta por PC con el porcentaje del tráfico que recibe.
- Un cuadro por backend: nombre, contenedor, ID, IP, peticiones, peticiones/s, CPU y memoria.

Al escalar, las réplicas nuevas aparecen solas; las que se quitan se ponen en rojo y
desaparecen a los 20 s. Conviene dejarlo abierto mientras corre `ab`.
