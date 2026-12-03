# Proxy inverso con balanceo de carga

Nginx como proxy inverso que reparte las peticiones entre N réplicas de un backend,
escalado 2 → 10 → 3, monitoreo con Portainer y pruebas de carga con Apache Benchmark.

| Guía | Archivo de despliegue | Uso |
|---|---|---|
| [Una sola máquina](README-una-maquina.md) | [docker-compose.yml](docker-compose.yml) | Pruebas en una computadora |
| [Varias computadoras](README-varias-maquinas.md) | [stack.yml](stack.yml) | Demo final: réplicas en al menos dos equipos físicos |
| [Comandos esenciales](COMANDOS.md) | [stack.yml](stack.yml) | Solo los comandos para montarlo en dos equipos |
| [Laboratorio simulado](README-laboratorio-simulado.md) | [stack.yml](stack.yml) | Probar la versión de varias máquinas con una sola PC (dos equipos simulados con Docker-in-Docker) |

Archivos compartidos por ambas versiones:

| Archivo | Descripción |
|---|---|
| [nginx/nginx.conf](nginx/nginx.conf) | Configuración del proxy inverso / balanceador |
| [backend/app.py](backend/app.py) | Aplicación replicada; responde con su ID de instancia |
| [scripts/distribucion.sh](scripts/distribucion.sh) | Cuenta qué réplica atendió cada petición |
