-- =============================================================================
-- Lucky Point — Pedir la cuenta y llamar al barista desde la mesa
-- Migración incremental: se corre SOBRE la base que ya existe, DESPUÉS de
-- pedidos_mesa.sql. No borra nada, no toca ninguna tabla existente y se puede
-- correr dos veces (CREATE TABLE IF NOT EXISTS).
--
-- Sin USE adentro, como las migraciones nuevas: así el mismo archivo sirve en
-- Railway, donde la base se llama distinto.
--
-- ⚠ EN RAILWAY: correr esto ANTES de publicar el código que lo usa (Workbench
-- conectado a la base de Railway y seleccionada; File → Open SQL Script). Sin
-- triggers ni funciones: no pide privilegios especiales.
--
-- En tu PC (PowerShell no soporta `<` para redirigir entrada):
--     mysql -u root -p --default-character-set=utf8mb4 -e "use lucky_point_db; source schema/cuenta_mesa.sql"
-- o abrirlo en MySQL Workbench con File → Open SQL Script.
-- =============================================================================

SET NAMES utf8mb4;


-- =============================================================================
-- LA IDEA (pedido del dueño, 2026-12-10)
--
-- Desde la carta del QR, el cliente toca «Pedir la cuenta». Ve lo que la mesa
-- tiene por pagar, dice cómo va a pagar, si agrega la propina sugerida del
-- 10 % y si pagan por separado, y eso le llega a la barra con sonido: el
-- barista va a la mesa con la cuenta (y la máquina, si es con tarjeta).
--
-- El módulo sigue SIN cobrar: esto es un aviso con los datos para cobrar.
-- «Pagado» en /barra/cuentas es lo que marca los pedidos y cierra el aviso.
--
-- Estados: pendiente (sonando en la barra) → en_camino (un barista tocó
-- «Voy») → cerrada (se marcó pagado, o la barra cerró el aviso a mano).
-- =============================================================================

CREATE TABLE IF NOT EXISTS solicitudes_cuenta (
    id            BIGINT    NOT NULL AUTO_INCREMENT,
    mesa_id       BIGINT    NOT NULL,
    forma_pago    ENUM('efectivo','tarjeta','transferencia') NOT NULL,
    con_propina   BOOLEAN   NOT NULL DEFAULT FALSE COMMENT 'Aceptó la propina sugerida del 10 %',
    por_separado  BOOLEAN   NOT NULL DEFAULT FALSE COMMENT 'La mesa quiere dividir la cuenta',
    -- Lo que el cliente VIO al pedirla. La barra cobra con la cuenta viva de
    -- /barra/cuentas; esto queda como huella de lo que se le mostró.
    total_clp     INT       NOT NULL DEFAULT 0 COMMENT 'Sin propina',
    propina_clp   INT       NOT NULL DEFAULT 0,
    estado        ENUM('pendiente','en_camino','cerrada') NOT NULL DEFAULT 'pendiente',
    -- Una sola solicitud ABIERTA por mesa, y que lo diga la base: dos
    -- teléfonos que piden la cuenta a la vez no dejan dos avisos sonando.
    -- Las cerradas valen NULL, y en un UNIQUE los NULL no chocan entre sí.
    abierta_mesa  BIGINT AS (IF(estado = 'cerrada', NULL, mesa_id)) STORED,
    pedida_at     DATETIME  NOT NULL COMMENT 'UTC. Se renueva si la vuelven a pedir',
    atendida_at   DATETIME  NULL     COMMENT 'UTC. Cuándo tocaron «Voy»',
    atendida_por  BIGINT    NULL     COMMENT 'usuarios.id de quien tocó «Voy»',
    cerrada_at    DATETIME  NULL     COMMENT 'UTC',
    created_at    DATETIME  NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT 'UTC',
    updated_at    DATETIME  NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,

    PRIMARY KEY (id),
    UNIQUE KEY uq_solicitudes_cuenta_abierta (abierta_mesa),
    KEY ix_solicitudes_cuenta_mesa (mesa_id, estado),
    KEY ix_solicitudes_cuenta_estado (estado, pedida_at),
    CONSTRAINT fk_solicitudes_cuenta_mesa FOREIGN KEY (mesa_id) REFERENCES mesas(id),
    CONSTRAINT fk_solicitudes_cuenta_usuario FOREIGN KEY (atendida_por) REFERENCES usuarios(id)
        ON DELETE SET NULL,
    CONSTRAINT chk_solicitudes_cuenta_montos CHECK (total_clp >= 0 AND propina_clp >= 0)
) ENGINE=InnoDB;


-- =============================================================================
-- LLAMADAS_MESA — «Llamar al barista» (pedido del dueño, 2026-12-10)
--
-- Un botón en la carta del QR: el cliente lo toca y en la barra suena
-- «Mesa 4 te llama» hasta que alguien toca «Voy». Sin texto ni motivo: es un
-- timbre, y escribir en el celular para llamar a alguien es más lento que
-- levantar la mano.
--
-- Igual que la cuenta: una sola llamada pendiente por mesa (UNIQUE sobre la
-- columna generada; las atendidas valen NULL y no chocan). Tocar el botón
-- cinco veces seguidas es UNA llamada.
-- =============================================================================

CREATE TABLE IF NOT EXISTS llamadas_mesa (
    id            BIGINT    NOT NULL AUTO_INCREMENT,
    mesa_id       BIGINT    NOT NULL,
    estado        ENUM('pendiente','atendida') NOT NULL DEFAULT 'pendiente',
    pendiente_mesa BIGINT AS (IF(estado = 'pendiente', mesa_id, NULL)) STORED,
    pedida_at     DATETIME  NOT NULL COMMENT 'UTC. Se renueva si vuelven a llamar pasado un rato',
    atendida_at   DATETIME  NULL     COMMENT 'UTC. Cuándo tocaron «Voy»',
    atendida_por  BIGINT    NULL     COMMENT 'usuarios.id de quien tocó «Voy»',
    created_at    DATETIME  NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT 'UTC',
    updated_at    DATETIME  NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,

    PRIMARY KEY (id),
    UNIQUE KEY uq_llamadas_mesa_pendiente (pendiente_mesa),
    KEY ix_llamadas_mesa_mesa (mesa_id, estado, atendida_at),
    CONSTRAINT fk_llamadas_mesa_mesa FOREIGN KEY (mesa_id) REFERENCES mesas(id),
    CONSTRAINT fk_llamadas_mesa_usuario FOREIGN KEY (atendida_por) REFERENCES usuarios(id)
        ON DELETE SET NULL
) ENGINE=InnoDB;
