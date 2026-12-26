# Plan y resultados de pruebas

**Resultado (25-12-2026):** 655 pruebas automatizadas aprobadas, 0 fallidas · cobertura de 96 % (2.236 sentencias, 82 sin cubrir) en los modelos y controladores del módulo.

| Nivel | Qué verifica | Herramienta |
| --- | --- | --- |
| Unitarias | Validación de pedidos y pagos, montos, propina, firma, tokens, cifras de `resumir()` | Scripts de pruebas en Python |
| Integración | Rutas reales contra MySQL 8 local: roles, CSRF, estados, triggers, CHECK, concurrencia, CSV | Cliente de pruebas de Flask + coverage.py |
| Extremo a extremo | Flujo completo en navegadores reales: celular pide, barra recibe, acepta y entrega (15/15; pedido en la barra en 2,9 s) | Playwright + Chromium |
| Carga | 15 mesas y 2 barras a la vez; p95 69 ms, 0 fallas en 1.016 peticiones (RNF02) | Locust |
| Aceptación | 4 de 5 clientes piden sin ayuda en 90 s o menos (RNF05); el dueño prueba cada función nueva | Sesión con usuarios en el local |

| Archivo | Aprobadas | Fallidas |
| --- | --- | --- |
| pedidos_mesa_prueba.py | 518 | 0 |
| editar_pedidos_prueba.py | 53 | 0 |
| cuentas_clientes_prueba.py | 84 | 0 |
| **Total** | **655** | **0** |

| Archivo | Sentencias | Sin cubrir | Cobertura |
| --- | --- | --- | --- |
| controllers/clientes_cuenta_controller.py | 134 | 11 | 92 % |
| controllers/mesa_controller.py | 246 | 5 | 98 % |
| controllers/pedido_mesa_controller.py | 575 | 30 | 95 % |
| models/caja_model.py | 72 | 3 | 96 % |
| models/cliente_cuenta_model.py | 182 | 2 | 99 % |
| models/cobro_mesa_model.py | 127 | 2 | 98 % |
| models/cuenta_mesa_model.py | 88 | 4 | 95 % |
| models/indicadores_mesa_model.py | 87 | 1 | 99 % |
| models/llamada_mesa_model.py | 45 | 1 | 98 % |
| models/mesa_model.py | 62 | 0 | 100 % |
| models/pedido_mesa_model.py | 618 | 23 | 96 % |
| **Total** | **2.236** | **82** | **96 %** |

Bloques de `pedidos_mesa_prueba.py`: U, M, A (mesas y QR) · C (carta, envío, seguimiento) · B, S (barra y concurrencia) · T (triggers) · V, G (barra en vivo y agotados) · R, Z (cuenta, cobro y anulación) · K, L (pedir la cuenta, llamar al barista) · X, N (combos, tomar pedido) · P, I (pausa, indicadores) · Q, C2, D (quitar productos, caja del día) · E, U2, S (lo que la mesa ya pidió, marcar productos, UX, panel) · E2, E3, E4 (dos toques, la ✕ de Cuentas, cambiar de mesa, un sonido por aviso).


Resultados y scripts de las pruebas E2E y de carga: [pruebas/](pruebas/).
