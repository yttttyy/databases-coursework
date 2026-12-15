-- =====================================================================
--  AUTO SERVICE DATABASE  —  Homework 3: NORMALIZATION
--  DBMS: Oracle (LiveSQL)
--
--  Run order: hw1_autoservice.sql -> hw2_autoservice.sql -> this file.
--  The schema is normalized "live" with ALTER TABLE, and the existing
--  data is migrated into the new tables, nothing is lost.
-- =====================================================================
--
--  ANALYSIS OF THE HW1/HW2 SCHEMA
--
--  1NF (atomic values, no repeating groups, a primary key)
--      All columns hold one value, every table has a PK  -> OK.
--      BUT: one order = one service. A car that comes in for an oil
--      change + tire change needs TWO orders with the same car, date
--      and status copied -> a hidden repeating group.
--
--  2NF (no non-key column depends on PART of a composite key)
--      All HW1 keys are single-column, so 2NF holds formally.
--      After the split below ORDER_ITEMS gets a composite key
--      (order_id, service_id): hours/mechanic/cost depend on the whole
--      key, while service_name depends only on service_id and therefore
--      stays in SERVICES.
--
--  3NF (no transitive dependencies: non-key -> non-key)
--      CARS:      car_id -> model -> make.  "Golf" always means
--                 "Volkswagen"; the make is repeated for every Golf and
--                 can be mistyped ("Volkswagen" / "VW").
--      MECHANICS: specialization is free text repeated for many
--                 mechanics; renaming it = updating many rows
--                 (update anomaly), typos create "new" specializations.
--      ORDERS:    total_cost = hours_spent * mechanic.hourly_rate,
--                 it belongs to the line of work, not to the order.
--
--  RESULT
--      ORDERS  (order_id, car_id, order_date, status)        -- header
--      ORDER_ITEMS (order_id, service_id, mechanic_id,
--                   hours_spent, line_cost)                   -- lines
--      CAR_MODELS (model_id, make, model)    CARS.model_id -> CAR_MODELS
--      SPECIALIZATIONS (specialization_id, name)
--                                            MECHANICS.specialization_id -> ...
--
--  line_cost is kept as a stored column on purpose: the mechanic's rate
--  can be raised next year, but an old invoice must keep its old price.
--  It is "frozen" at the moment of the work (filled by a trigger in HW4).
-- =====================================================================


-- ---------------------------------------------------------------------
-- 0. CLEANUP of HW3 sequences (tables are dropped by hw1)
-- ---------------------------------------------------------------------
BEGIN
  FOR s IN (SELECT sequence_name FROM user_sequences
            WHERE sequence_name IN ('SEQ_CAR_MODELS','SEQ_SPECIALIZATIONS')) LOOP
    EXECUTE IMMEDIATE 'DROP SEQUENCE ' || s.sequence_name;
  END LOOP;
END;
/

CREATE SEQUENCE seq_car_models      START WITH 1 INCREMENT BY 1 NOCACHE;
CREATE SEQUENCE seq_specializations START WITH 1 INCREMENT BY 1 NOCACHE;


-- =====================================================================
-- STEP 1. CARS -> CARS + CAR_MODELS   (removes car_id -> model -> make)
-- =====================================================================
CREATE TABLE car_models (
  model_id  NUMBER       DEFAULT seq_car_models.NEXTVAL
                         CONSTRAINT pk_car_models PRIMARY KEY,
  make      VARCHAR2(30) NOT NULL,
  model     VARCHAR2(30) NOT NULL,
  CONSTRAINT uq_car_models UNIQUE (make, model)
);

-- move every distinct make/model pair into the new table
INSERT INTO car_models (make, model)
SELECT DISTINCT make, model FROM cars;

-- link cars to the models
ALTER TABLE cars ADD (model_id NUMBER);

UPDATE cars c
SET    c.model_id = (SELECT cm.model_id
                     FROM   car_models cm
                     WHERE  cm.make = c.make AND cm.model = c.model);

ALTER TABLE cars MODIFY (model_id NOT NULL);
ALTER TABLE cars ADD CONSTRAINT fk_cars_model
  FOREIGN KEY (model_id) REFERENCES car_models (model_id);
CREATE INDEX idx_cars_model ON cars (model_id);       -- FK index (see HW2)

-- the old columns are now redundant
ALTER TABLE cars DROP (make, model);


