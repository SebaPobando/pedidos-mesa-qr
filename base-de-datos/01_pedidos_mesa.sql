-- =============================================================================
-- Lucky Point — Pedidos desde la mesa con QR
-- Migración incremental: se corre SOBRE la base que ya existe.
-- No borra nada, no toca ninguna tabla existente y se puede correr dos veces
-- (CREATE TABLE IF NOT EXISTS, y los triggers se recrean con DROP TRIGGER IF
-- EXISTS).
--
-- Sin USE adentro, como las migraciones nuevas: así el mismo archivo sirve en
-- Railway, donde la base se llama distinto.
--
-- ⚠ EN RAILWAY: correr esto ANTES de publicar el código que lo usa (Workbench
-- conectado a la base de Railway y seleccionada; File → Open SQL Script).
-- Crear triggers con el registro binario encendido pide privilegios de
-- administrador (o log_bin_trust_function_creators=1): con el usuario root
-- de Railway alcanza.
--
-- En tu PC (PowerShell no soporta `<` para redirigir entrada):
--     mysql -u root -p --default-character-set=utf8mb4 -e "use lucky_point_db; source schema/pedidos_mesa.sql"
-- o abrirlo en MySQL Workbench con File → Open SQL Script.
-- =============================================================================

SET NAMES utf8mb4;


-- =============================================================================
-- LA IDEA
--
-- Cada mesa del local tiene un QR pegado. El QR abre /mesa/<token>: la carta,
-- con el número de la mesa arriba. El cliente arma su pedido sin crear cuenta,
-- lo envía, y el pedido aparece en la pantalla de la barra. Se paga en la
-- caja, como siempre: este módulo NO cobra.
--
--   mesas               las mesas y el token de su QR
--   pedidos_mesa        un pedido enviado desde una mesa
--   pedido_mesa_items   lo que trae cada pedido, una fila por producto
--   pedido_mesa_estados el historial: cada cambio de estado, con hora y quién
--   ajustes             interruptores del local (pausar los pedidos)
--
-- Los nombres llevan «mesa» a propósito: `pedidos_shopify` y la ruta
-- /admin/pedidos ya son de la tienda, y un «pedidos» a secas iba a confundir.
-- =============================================================================


-- =============================================================================
-- MESAS
--
-- El token es lo que va dentro del QR. Es AZAR (secrets), no el número de la
-- mesa: con /mesa/4 cualquiera mandaría pedidos a la mesa 5 desde su casa
-- cambiando un dígito. Generar un QR nuevo cambia el token y deja inservible
-- el papel anterior (por si alguien se llevó uno o se publicó una foto).
--
-- No se borran: una mesa con pedidos se DESACTIVA. Borrarla rompería el
-- historial y los indicadores de esos pedidos.
-- =============================================================================

CREATE TABLE IF NOT EXISTS mesas (
    id          BIGINT       NOT NULL AUTO_INCREMENT,
    numero      SMALLINT     NOT NULL COMMENT 'El número que se ve en la mesa',
    nombre      VARCHAR(60)  NULL     COMMENT 'Opcional: «Ventana», «Sillones»',
    zona        VARCHAR(40)  NULL     COMMENT 'Salón, Terraza...',
    token       VARCHAR(24)  NOT NULL COMMENT 'Lo que lleva el QR. Azar, no correlativo',
    activa      BOOLEAN      NOT NULL DEFAULT TRUE COMMENT 'Desactivada = no recibe pedidos',
    created_at  DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT 'UTC',
    updated_at  DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,

    PRIMARY KEY (id),
    UNIQUE KEY uq_mesas_numero (numero),
    UNIQUE KEY uq_mesas_token (token),
    CONSTRAINT chk_mesas_numero CHECK (numero BETWEEN 1 AND 999)
) ENGINE=InnoDB;


-- =============================================================================
-- PEDIDOS_MESA
--
-- `codigo` es lo que se le muestra al cliente y se dice en voz alta en la
-- barra («¡M4-7KQX está listo!»). Es corto y sin letras ambiguas, pero NO es
-- secreto: por eso el seguimiento usa `clave`, que sí lo es. Quien tiene la
-- clave es quien hizo el pedido, y es lo único que permite cancelarlo.
--
-- El estado de preparación y el de pago van separados: un pedido puede estar
-- «entregado» y todavía sin pagar (se paga al irse), y mezclar las dos cosas
-- en una sola columna obligaría a inventar estados como «entregado_pagado».
--
-- `total_clp` repite lo que suman sus líneas. Es la ÚNICA desnormalización
-- de cálculo de esta migración y es a propósito: la barra y la cuenta de la
-- mesa lo leen a cada rato, y lo mantiene un trigger (trg_item_total), no la
-- aplicación, así que no se puede desincronizar por un olvido en el código.
-- =============================================================================

