-- =============================================================================
-- Lucky Point — Clientes con cuenta (fiado)
-- Migración incremental: se corre SOBRE la base que ya existe, DESPUÉS de
-- cobros_mesa.sql.
--
-- NO BORRA NADA. Crea dos tablas y a `cobro_mesa_pagos.forma_pago` le suma
-- «cuenta». Se puede correr dos veces: cada paso mira primero si ya está hecho.
--
-- Sin USE adentro: sirve igual en Railway. ⚠ EN RAILWAY: correr esto ANTES de
-- publicar el código que lo usa (Workbench conectado a Railway, `lucky_point_db`
-- seleccionada; File → Open SQL Script → el rayo). Crea un trigger: con el
-- usuario root de Railway alcanza, igual que con cobros_mesa.sql.
--
-- En tu PC:
--     mysql -u root -p --default-character-set=utf8mb4 -e "use lucky_point_db; source schema/cuentas_clientes.sql"
-- o con el venv activado:   python schema/instalar_local.py
-- =============================================================================

SET NAMES utf8mb4;


-- =============================================================================
-- LA IDEA (pedido del dueño, 2026-12-11)
--
-- Hay clientes de la casa que consumen y pagan después: «anótamelo a la
-- cuenta». Lo decidido:
--   · Los anota el admin en una lista (nombre y teléfono); no necesitan
--     registrarse. Si tienen usuario en el sitio, se vincula y ven su saldo.
--   · Al cobrar una mesa, «A cuenta» es una forma de pago más: la usa el
--     barista o el admin, y el monto queda cargado al cliente elegido.
--   · El cliente abona cuando quiere (todo o una parte), en efectivo,
--     tarjeta o transferencia. Lo registra el barista o el admin.
--   · Perdonar deuda (condonar) y anotar un cargo a mano: solo el admin, con
--     motivo.
--
-- EL SALDO NO ES UNA COLUMNA: es la suma de los movimientos (cargos menos
-- abonos y condonaciones). Así no hay un número que se pueda «arreglar» a
-- mano sin dejar rastro, y la historia siempre explica el saldo.
-- =============================================================================


-- =============================================================================
-- CLIENTES_CUENTA
--
-- `tope_clp`: lo máximo que puede deber (NULL = sin tope). Se revisa al
-- cargar, con la fila del cliente bloqueada.
-- `usuario_id`: su usuario del sitio, si tiene (uno por cliente y viceversa).
-- Al cliente no se le borra: se desactiva (y solo con saldo $0).
-- =============================================================================

CREATE TABLE IF NOT EXISTS clientes_cuenta (
    id          BIGINT        NOT NULL AUTO_INCREMENT,
    nombre      VARCHAR(80)   NOT NULL,
    telefono    VARCHAR(30)   NULL,
    nota        VARCHAR(200)  NULL,
    tope_clp    INT           NULL     COMMENT 'Lo máximo que puede deber; NULL = sin tope',
    usuario_id  BIGINT        NULL     COMMENT 'usuarios.id si tiene cuenta en el sitio',
    activa      TINYINT(1)    NOT NULL DEFAULT 1,
    creado_por  BIGINT        NULL,
    created_at  DATETIME      NOT NULL COMMENT 'UTC',
    updated_at  DATETIME      NOT NULL COMMENT 'UTC',

    PRIMARY KEY (id),
    UNIQUE KEY uq_clientes_cuenta_usuario (usuario_id),
    KEY ix_clientes_cuenta_nombre (activa, nombre),
    CONSTRAINT fk_clientes_cuenta_usuario FOREIGN KEY (usuario_id) REFERENCES usuarios(id) ON DELETE SET NULL,
    CONSTRAINT fk_clientes_cuenta_creador FOREIGN KEY (creado_por) REFERENCES usuarios(id),
    CONSTRAINT chk_clientes_cuenta CHECK (CHAR_LENGTH(TRIM(nombre)) > 0 AND (tope_clp IS NULL OR tope_clp >= 0))
) ENGINE=InnoDB;


