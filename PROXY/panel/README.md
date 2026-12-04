# panel/

| Archivo | Qué hace |
|---|---|
| `index.html` | Panel en vivo. Lo sirve el mismo Nginx en `http://localhost:8081/panel/` |

Cada 1.5 s hace varias peticiones a `/stats` a través del proxy. Como Nginx las reparte por
turnos, van llegando respuestas de todas las réplicas de todas las PCs, y con eso dibuja:

- Peticiones por segundo que pasan por el proxy, conexiones activas, número de PCs y backends
  (de `/nginx_status`), y una gráfica del último minuto.
- Una tarjeta por PC con cuántas peticiones atendió (y qué porcentaje) desde que se abrió el panel.
- Un cuadro por backend: nombre, contenedor, ID, IP, peticiones, peticiones/s, CPU y memoria.

Al escalar, las réplicas nuevas aparecen solas. Una réplica que lleva más de 10 s sin
contestarle al panel se marca en amarillo como **ocupado**: sigue viva, pero está saturada
(con `ab -c 200` su cola de peticiones `/cpu` tarda en llegar a la del panel). Si pasa 30 s
sin contestar, desaparece (se quitó al escalar o se cayó). Conviene dejarlo abierto mientras corre `ab`.
