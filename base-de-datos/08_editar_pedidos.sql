-- =============================================================================
-- Lucky Point — Editar los pedidos de una mesa
-- Migración incremental: se corre SOBRE la base que ya existe, DESPUÉS de
-- quitar_productos.sql.
--
-- NO BORRA NADA. Crea una tabla (el historial de ediciones). Se puede correr
-- dos veces.
--
-- Sin USE adentro: sirve igual en Railway. ⚠ EN RAILWAY: correr esto ANTES de
-- publicar el código que lo usa (Workbench conectado a Railway, `lucky_point_db`
-- seleccionada; File → Open SQL Script → el rayo).
--
-- En tu PC:
--     mysql -u root -p --default-character-set=utf8mb4 -e "use lucky_point_db; source schema/editar_pedidos.sql"
-- o con el venv activado:   python schema/instalar_local.py
-- =============================================================================

SET NAMES utf8mb4;


-- =============================================================================
-- LA IDEA (pedido del dueño, 2026-12-12)
--
-- «No podemos editar los pedidos de una mesa.» Desde ahora el barista y el
-- admin pueden, en un mismo guardado: cambiar cantidades o sacar productos,
-- cambiar la nota, agregar productos (cambiar uno por otro = sacar + agregar)
-- y pasar el pedido a otra mesa. Mientras no se haya cobrado.
--
--   · Lo que se saca va a pedido_mesa_quitados (con motivo), como antes.
--   · Cada guardado deja UNA fila acá: qué cambió, en palabras, y quién.
--     El cliente ve el pedido como quedó; el personal ve además el historial.
--   · Si el pedido ya está listo o entregado, lo agregado sale como pedido
--     APARTE de la misma mesa: así la barra lo ve llegar y lo prepara.
-- =============================================================================

CREATE TABLE IF NOT EXISTS pedido_mesa_ediciones (
    id           BIGINT        NOT NULL AUTO_INCREMENT,
    pedido_id    BIGINT        NOT NULL,
    resumen      VARCHAR(600)  NOT NULL COMMENT 'Qué cambió, en palabras: «Latte 2 → 1; se agregó 1× Brownie»',
    motivo       VARCHAR(160)  NULL     COMMENT 'Obligatorio si se sacó algo',
    hecho_por    BIGINT        NULL,
    created_at   DATETIME      NOT NULL COMMENT 'UTC',

    PRIMARY KEY (id),
    KEY ix_pedido_mesa_ediciones_pedido (pedido_id, id),
    CONSTRAINT fk_pedido_mesa_ediciones_pedido FOREIGN KEY (pedido_id) REFERENCES pedidos_mesa(id) ON DELETE CASCADE,
    CONSTRAINT fk_pedido_mesa_ediciones_usuario FOREIGN KEY (hecho_por) REFERENCES usuarios(id) ON DELETE SET NULL,
    CONSTRAINT chk_pedido_mesa_ediciones CHECK (CHAR_LENGTH(TRIM(resumen)) > 0)
) ENGINE=InnoDB;


-- Lo que pasó no se reescribe (mismo criterio que los cobros y lo quitado).
DROP TRIGGER IF EXISTS trg_edicion_mesa_fija;
CREATE TRIGGER trg_edicion_mesa_fija
    BEFORE UPDATE ON pedido_mesa_ediciones
    FOR EACH ROW
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'El historial de un pedido no se edita';
