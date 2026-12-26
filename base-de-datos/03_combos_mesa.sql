-- =============================================================================
-- Lucky Point — Pedir combos («Promos») desde la mesa
-- Migración incremental: se corre SOBRE la base que ya existe, DESPUÉS de
-- pedidos_mesa.sql y carta_combos.sql.
--
-- NO BORRA NADA y no toca ninguna fila: solo agrega tres columnas a
-- pedido_mesa_items, deja `producto_id` opcional y suma una regla (CHECK). Los
-- pedidos que ya existen quedan como «producto», que es lo que son. Se puede
-- correr dos veces: cada paso mira primero si ya está hecho.
--
-- Sin USE adentro, como las migraciones nuevas: así el mismo archivo sirve en
-- Railway. ⚠ EN RAILWAY: correr esto ANTES de publicar el código que lo usa
-- (Workbench conectado a la base de Railway, `lucky_point_db` seleccionada;
-- File → Open SQL Script → el rayo).
--
-- En tu PC (PowerShell no soporta `<` para redirigir entrada):
--     mysql -u root -p --default-character-set=utf8mb4 -e "use lucky_point_db; source schema/combos_mesa.sql"
-- =============================================================================

SET NAMES utf8mb4;


-- =============================================================================
-- LA IDEA (pedido del dueño, 2026-12-10)
--
-- Los combos de la carta («Promos», tabla carta_combos) también se piden desde
-- la mesa. Una línea del pedido ahora es de uno de dos TIPOS:
--
--   producto   lo de siempre: producto_id apunta a productos.
--   combo      combo_id apunta a carta_combos y producto_id va NULL.
--
-- Como ya se hace con el nombre y el precio (RS02), lo que TRAÍA el combo se
-- COPIA en `detalle` al pedir («1× Latte, 1× Brownie»): la barra prepara eso
-- aunque mañana se cambie el combo, y la cuenta dice lo que se sirvió.
--
-- `combo_id` va con ON DELETE SET NULL: el panel deja borrar combos, y borrar
-- uno no puede borrar pedidos ni quedar bloqueado por ellos. La línea conserva
-- nombre, precio y detalle copiados; solo pierde el enlace al combo.
-- =============================================================================


-- 1. El tipo de la línea. Todo lo que ya existe es «producto».
SET @hay := (SELECT COUNT(*) FROM information_schema.columns
             WHERE table_schema = DATABASE() AND table_name = 'pedido_mesa_items'
               AND column_name = 'tipo');
SET @sql := IF(@hay = 0,
    'ALTER TABLE pedido_mesa_items
       ADD COLUMN tipo ENUM(''producto'',''combo'') NOT NULL DEFAULT ''producto''
       COMMENT ''producto o combo («Promo»)'' AFTER pedido_id',
    'DO 0');
PREPARE stmt FROM @sql;
EXECUTE stmt;
DEALLOCATE PREPARE stmt;

-- 2. producto_id pasa a ser opcional (una línea de combo no tiene). Repetirlo
--    no cambia nada.
ALTER TABLE pedido_mesa_items MODIFY producto_id BIGINT NULL;

-- 3. El combo pedido.
SET @hay := (SELECT COUNT(*) FROM information_schema.columns
             WHERE table_schema = DATABASE() AND table_name = 'pedido_mesa_items'
               AND column_name = 'combo_id');
SET @sql := IF(@hay = 0,
    'ALTER TABLE pedido_mesa_items
       ADD COLUMN combo_id BIGINT NULL COMMENT ''carta_combos.id si tipo = combo''
       AFTER producto_id,
       ADD KEY ix_pedido_mesa_items_combo (combo_id),
       ADD CONSTRAINT fk_pedido_mesa_items_combo FOREIGN KEY (combo_id)
           REFERENCES carta_combos(id) ON DELETE SET NULL',
    'DO 0');
PREPARE stmt FROM @sql;
EXECUTE stmt;
DEALLOCATE PREPARE stmt;

-- 4. Lo que traía el combo, copiado al pedir.
SET @hay := (SELECT COUNT(*) FROM information_schema.columns
             WHERE table_schema = DATABASE() AND table_name = 'pedido_mesa_items'
               AND column_name = 'detalle');
SET @sql := IF(@hay = 0,
    'ALTER TABLE pedido_mesa_items
       ADD COLUMN detalle VARCHAR(255) NULL
       COMMENT ''Copia de lo que traía el combo: «1× Latte, 1× Brownie»''
       AFTER nombre_producto',
    'DO 0');
PREPARE stmt FROM @sql;
EXECUTE stmt;
DEALLOCATE PREPARE stmt;

-- 5. La regla, dicha por la base: una línea de producto tiene producto; una
--    de combo, no. (combo_id queda fuera del CHECK a propósito: MySQL no deja
--    un CHECK sobre una columna con ON DELETE SET NULL.)
SET @hay := (SELECT COUNT(*) FROM information_schema.table_constraints
             WHERE table_schema = DATABASE() AND table_name = 'pedido_mesa_items'
               AND constraint_name = 'chk_pedido_mesa_items_tipo');
SET @sql := IF(@hay = 0,
    'ALTER TABLE pedido_mesa_items
       ADD CONSTRAINT chk_pedido_mesa_items_tipo CHECK (
           (tipo = ''producto'' AND producto_id IS NOT NULL)
        OR (tipo = ''combo''    AND producto_id IS NULL))',
    'DO 0');
PREPARE stmt FROM @sql;
EXECUTE stmt;
DEALLOCATE PREPARE stmt;