-- =============================================================================
-- MOVIMIENTOS_CUENTA
--
--   cargo        + lo que se le anotó. Viene de un cobro (cobro_id) o lo
--                  anotó el admin a mano (motivo obligatorio).
--   abono        − lo que pagó, con su forma de pago. Entra a la caja del día.
--   condonacion  − deuda que el admin perdonó (motivo obligatorio). No es
--                  plata que entra.
--
-- Un movimiento NO SE EDITA (trigger). Un error se corrige con otro
-- movimiento: un cargo de más, con una condonación; un abono mal anotado,
-- con un cargo a mano.
-- =============================================================================

CREATE TABLE IF NOT EXISTS movimientos_cuenta (
    id          BIGINT        NOT NULL AUTO_INCREMENT,
    cliente_id  BIGINT        NOT NULL,
    tipo        ENUM('cargo','abono','condonacion') NOT NULL,
    monto_clp   INT           NOT NULL,
    cobro_id    BIGINT        NULL     COMMENT 'cobros_mesa.id si el cargo salió de cobrar una mesa',
    forma_pago  ENUM('efectivo','tarjeta','transferencia') NULL COMMENT 'Solo en los abonos',
    motivo      VARCHAR(160)  NULL,
    hecho_por   BIGINT        NULL     COMMENT 'usuarios.id de quien lo registró',
    created_at  DATETIME      NOT NULL COMMENT 'UTC',

    PRIMARY KEY (id),
    KEY ix_movimientos_cuenta_cliente (cliente_id, created_at),
    -- La caja del día pregunta «los abonos entre tal y tal hora».
    KEY ix_movimientos_cuenta_fecha (created_at),
    -- Un cobro carga a UNA cuenta, una sola vez.
    UNIQUE KEY uq_movimientos_cuenta_cobro (cobro_id),
    CONSTRAINT fk_movimientos_cuenta_cliente FOREIGN KEY (cliente_id) REFERENCES clientes_cuenta(id),
    CONSTRAINT fk_movimientos_cuenta_cobro FOREIGN KEY (cobro_id) REFERENCES cobros_mesa(id),
    CONSTRAINT fk_movimientos_cuenta_usuario FOREIGN KEY (hecho_por) REFERENCES usuarios(id),
    CONSTRAINT chk_movimientos_cuenta_monto CHECK (monto_clp > 0),
    CONSTRAINT chk_movimientos_cuenta_forma CHECK ((tipo = 'abono') = (forma_pago IS NOT NULL)),
    CONSTRAINT chk_movimientos_cuenta_cobro CHECK (cobro_id IS NULL OR tipo = 'cargo'),
    CONSTRAINT chk_movimientos_cuenta_motivo CHECK (
        tipo = 'abono'
        OR cobro_id IS NOT NULL
        OR CHAR_LENGTH(TRIM(COALESCE(motivo, ''))) > 0)
) ENGINE=InnoDB;


-- =============================================================================
-- COBRO_MESA_PAGOS: «A cuenta» es una forma de pago más del cobro.
-- MODIFY es idempotente.
-- =============================================================================

ALTER TABLE cobro_mesa_pagos
    MODIFY COLUMN forma_pago ENUM('efectivo','tarjeta','transferencia','cuenta') NOT NULL;


-- =============================================================================
-- TRIGGER: un movimiento no se reescribe (mismo criterio que cobros_mesa.sql:
-- una sentencia, sin DELIMITER; el DELETE no se bloquea).
-- =============================================================================

DROP TRIGGER IF EXISTS trg_movimiento_cuenta_fijo;
CREATE TRIGGER trg_movimiento_cuenta_fijo
    BEFORE UPDATE ON movimientos_cuenta
    FOR EACH ROW
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Un movimiento de cuenta no se edita: registra uno nuevo';