-- =====================================================================
-- STEP 2. MECHANICS -> MECHANICS + SPECIALIZATIONS
-- =====================================================================
CREATE TABLE specializations (
  specialization_id NUMBER       DEFAULT seq_specializations.NEXTVAL
                                 CONSTRAINT pk_specializations PRIMARY KEY,
  name              VARCHAR2(50) NOT NULL CONSTRAINT uq_spec_name UNIQUE
);

INSERT INTO specializations (name)
SELECT DISTINCT specialization FROM mechanics WHERE specialization IS NOT NULL;

ALTER TABLE mechanics ADD (specialization_id NUMBER);

UPDATE mechanics m
SET    m.specialization_id = (SELECT s.specialization_id
                              FROM   specializations s
                              WHERE  s.name = m.specialization);

ALTER TABLE mechanics ADD CONSTRAINT fk_mech_spec
  FOREIGN KEY (specialization_id) REFERENCES specializations (specialization_id);
CREATE INDEX idx_mech_spec ON mechanics (specialization_id);

ALTER TABLE mechanics DROP (specialization);


-- =====================================================================
-- STEP 3. ORDERS -> ORDERS (header) + ORDER_ITEMS (lines)
--         One order can now contain any number of services,
--         each done by its own mechanic.
-- =====================================================================
CREATE TABLE order_items (
  order_id    NUMBER       NOT NULL
              CONSTRAINT fk_items_order    REFERENCES orders (order_id) ON DELETE CASCADE,
  service_id  NUMBER       NOT NULL
              CONSTRAINT fk_items_service  REFERENCES services (service_id),
  mechanic_id NUMBER       NOT NULL
              CONSTRAINT fk_items_mechanic REFERENCES mechanics (mechanic_id),
  hours_spent NUMBER(5,2)  CONSTRAINT ck_items_hours CHECK (hours_spent >= 0),
  line_cost   NUMBER(10,2) CONSTRAINT ck_items_cost  CHECK (line_cost >= 0),
  CONSTRAINT pk_order_items PRIMARY KEY (order_id, service_id)
);
-- ON DELETE CASCADE: lines are a part of the order and make no sense
-- without it. Clients/cars/mechanics keep the default (RESTRICT), so the
-- repair history cannot be deleted by accident.

-- PK (order_id, service_id) already indexes order_id; index the other FKs
CREATE INDEX idx_items_service  ON order_items (service_id);
CREATE INDEX idx_items_mechanic ON order_items (mechanic_id);

-- migrate: every old order becomes an order with one line
INSERT INTO order_items (order_id, service_id, mechanic_id, hours_spent, line_cost)
SELECT order_id, service_id, mechanic_id, hours_spent, total_cost
FROM   orders;

-- remove the moved columns from the header
-- (CASCADE CONSTRAINTS also drops the old FKs/CHECKs on these columns)
ALTER TABLE orders DROP (service_id, mechanic_id, hours_spent, total_cost)
  CASCADE CONSTRAINTS;

COMMIT;


-- =====================================================================
-- STEP 4. VIEWS FROM HW2 ARE INVALID NOW (their columns moved) — rebuild
-- =====================================================================

-- one row per line of work
CREATE OR REPLACE VIEW v_order_details AS
SELECT o.order_id,
       o.order_date,
       cl.first_name || ' ' || cl.last_name AS client_name,
       cl.phone                             AS client_phone,
       cm.make || ' ' || cm.model           AS car,
       c.plate_number,
       s.service_name,
       m.first_name || ' ' || m.last_name   AS mechanic,
       o.status,
       oi.hours_spent,
       oi.line_cost
FROM   orders      o
JOIN   order_items oi ON oi.order_id    = o.order_id
JOIN   services    s  ON s.service_id   = oi.service_id
JOIN   mechanics   m  ON m.mechanic_id  = oi.mechanic_id
JOIN   cars        c  ON c.car_id       = o.car_id
JOIN   car_models  cm ON cm.model_id    = c.model_id
JOIN   clients     cl ON cl.client_id   = c.client_id;

-- one row per order, with the total (the total is CALCULATED, not stored)
CREATE OR REPLACE VIEW v_order_totals AS
SELECT o.order_id,
       o.order_date,
       o.status,
       c.plate_number,
       COUNT(oi.service_id)       AS services_count,
       NVL(SUM(oi.line_cost), 0)  AS total_eur
