-- =============================================================================
-- Lucky Point — El personal toma pedidos desde la barra
-- Migración incremental: se corre SOBRE la base que ya existe, DESPUÉS de
-- pedidos_mesa.sql.
--
-- NO BORRA NADA y no toca ninguna fila: agrega UNA columna a pedidos_mesa
-- (`tomado_por`). Los pedidos que ya existen quedan con NULL, que es lo que
-- son: pedidos del QR. Se puede correr dos veces: mira primero si ya está.
--
-- Sin USE adentro: sirve igual en Railway. ⚠ EN RAILWAY: correr esto ANTES de
-- publicar el código que lo usa (Workbench conectado a Railway, `lucky_point_db`
-- seleccionada; File → Open SQL Script → el rayo).
--
-- En tu PC (PowerShell no soporta `<` para redirigir entrada):
--     mysql -u root -p --default-character-set=utf8mb4 -e "use lucky_point_db; source schema/tomar_pedido.sql"
-- =============================================================================

SET NAMES utf8mb4;


-- =============================================================================
-- LA IDEA (pedido del dueño, 2026-12-10)
--
-- «No tenemos dónde ingresar los pedidos que tomamos en la mesa.» Desde
-- /barra/tomar el personal elige la mesa, usa la misma carta del QR y el
-- pedido cae a la barra como cualquier otro: «Recibido», con sonido, y en la
-- cuenta de esa mesa.
--
-- `tomado_por` dice quién lo ingresó (usuarios.id). NULL = lo pidió el
-- cliente con el QR. Con ON DELETE SET NULL: borrar una cuenta del personal
-- no borra ni bloquea sus pedidos (y el pedido pasaría a verse como del QR,
-- que es lo menos malo).
-- =============================================================================

SET @hay := (SELECT COUNT(*) FROM information_schema.columns
             WHERE table_schema = DATABASE() AND table_name = 'pedidos_mesa'
               AND column_name = 'tomado_por');
SET @sql := IF(@hay = 0,
    'ALTER TABLE pedidos_mesa
       ADD COLUMN tomado_por BIGINT NULL
       COMMENT ''usuarios.id de quien lo ingresó desde la barra; NULL = QR del cliente''
       AFTER cliente_nombre,
       ADD KEY ix_pedidos_mesa_tomado_por (tomado_por),
       ADD CONSTRAINT fk_pedidos_mesa_tomado_por FOREIGN KEY (tomado_por)
           REFERENCES usuarios(id) ON DELETE SET NULL',
    'DO 0');
PREPARE stmt FROM @sql;
EXECUTE stmt;
DEALLOCATE PREPARE stmt;
