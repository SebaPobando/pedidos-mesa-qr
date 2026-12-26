-- ==========================================================================
-- entregas_por_producto.sql — marcar entregado cada producto de la comanda
--
-- Dueño, 2026-12-16: «si la mesa tiene tres o cuatro cosas, poder darle
-- entregado a una y dos y que quede pendiente una», para saber en la barra
-- qué ya salió y qué no. El pedido sigue teniendo UN estado (recibido → en
-- preparación → listo → entregado) y la cuenta se sigue cobrando por pedido:
-- esto es solo la marca de cada línea, con quién y cuándo.
--
-- Migración incremental, DESPUÉS de editar_pedidos.sql. NO BORRA NADA: agrega
-- dos columnas a pedido_mesa_items. Se puede correr dos veces.
--
-- Sin USE adentro: sirve igual en Railway. ⚠ EN RAILWAY: correr esto ANTES de
-- publicar el código que lo usa (Workbench conectado a Railway, `lucky_point_db`
-- seleccionada; File → Open SQL Script → el rayo). Sin estas columnas, la
-- barra se cae al leer los pedidos.
-- ==========================================================================

SET @hay := (SELECT COUNT(*) FROM information_schema.columns
             WHERE table_schema = DATABASE() AND table_name = 'pedido_mesa_items'
               AND column_name = 'entregado_at');
SET @sql := IF(@hay = 0,
    'ALTER TABLE pedido_mesa_items
       ADD COLUMN entregado_at DATETIME NULL COMMENT ''UTC; NULL = falta entregar'',
       ADD COLUMN entregado_por BIGINT NULL COMMENT ''usuarios.id de quien lo marcó''',
    'DO 0');
PREPARE stmt FROM @sql;
EXECUTE stmt;
DEALLOCATE PREPARE stmt;