FROM   orders o
JOIN   cars   c       ON c.car_id    = o.car_id
LEFT JOIN order_items oi ON oi.order_id = o.order_id
GROUP  BY o.order_id, o.order_date, o.status, c.plate_number;

CREATE OR REPLACE VIEW v_mechanic_revenue AS
SELECT m.mechanic_id,
       m.first_name || ' ' || m.last_name AS mechanic,
       sp.name                            AS specialization,
       COUNT(oi.order_id)                 AS jobs_done,
       NVL(SUM(oi.hours_spent), 0)        AS hours_worked,
       NVL(SUM(oi.line_cost), 0)          AS revenue_eur
FROM   mechanics m
LEFT JOIN specializations sp ON sp.specialization_id = m.specialization_id
LEFT JOIN (SELECT i.order_id, i.mechanic_id, i.hours_spent, i.line_cost
           FROM   order_items i
           JOIN   orders o ON o.order_id = i.order_id
           WHERE  o.status = 'DONE') oi            -- finished work only
       ON oi.mechanic_id = m.mechanic_id
GROUP  BY m.mechanic_id, m.first_name, m.last_name, sp.name;


-- =====================================================================
-- STEP 5. DEMO — what the new structure allows
-- =====================================================================

-- One visit, three services, two mechanics: impossible in HW1 without
-- duplicating the order. line_cost is still calculated by hand here
-- (hours * rate); HW4 moves this into a trigger.
INSERT INTO orders (order_id, car_id, order_date, status)
VALUES (seq_orders.NEXTVAL, 1, DATE '2026-12-01', 'IN_PROGRESS');

INSERT INTO order_items (order_id, service_id, mechanic_id, hours_spent, line_cost)
VALUES (seq_orders.CURRVAL, 4, 3, 1.0,
        1.0 * (SELECT hourly_rate FROM mechanics WHERE mechanic_id = 3));   -- tire change

INSERT INTO order_items (order_id, service_id, mechanic_id, hours_spent, line_cost)
VALUES (seq_orders.CURRVAL, 5, 3, 1.0,
        1.0 * (SELECT hourly_rate FROM mechanics WHERE mechanic_id = 3));   -- wheel alignment

INSERT INTO order_items (order_id, service_id, mechanic_id, hours_spent, line_cost)
VALUES (seq_orders.CURRVAL, 1, 1, 0.5,
        0.5 * (SELECT hourly_rate FROM mechanics WHERE mechanic_id = 1));   -- oil change

-- A new car of an existing model reuses the model row — "Volkswagen"
-- is stored once, it cannot be mistyped any more.
INSERT INTO cars (client_id, model_id, plate_number, vin, year_made)
VALUES (2, (SELECT model_id FROM car_models WHERE make = 'Volkswagen' AND model = 'Golf'),
        'RUT 202', 'WVWZZZ1KZ6W612345', 2006);

-- Renaming a specialization is now ONE row update instead of many.
UPDATE specializations SET name = 'Engine & transmission' WHERE name = 'Engine';

COMMIT;


-- ---------------------------------------------------------------------
-- RESULT CHECKS
-- ---------------------------------------------------------------------
-- structure of the normalized schema
SELECT table_name, column_name, data_type, nullable
FROM   user_tab_columns
WHERE  table_name IN ('CLIENTS','CARS','CAR_MODELS','MECHANICS','SPECIALIZATIONS',
                      'SERVICES','ORDERS','ORDER_ITEMS')
ORDER  BY table_name, column_id;

-- all foreign keys: child -> parent
SELECT c.table_name  AS child_table,
       c.constraint_name,
       p.table_name  AS parent_table,
       c.delete_rule
FROM   user_constraints c
JOIN   user_constraints p ON p.constraint_name = c.r_constraint_name
WHERE  c.constraint_type = 'R'
ORDER  BY c.table_name;

SELECT * FROM car_models ORDER BY make, model;
SELECT * FROM specializations;

-- the new multi-service order: 3 lines, one total
SELECT * FROM v_order_details WHERE order_id = (SELECT MAX(order_id) FROM orders);
SELECT * FROM v_order_totals  ORDER BY order_id;
SELECT * FROM v_mechanic_revenue ORDER BY revenue_eur DESC;

-- ON DELETE CASCADE at work: deleting a cancelled order removes its lines
DELETE FROM orders WHERE status = 'CANCELLED';
SELECT COUNT(*) AS lines_left_of_order_7 FROM order_items WHERE order_id = 7;   -- 0
ROLLBACK;   -- keep the demo data
