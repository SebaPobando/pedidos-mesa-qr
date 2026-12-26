-- =============================================================================
-- Lucky Point — Quitar productos de un pedido de mesa
-- Migración incremental: se corre SOBRE la base que ya existe, DESPUÉS de
-- pedidos_mesa.sql y cobros_mesa.sql.
--
-- NO BORRA NADA y no toca ninguna fila: crea UNA tabla y un trigger. Se
-- puede correr dos veces.
--
-- Sin USE adentro: sirve igual en Railway. ⚠ EN RAILWAY: correr esto ANTES de
-- publicar el código que lo usa (Workbench conectado a Railway, `lucky_point_db`
-- seleccionada; File → Open SQL Script → el rayo).
--
-- En tu PC (PowerShell no soporta `<` para redirigir entrada):
--     mysql -u root -p --default-character-set=utf8mb4 -e "use lucky_point_db; source schema/quitar_productos.sql"
-- =============================================================================

SET NAMES utf8mb4;


-- =============================================================================
-- LA IDEA (pedido del dueño, 2026-12-11)
--
-- El admin puede sacar productos de un pedido que todavía no se paga: el
-- cliente se arrepintió, se ingresó de más, se acabó a la mitad. La línea
-- baja su cantidad (o desaparece) y el total del pedido se recalcula en la
-- misma transacción.
--
-- Igual que una cuenta anulada, queda REGISTRO de qué se quitó, cuánto valía,
-- quién lo quitó y por qué: sacar un producto de una cuenta que se cobró en
-- efectivo es la otra forma de quedarse con plata sin dejar rastro. Por eso
-- el nombre y el precio se copian acá: la línea del pedido puede borrarse.
-- =============================================================================

CREATE TABLE IF NOT EXISTS pedido_mesa_quitados (
    id                   BIGINT        NOT NULL AUTO_INCREMENT,
    pedido_id            BIGINT        NOT NULL,
    nombre_producto      VARCHAR(150)  NOT NULL COMMENT 'Copia: la línea puede haberse borrado',
    precio_unitario_clp  INT           NOT NULL COMMENT 'Copia del precio de la línea',
    cantidad             SMALLINT      NOT NULL,
    monto_clp            INT           NOT NULL COMMENT 'cantidad × precio: lo que bajó la cuenta',
    motivo               VARCHAR(160)  NOT NULL,
    quitado_por          BIGINT        NULL COMMENT 'usuarios.id del admin',
    created_at           DATETIME      NOT NULL COMMENT 'UTC',

    PRIMARY KEY (id),
    KEY ix_pedido_mesa_quitados_pedido (pedido_id),
    KEY ix_pedido_mesa_quitados_fecha (created_at),
    CONSTRAINT fk_pedido_mesa_quitados_pedido FOREIGN KEY (pedido_id) REFERENCES pedidos_mesa(id)
        ON DELETE CASCADE,
    CONSTRAINT fk_pedido_mesa_quitados_usuario FOREIGN KEY (quitado_por) REFERENCES usuarios(id),
    CONSTRAINT chk_pedido_mesa_quitados CHECK (cantidad > 0 AND precio_unitario_clp >= 0
                                               AND monto_clp >= 0 AND CHAR_LENGTH(TRIM(motivo)) > 0)
) ENGINE=InnoDB;

-- Lo quitado no se reescribe (mismo criterio que los cobros). Una sola
-- sentencia, sin BEGIN…END: carga igual en la consola, Workbench e
-- instalar_local.py.
DROP TRIGGER IF EXISTS trg_quitado_mesa_fijo;
CREATE TRIGGER trg_quitado_mesa_fijo
    BEFORE UPDATE ON pedido_mesa_quitados
    FOR EACH ROW
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Lo quitado de un pedido no se edita';
