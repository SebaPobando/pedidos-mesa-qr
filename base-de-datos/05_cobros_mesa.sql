-- =============================================================================
-- Lucky Point — Lo que se cobró y lo que se anuló en las mesas
-- Migración incremental: se corre SOBRE la base que ya existe, DESPUÉS de
-- pedidos_mesa.sql, cuenta_mesa.sql y tomar_pedido.sql.
--
-- NO BORRA NADA. Crea tres tablas y a `pedidos_mesa` le agrega dos columnas,
-- un estado de pago («anulado») y dos CHECK. Los pedidos que ya existen no
-- cambian: los pagados de antes quedan pagados y sin cobro asociado, porque
-- de esos cobros no se guardó nada (justo lo que arregla esta migración).
-- Se puede correr dos veces: cada paso mira primero si ya está hecho.
--
-- Sin USE adentro: sirve igual en Railway. ⚠ EN RAILWAY: correr esto ANTES de
-- publicar el código que lo usa (Workbench conectado a Railway, `lucky_point_db`
-- seleccionada; File → Open SQL Script → el rayo). Crea triggers: con el
-- usuario root de Railway alcanza, igual que con pedidos_mesa.sql.
--
-- En tu PC (PowerShell no soporta `<` para redirigir entrada):
--     mysql -u root -p --default-character-set=utf8mb4 -e "use lucky_point_db; source schema/cobros_mesa.sql"
-- o con el venv activado:   python schema/instalar_local.py
-- =============================================================================

SET NAMES utf8mb4;


-- =============================================================================
-- LA IDEA (pedido del dueño, 2026-12-11)
--
-- Quieren dejar de pagar Fudo. Para eso la app tiene que GUARDAR lo que se
-- cobró: hasta ahora «Pagado» en /barra/cuentas solo cambiaba un estado y no
-- quedaba ni el monto, ni la forma de pago, ni la propina, ni quién cobró.
-- Con eso no hay cierre de caja posible.
--
-- Y una cuenta que nadie paga (la mesa se fue, se ingresó mal) tiene que
-- poder salir de la mesa: si no, el grupo que se sienta después la hereda.
-- El dueño decidió que se ANULA con motivo, no que se borra: borrar dejaría
-- que alguien cobre en efectivo, borre la cuenta y no quede rastro.
--
--   cobros_mesa          un cobro: lo consumido, la propina y quién cobró
--   cobro_mesa_pagos     cómo se pagó: una fila por medio (dividir la cuenta)
--   anulaciones_mesa     una cuenta que no se pagó: monto, motivo y quién
--
-- Un cobro y una anulación NO SE EDITAN (lo impiden los triggers de abajo).
-- Si un cobro se registró mal, eso se arregla con un movimiento nuevo y no
-- reescribiendo el viejo: la caja de ayer no puede cambiar hoy en silencio.
-- =============================================================================


-- =============================================================================
-- COBROS_MESA
--
-- `subtotal_clp` es lo consumido: la suma de los pedidos cobrados, calculada
-- por la base al momento de cobrar (nunca lo que mandó el navegador).
-- `propina_clp` va aparte porque no es venta del local: es del personal.
-- `total_clp` es lo que efectivamente entró y lo calcula la base.
-- =============================================================================

CREATE TABLE IF NOT EXISTS cobros_mesa (
    id            BIGINT    NOT NULL AUTO_INCREMENT,
    mesa_id       BIGINT    NOT NULL,
    subtotal_clp  INT       NOT NULL COMMENT 'Lo consumido: suma de los pedidos cobrados',
    propina_clp   INT       NOT NULL DEFAULT 0,
    total_clp     INT AS (subtotal_clp + propina_clp) STORED COMMENT 'Lo que se recibió',
    cobrado_por   BIGINT    NULL     COMMENT 'usuarios.id de quien cobró',
    created_at    DATETIME  NOT NULL COMMENT 'UTC',

    PRIMARY KEY (id),
    -- La caja del día pregunta «los cobros entre tal y tal hora».
    KEY ix_cobros_mesa_fecha (created_at),
    KEY ix_cobros_mesa_mesa (mesa_id, created_at),
    CONSTRAINT fk_cobros_mesa_mesa FOREIGN KEY (mesa_id) REFERENCES mesas(id),
    -- RESTRICT y no SET NULL: un cobro sin cajero es justo lo que no queremos
    -- ver en una caja. Al personal se le bloquea la cuenta, no se le borra.
    CONSTRAINT fk_cobros_mesa_usuario FOREIGN KEY (cobrado_por) REFERENCES usuarios(id),
    CONSTRAINT chk_cobros_mesa_montos CHECK (subtotal_clp > 0 AND propina_clp >= 0)
) ENGINE=InnoDB;


-- =============================================================================
-- COBRO_MESA_PAGOS
--
-- Una fila por medio de pago. Lo normal es UNA; dos o más cuando la mesa
-- divide (una parte con tarjeta, otra en efectivo). Que sumen el total del
-- cobro lo exige la aplicación dentro de la misma transacción.
-- =============================================================================

CREATE TABLE IF NOT EXISTS cobro_mesa_pagos (
    id          BIGINT  NOT NULL AUTO_INCREMENT,
    cobro_id    BIGINT  NOT NULL,
    forma_pago  ENUM('efectivo','tarjeta','transferencia') NOT NULL,
    monto_clp   INT     NOT NULL,

    PRIMARY KEY (id),
    KEY ix_cobro_mesa_pagos_cobro (cobro_id),
    CONSTRAINT fk_cobro_mesa_pagos_cobro FOREIGN KEY (cobro_id) REFERENCES cobros_mesa(id),
    CONSTRAINT chk_cobro_mesa_pagos_monto CHECK (monto_clp > 0)
) ENGINE=InnoDB;