CREATE TABLE IF NOT EXISTS pedidos_mesa (
    id              BIGINT       NOT NULL AUTO_INCREMENT,
    codigo          VARCHAR(12)  NOT NULL COMMENT 'M4-7KQX: para mostrar y decir en voz alta',
    clave           VARCHAR(32)  NOT NULL COMMENT 'Secreta: la URL del seguimiento',
    mesa_id         BIGINT       NOT NULL,
    cliente_nombre  VARCHAR(40)  NULL     COMMENT 'Opcional: cómo llamarlo en la barra',
    estado          ENUM('recibido','en_preparacion','listo','entregado','cancelado','rechazado')
                                 NOT NULL DEFAULT 'recibido',
    motivo_rechazo  VARCHAR(160) NULL     COMMENT 'Obligatorio al rechazar (lo valida la app)',
    estado_pago     ENUM('pendiente','pagado') NOT NULL DEFAULT 'pendiente',
    total_clp       INT          NOT NULL DEFAULT 0 COMMENT 'Lo mantiene trg_item_total',
    created_at      DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT 'UTC',
    updated_at      DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,

    PRIMARY KEY (id),
    UNIQUE KEY uq_pedidos_mesa_codigo (codigo),
    UNIQUE KEY uq_pedidos_mesa_clave (clave),
    -- La barra pide «lo que está abierto, del más antiguo al más nuevo».
    KEY ix_pedidos_mesa_estado (estado, created_at),
    -- La cuenta de una mesa: sus pedidos entregados y sin pagar.
    KEY ix_pedidos_mesa_cuenta (mesa_id, estado_pago, estado),
    -- La barra, más adelante, preguntará «¿qué cambió desde la última vez?».
    KEY ix_pedidos_mesa_actualizado (updated_at),
    CONSTRAINT fk_pedidos_mesa_mesa FOREIGN KEY (mesa_id) REFERENCES mesas(id),
    CONSTRAINT chk_pedidos_mesa_total CHECK (total_clp >= 0)
) ENGINE=InnoDB;


-- =============================================================================
-- PEDIDO_MESA_ITEMS
--
-- El nombre y el precio del producto se COPIAN al pedir (RS02). Si mañana el
-- Latte sube a $4.200, el pedido de ayer tiene que seguir diciendo $3.800:
-- es lo que se cobró. Mismo criterio que el resto del proyecto («los datos
-- que decide una persona no se recalculan después»).
--
-- El producto se referencia igual (producto_id) para los indicadores
-- («productos más pedidos») aunque se renombre. ON DELETE RESTRICT: un
-- producto con pedidos no se borra, se marca no disponible.
-- =============================================================================

CREATE TABLE IF NOT EXISTS pedido_mesa_items (
    id                   BIGINT       NOT NULL AUTO_INCREMENT,
    pedido_id            BIGINT       NOT NULL,
    producto_id          BIGINT       NOT NULL,
    nombre_producto      VARCHAR(150) NOT NULL COMMENT 'Copia al momento de pedir',
    precio_unitario_clp  INT          NOT NULL COMMENT 'Copia al momento de pedir',
    cantidad             SMALLINT     NOT NULL,
    nota                 VARCHAR(120) NULL     COMMENT '«con leche de avena»',
    subtotal_clp         INT          NOT NULL DEFAULT 0 COMMENT 'Lo calcula trg_item_subtotal',

    PRIMARY KEY (id),
    KEY ix_pedido_mesa_items_pedido (pedido_id),
    KEY ix_pedido_mesa_items_producto (producto_id),
    CONSTRAINT fk_pedido_mesa_items_pedido FOREIGN KEY (pedido_id)
        REFERENCES pedidos_mesa(id) ON DELETE CASCADE,
    CONSTRAINT fk_pedido_mesa_items_producto FOREIGN KEY (producto_id)
        REFERENCES productos(id),
    CONSTRAINT chk_pedido_mesa_items_cantidad CHECK (cantidad BETWEEN 1 AND 20),
    CONSTRAINT chk_pedido_mesa_items_precio CHECK (precio_unitario_clp >= 0)
) ENGINE=InnoDB;


-- =============================================================================
-- PEDIDO_MESA_ESTADOS — el historial
--
-- Una fila por cada cambio de estado. NO la escribe la aplicación: la
-- escriben los triggers de abajo, así que no hay forma de cambiar un estado
-- sin dejar huella, ni siquiera con un UPDATE a mano desde Workbench.
--
-- `usuario_id` es el barista que hizo el cambio; NULL cuando fue el cliente
-- (crear o cancelar) o alguien desde la consola. De acá salen el tiempo de
-- preparación y los indicadores del panel.
-- =============================================================================

