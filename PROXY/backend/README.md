# backend/

| Archivo | Qué hace |
|---|---|
| `app.py` | Servidor HTTP en Python (solo biblioteca estándar, puerto 5000). Es el programa que se replica: cada contenedor `backend` corre una copia |

Cada réplica sabe quién es y lo dice en cada respuesta:

- **Contenedor**: nombre que le dio Docker (`nodo-backend-3`). Lo obtiene preguntándole al DNS interno de Docker (127.0.0.11) por su propia IP.
- **Réplica**: el mismo nombre sin el prefijo del proyecto (`backend-3`).
- **Instancia**: ID del contenedor (`4817282f0d70`).
- **Nodo**: la PC física, tomada de la variable `NODE_NAME`.

## Rutas

| Ruta | Respuesta |
|---|---|
| `/` | Página con la réplica que respondió (cada una con su color) |
| `/api` | Lo mismo en JSON |
| `/cpu?n=50000` | Calcula 50 000 hashes SHA-256 antes de responder (carga pesada para `ab`) |
| `/stats` | JSON + CPU y memoria del contenedor (las lee de su cgroup). La usa el panel y no cuenta como petición |
| `/health` | `ok` |

También manda las cabeceras `X-Instance-Id`, `X-Container` y `X-Node`.

La cola de conexiones se amplió a 1024 (`request_queue_size`); con la de 5 por defecto,
`ab -c 200` hacía que Nginx respondiera 502.
