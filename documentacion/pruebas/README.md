# Pruebas de extremo a extremo y de carga

Ejecutadas el 25-12-2026 contra la app en el computador del estudiante (MySQL 8 local, 4 hilos como en producción).

## Extremo a extremo (Playwright) — `e2e/flujo_mesa_e2e.py`

Dos navegadores Chromium reales: un iPhone emulado (cliente) y un PC (barra). El celular abre el QR, agrega un producto, escribe una nota y envía; la barra recibe la tarjeta, acepta y entrega; el seguimiento del celular se actualiza solo.

**Resultado: 15 de 15 comprobaciones aprobadas.** Pedido visible en la barra a los **2,9 s** (RNF01 ≤ 5 s); el celular vio «En preparación» a los 2,4 s. Capturas en [e2e/capturas/](e2e/capturas/).

```bash
pip install playwright && python -m playwright install chromium
python pruebas/e2e/flujo_mesa_e2e.py
```

## Carga (Locust) — `carga/locustfile.py`

15 mesas (carta, pedido cada 20–40 s, seguimiento cada 5 s, estado de mesa cada 15 s) y 2 barras (consulta cada 3 s, aceptar y entregar).

| Ruta | Peticiones | Mediana | p95 | Máx. |
| --- | --- | --- | --- | --- |
| POST /mesa/[token]/pedido | 90 | 25 ms | 48 ms | 68 ms |
| GET /barra/pedidos?desde= | 116 | 50 ms | 80 ms | 110 ms |
| POST /barra/pedido/[id]/estado | 112 | 47 ms | 79 ms | 95 ms |
| GET /pedido/[clave]/estado | 512 | 13 ms | 33 ms | 44 ms |
| GET /mesa/[token]/estado | 165 | 23 ms | 62 ms | 76 ms |
| GET /mesa/[token] (carta) | 15 | 120 ms | 170 ms | 172 ms |
| **Todas** | **1.016 · 0 fallas** | **20 ms** | **69 ms** | **380 ms** |

RNF02 pide p95 < 800 ms: cumplido. Limitación: la corrida duró 3 minutos (el criterio pedía 10) y fue en local, no en Railway. Detalle en [carga/resultado_stats.csv](carga/resultado_stats.csv).

```bash
locust -f pruebas/carga/locustfile.py --headless -u 17 -r 17 -t 3m --host http://127.0.0.1:5001 --csv pruebas/carga/resultado
```

Los scripts de preparación de datos y del servidor local quedan en el repositorio privado del cliente, porque usan el código de la app.