-- =============================================================================
-- ANULACIONES_MESA
--
-- Una cuenta que salió de la mesa SIN pagarse. Solo la hace un admin, y el
-- motivo es obligatorio (lo valida la app; acá basta con que no esté vacío).
-- =============================================================================

CREATE TABLE IF NOT EXISTS anulaciones_mesa (
    id           BIGINT        NOT NULL AUTO_INCREMENT,
    mesa_id      BIGINT        NOT NULL,
    total_clp    INT           NOT NULL COMMENT 'Lo que se dejó de cobrar',
    motivo       VARCHAR(160)  NOT NULL,
    anulado_por  BIGINT        NULL     COMMENT 'usuarios.id del admin',
    created_at   DATETIME      NOT NULL COMMENT 'UTC',

    PRIMARY KEY (id),
    KEY ix_anulaciones_mesa_fecha (created_at),
    CONSTRAINT fk_anulaciones_mesa_mesa FOREIGN KEY (mesa_id) REFERENCES mesas(id),
    CONSTRAINT fk_anulaciones_mesa_usuario FOREIGN KEY (anulado_por) REFERENCES usuarios(id),
    CONSTRAINT chk_anulaciones_mesa CHECK (total_clp > 0 AND CHAR_LENGTH(TRIM(motivo)) > 0)
) ENGINE=InnoDB;


-- =============================================================================
-- PEDIDOS_MESA: el pedido sabe con qué cobro se pagó o con qué anulación salió
-- =============================================================================

-- «anulado» se suma a los estados de pago. MODIFY es idempotente.
ALTER TABLE pedidos_mesa
    MODIFY COLUMN estado_pago ENUM('pendiente','pagado','anulado') NOT NULL DEFAULT 'pendiente';

SET @hay := (SELECT COUNT(*) FROM information_schema.columns
             WHERE table_schema = DATABASE() AND table_name = 'pedidos_mesa'
               AND column_name = 'cobro_id');
SET @sql := IF(@hay = 0,
    'ALTER TABLE pedidos_mesa
       ADD COLUMN cobro_id BIGINT NULL
       COMMENT ''cobros_mesa.id con que se pagó; NULL en los pagados antes de 2026-12-11''
       AFTER estado_pago,
       ADD COLUMN anulacion_id BIGINT NULL
       COMMENT ''anulaciones_mesa.id si la cuenta se anuló''
       AFTER cobro_id,
       ADD KEY ix_pedidos_mesa_cobro (cobro_id),
       ADD KEY ix_pedidos_mesa_anulacion (anulacion_id),
       ADD CONSTRAINT fk_pedidos_mesa_cobro FOREIGN KEY (cobro_id) REFERENCES cobros_mesa(id),
       ADD CONSTRAINT fk_pedidos_mesa_anulacion FOREIGN KEY (anulacion_id) REFERENCES anulaciones_mesa(id)',
    'DO 0');
PREPARE stmt FROM @sql;
EXECUTE stmt;
DEALLOCATE PREPARE stmt;

-- Que la base no deje estados que no calzan: un pedido con cobro tiene que
-- estar pagado, y un pedido anulado tiene que decir con qué anulación. (Un
-- pagado SIN cobro sí se permite: son los de antes de esta migración.)
SET @hay := (SELECT COUNT(*) FROM information_schema.table_constraints
             WHERE table_schema = DATABASE() AND table_name = 'pedidos_mesa'
               AND constraint_name = 'chk_pedidos_mesa_cobro');
SET @sql := IF(@hay = 0,
    'ALTER TABLE pedidos_mesa
       ADD CONSTRAINT chk_pedidos_mesa_cobro CHECK (cobro_id IS NULL OR estado_pago = ''pagado''),
       ADD CONSTRAINT chk_pedidos_mesa_anulacion CHECK ((estado_pago = ''anulado'') = (anulacion_id IS NOT NULL))',
    'DO 0');
PREPARE stmt FROM @sql;
EXECUTE stmt;
DEALLOCATE PREPARE stmt;


-- =============================================================================
-- TRIGGERS: lo cobrado no se reescribe
--
-- Una sola sentencia cada uno, sin BEGIN…END (mismo criterio que
-- pedidos_mesa.sql: no hace falta DELIMITER y carga igual en la consola, en
-- Workbench y con instalar_local.py). Bloquean el UPDATE, también el que se
-- haga a mano desde Workbench. El DELETE no se bloquea: limpiar datos de
-- prueba lo necesita, y borrar a mano en producción ya es otra conversación.
-- =============================================================================

DROP TRIGGER IF EXISTS trg_cobro_mesa_fijo;
CREATE TRIGGER trg_cobro_mesa_fijo
    BEFORE UPDATE ON cobros_mesa
    FOR EACH ROW
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Un cobro no se edita: registra uno nuevo';

DROP TRIGGER IF EXISTS trg_cobro_mesa_pago_fijo;
CREATE TRIGGER trg_cobro_mesa_pago_fijo
    BEFORE UPDATE ON cobro_mesa_pagos
    FOR EACH ROW
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Un pago de un cobro no se edita';

DROP TRIGGER IF EXISTS trg_anulacion_mesa_fija;
CREATE TRIGGER trg_anulacion_mesa_fija
    BEFORE UPDATE ON anulaciones_mesa
    FOR EACH ROW
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Una anulacion no se edita';