CREATE TABLE IF NOT EXISTS pedido_mesa_estados (
    id               BIGINT   NOT NULL AUTO_INCREMENT,
    pedido_id        BIGINT   NOT NULL,
    estado_anterior  ENUM('recibido','en_preparacion','listo','entregado','cancelado','rechazado') NULL,
    estado_nuevo     ENUM('recibido','en_preparacion','listo','entregado','cancelado','rechazado') NOT NULL,
    usuario_id       BIGINT   NULL COMMENT 'Quién lo cambió. NULL = el cliente',
    created_at       DATETIME NOT NULL COMMENT 'UTC',

    PRIMARY KEY (id),
    KEY ix_pedido_mesa_estados_pedido (pedido_id, created_at),
    CONSTRAINT fk_pedido_mesa_estados_pedido FOREIGN KEY (pedido_id)
        REFERENCES pedidos_mesa(id) ON DELETE CASCADE,
    CONSTRAINT fk_pedido_mesa_estados_usuario FOREIGN KEY (usuario_id)
        REFERENCES usuarios(id) ON DELETE SET NULL
) ENGINE=InnoDB;


-- =============================================================================
-- AJUSTES — interruptores del local
--
-- Clave → valor. Hoy hay uno solo: pausar los pedidos desde la mesa cuando el
-- local se llena (RF13). Una tabla y no una variable de entorno porque lo
-- cambia el admin desde el panel, en el momento, sin redesplegar.
-- =============================================================================

CREATE TABLE IF NOT EXISTS ajustes (
    clave       VARCHAR(60)  NOT NULL,
    valor       VARCHAR(255) NOT NULL,
    updated_at  DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (clave)
) ENGINE=InnoDB;

INSERT IGNORE INTO ajustes (clave, valor) VALUES ('pedidos_mesa_pausados', '0');


-- =============================================================================
-- TRIGGERS
--
-- Cada uno es UNA sola sentencia, sin BEGIN…END. No es casualidad: así no
-- hace falta DELIMITER, y el archivo se carga igual con la consola de mysql,
-- con Workbench y con schema/instalar_local.py (que parte por «;»).
-- =============================================================================

-- El subtotal de cada línea lo calcula la base, no la aplicación.
DROP TRIGGER IF EXISTS trg_item_subtotal;
CREATE TRIGGER trg_item_subtotal
    BEFORE INSERT ON pedido_mesa_items
    FOR EACH ROW
    SET NEW.subtotal_clp = NEW.cantidad * NEW.precio_unitario_clp;

-- Y cada línea nueva suma al total del pedido. Las líneas no se editan ni se
-- borran una vez enviado el pedido, así que basta con el INSERT.
--
-- updated_at va explícito en UTC: el ON UPDATE CURRENT_TIMESTAMP de la tabla
-- usa la hora del servidor, que en Railway es UTC pero en un MySQL de
-- Windows es la de Chile. Mismo criterio en todos los UPDATE del modelo.
DROP TRIGGER IF EXISTS trg_item_total;
CREATE TRIGGER trg_item_total
    AFTER INSERT ON pedido_mesa_items
    FOR EACH ROW
    UPDATE pedidos_mesa
       SET total_clp  = total_clp + NEW.subtotal_clp,
           updated_at = UTC_TIMESTAMP()
     WHERE id = NEW.pedido_id;

-- El primer registro del historial: el pedido llegó.
DROP TRIGGER IF EXISTS trg_pedido_creado;
CREATE TRIGGER trg_pedido_creado
    AFTER INSERT ON pedidos_mesa
    FOR EACH ROW
    INSERT INTO pedido_mesa_estados (pedido_id, estado_anterior, estado_nuevo, usuario_id, created_at)
    VALUES (NEW.id, NULL, NEW.estado, NULL, UTC_TIMESTAMP());

-- Cada cambio de estado deja su fila. El «quién» llega en la variable de
-- sesión @lp_usuario_id, que el modelo fija dentro de la misma transacción
-- (cada transacción abre su propia conexión, así que no se arrastra de una a
-- otra). Si nadie la fijó —un UPDATE a mano—, queda NULL y la fila igual se
-- escribe. Los UPDATE que no tocan el estado (el total, el pago) no anotan.
DROP TRIGGER IF EXISTS trg_pedido_historial;
CREATE TRIGGER trg_pedido_historial
    AFTER UPDATE ON pedidos_mesa
    FOR EACH ROW
    INSERT INTO pedido_mesa_estados (pedido_id, estado_anterior, estado_nuevo, usuario_id, created_at)
    SELECT NEW.id, OLD.estado, NEW.estado, @lp_usuario_id, UTC_TIMESTAMP()
      FROM DUAL
     WHERE NOT (OLD.estado <=> NEW.estado);
