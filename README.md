# Pedidos desde la mesa con QR · Lucky Point Coffee

Módulo web que permite a los clientes de Lucky Point Coffee (Osorno, Chile) pedir desde su mesa escaneando un código QR, a la barra recibir, editar y cobrar las comandas con aviso sonoro, y al dueño administrar las mesas y consultar la caja, el historial y los indicadores.

Proyecto del Taller de Integración Profesional · Ingeniería en Informática · IP San Sebastián · 2026. Autor: Sebastián Poblete Obando.

> El código fuente vive en el repositorio privado de la plataforma del cliente y no se publica (ver «Por qué no está el código»). Este repositorio contiene la documentación completa del módulo.

## Enlaces

- Sistema en producción: https://luckypointcoffee.cl
- Video de presentación: [https://youtu.be/Eep527tTXD8](https://youtu.be/Eep527tTXD8)
- Manual de usuario: [documentacion/manual-de-usuario.pdf](documentacion/manual-de-usuario.pdf)
- Informe ejecutivo: [documentacion/informe-ejecutivo.pdf](documentacion/informe-ejecutivo.pdf)

## Tecnologías

Python 3 y Flask 3 · MySQL 8 con SQL crudo (PyMySQL, sin ORM) · Jinja2 · HTML, CSS y JavaScript sin frameworks · coverage.py · Railway (producción).

## Requisitos previos

- Python 3.11 o superior
- MySQL 8 (local, para desarrollo y pruebas)
- Git

## Instalación

```bash
git clone <repositorio-de-la-plataforma>
cd lucky_app
python -m venv venv
venv\Scripts\activate            # Windows (en macOS o Linux: source venv/bin/activate)
pip install -r requirements.txt
copy .env.example .env           # completar DB_HOST=localhost, DB_USER, DB_PASSWORD, DB_NAME y SECRET_KEY
python schema/instalar_local.py  # arma la base LOCAL: esquema, todas las migraciones y la carta de ejemplo
```

`instalar_local.py` borra y crea la base local, y se niega a correr si el `.env` no apunta a este computador. Las migraciones del módulo (en `base-de-datos/`) son incrementales: no borran datos y se pueden ejecutar dos veces.

## Ejecución

```bash
python server.py                 # http://localhost:5000
```

- Administración: cuenta de administrador → Panel → Mesas y QR.
- Barra: cuenta de barista o administrador → /barra.
- Cliente: escanear el QR de una mesa (para probar con un celular, abrir el panel con la IP del computador, no con localhost).

## Pruebas

```bash
python pruebas/pedidos_mesa_prueba.py        # 518 pruebas
python pruebas/editar_pedidos_prueba.py      # 53 pruebas
python pruebas/cuentas_clientes_prueba.py    # 84 pruebas
```

Cobertura de los tres archivos juntos (en PowerShell, `$env:PYTHONUTF8 = "1"` antes):

```bash
python -m coverage erase
python -m coverage run -p --include="flask_app/models/*mesa*,flask_app/models/caja_model.py,flask_app/models/cliente_cuenta_model.py,flask_app/controllers/mesa_controller.py,flask_app/controllers/pedido_mesa_controller.py,flask_app/controllers/clientes_cuenta_controller.py" pruebas/pedidos_mesa_prueba.py
# (repetir con los otros dos archivos)
python -m coverage combine
python -m coverage report                    # 655 pruebas · 96 %
```

Los scripts se niegan a correr si el `.env` apunta a una base que no es local: crean y borran datos de prueba.

## Documentación

| Carpeta | Contenido |
| --- | --- |
| [diagramas/](diagramas/) | Diagramas C4 (contexto, contenedores, componentes) y modelo de datos |
| [base-de-datos/](base-de-datos/) | Las 9 migraciones del módulo, en orden |
| [documentacion/](documentacion/) | Informe ejecutivo, manual de usuario, rutas del módulo (api.md), plan de pruebas y resultados E2E y de carga (pruebas/) |
| [video/](video/) | Enlace al video de presentación |

## Por qué no está el código

El módulo forma parte de la plataforma web de Lucky Point Coffee, cuyo repositorio es privado y pertenece al cliente. Además del módulo contiene cuentas de clientes con datos personales, la integración de pagos con Mercado Pago, los Lucky Points y la caja del local. Publicarlo expondría un sistema en producción con pagos y datos personales (Ley N.° 21.719).
