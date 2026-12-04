# scripts/

| Archivo | Qué hace |
|---|---|
| `distribucion.sh` | Hace N peticiones a `/api` y cuenta cuántas atendió cada contenedor y en qué PC. Demuestra que el balanceo reparte entre todas las réplicas |

```bash
bash scripts/distribucion.sh localhost:8081 1000          # desde PROXY
bash ../scripts/distribucion.sh localhost:8081 1000       # desde PROXY/dos-pcs
```

Salida de ejemplo:

```text
== 12 peticiones a http://localhost:8081/api
     6 peticiones -> nodo-backend-1 (equipo-b)
     2 peticiones -> nodo-backend-3 (equipo-a)
     2 peticiones -> nodo-backend-2 (equipo-a)
     2 peticiones -> nodo-backend-1 (equipo-a)
```
