# Rutas del módulo «Pedidos desde la mesa con QR»

El módulo no expone una API pública: estas rutas las usan sus propias pantallas. Todo va por HTTPS; las respuestas JSON van sin caché y todos los POST llevan `csrf`.

Errores comunes: **400** CSRF inválido · **404** recurso inexistente o rol que no corresponde · **409** el pedido cambió mientras se editaba · redirección al login sin sesión.

## Cliente (público)

| Método y ruta | Para qué |
| --- | --- |
| `GET /mesa/<token>` | Carta de la mesa |
| `POST /mesa/<token>/pedido` | Enviar el pedido (csrf, items en JSON, nombre) |
| `GET /mesa/<token>/estado` | JSON: pausa, llamada y lo que la mesa ya pidió |
| `POST /mesa/<token>/llamar` | Llamar al barista |
| `GET, POST /mesa/<token>/cuenta · GET /mesa/<token>/cuenta/estado` | Ver y pedir la cuenta (forma de pago, propina) |
| `GET /pedido/<clave> · GET /pedido/<clave>/estado · POST /pedido/<clave>/cancelar` | Seguimiento, estado en JSON y cancelar |

## Barra (barista o administrador)

| Método y ruta | Para qué |
| --- | --- |
| `GET /barra · GET /barra/pedidos?desde=` | Comandas y consulta incremental (JSON) |
| `POST /barra/pedido/<id>/estado` | Aceptar, entregar o rechazar; 409 si la tarjeta está vieja |
| `POST /barra/pedido/<id>/linea/<linea>` | Marcar o desmarcar un producto entregado |
| `GET, POST /barra/pedido/<id>/editar` | Editar el pedido (con firma) |
| `POST /barra/producto/<id>/disponible` | Agotado o disponible |
| `GET /barra/cuentas` | Cuentas por mesa |
| `POST /barra/cuenta/<mesa>/pagar` | Cobrar: pagos, propina, cliente «A cuenta» |
| `POST /barra/cuenta/pedido/<id>/linea/<linea>/quitar` | Quitar un producto con motivo |
| `GET, POST /barra/mesa/<id>/cambiar` | Cambiar de mesa y juntar cuentas |
| `POST /barra/cuenta-pedida/<id>/voy · /cerrar · POST /barra/llamada/<id>/voy` | Atender avisos |
| `GET /barra/tomar · GET, POST /barra/tomar/<mesa>` | Tomar pedido en la mesa |
| `GET, POST /barra/clientes · GET /barra/clientes/<id> · POST …/abono` | Clientes con cuenta y abonos |

## Administración (solo administrador)

| Método y ruta | Para qué |
| --- | --- |
| `POST /barra/cuenta/<mesa>/anular` | Anular la cuenta con motivo |
| `POST /barra/clientes/<id>/cargo · condonar · editar · vincular · activa` | Administrar clientes con cuenta |
| `GET, POST /admin/mesas · POST /admin/mesas/<id>/editar · activa · nuevo-qr` | Mesas y QR |
| `POST /admin/mesas/pausa` | Pausar y reanudar |
| `GET /admin/mesas/hoja` | Hoja de QR |
| `GET /admin/mesas/indicadores · indicadores.csv · pedido/<id>` | Indicadores, CSV y ficha |
| `GET /admin/caja · /admin/caja.csv` | Caja del día y CSV |
