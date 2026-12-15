-- =====================================================================
--  AUTO SERVICE DATABASE  —  Homework 4: TRIGGERS
--  DBMS: Oracle (LiveSQL)
--
--  Run order: hw1 -> hw2 -> hw3 -> this file.
--
--  1. Row-level trigger       trg_items_calc_cost  (ORDER_ITEMS)
--     line_cost = hours_spent * hourly_rate, calculated from the other
--     columns of the same row, for every inserted/updated line.
--
--  2. Statement-level trigger trg_orders_stats     (ORDERS)
--     after every INSERT/UPDATE/DELETE statement on ORDERS, writes one
--     row to ORDER_LOG with values that do not belong to any single
--     order: total orders, open orders, revenue of finished orders.
-- =====================================================================


-- ---------------------------------------------------------------------
-- 0. CLEANUP of HW4 sequence (ORDER_LOG table is dropped by hw1)
-- ---------------------------------------------------------------------
BEGIN
  FOR s IN (SELECT sequence_name FROM user_sequences
            WHERE sequence_name = 'SEQ_ORDER_LOG') LOOP
    EXECUTE IMMEDIATE 'DROP SEQUENCE ' || s.sequence_name;
  END LOOP;
END;
/


-- =====================================================================
-- 1. ROW-LEVEL TRIGGER
-- =====================================================================

-- Preparation: the rate is copied into the line at the moment of work.
-- WHY: line_cost must be calculated from fields of the SAME row, and the
-- price of finished work must not change when the mechanic gets a raise
-- later (see HW3: the price is "frozen"). hourly_rate here is the rate
-- that was valid for THIS job, not the current rate of the mechanic.
ALTER TABLE order_items ADD (
  hourly_rate NUMBER(8,2) CONSTRAINT ck_items_rate CHECK (hourly_rate > 0)
);

-- fill the rate for the lines that already exist
UPDATE order_items i
SET    i.hourly_rate = (SELECT m.hourly_rate FROM mechanics m
                        WHERE  m.mechanic_id = i.mechanic_id);
COMMIT;


CREATE OR REPLACE TRIGGER trg_items_calc_cost
  BEFORE INSERT OR UPDATE OF hours_spent, hourly_rate, mechanic_id
  ON order_items
  FOR EACH ROW
BEGIN
  -- take the current rate of the mechanic when the line is created
  -- without a rate, or when the job is handed over to another mechanic
  IF :NEW.hourly_rate IS NULL
     OR (UPDATING('MECHANIC_ID') AND :NEW.mechanic_id <> :OLD.mechanic_id) THEN
    SELECT hourly_rate
    INTO   :NEW.hourly_rate
    FROM   mechanics
    WHERE  mechanic_id = :NEW.mechanic_id;
  END IF;

  -- the calculated field: always computed, a value typed by the user
  -- is overwritten, so a wrong price cannot get into an invoice
  :NEW.line_cost := ROUND(:NEW.hours_spent * :NEW.hourly_rate, 2);
END;
/
-- WHY BEFORE and FOR EACH ROW:
--   * FOR EACH ROW — every line has its own hours and rate;
--   * BEFORE — :NEW values can be changed only before the row is written.


-- =====================================================================
-- 2. STATEMENT-LEVEL TRIGGER
-- =====================================================================
CREATE SEQUENCE seq_order_log START WITH 1 INCREMENT BY 1 NOCACHE;

CREATE TABLE order_log (
  log_id        NUMBER        DEFAULT seq_order_log.NEXTVAL
                              CONSTRAINT pk_order_log PRIMARY KEY,
  operation     VARCHAR2(10)  NOT NULL
                CONSTRAINT ck_log_op CHECK (operation IN ('INSERT','UPDATE','DELETE')),
  changed_at    TIMESTAMP     DEFAULT SYSTIMESTAMP NOT NULL,
  changed_by    VARCHAR2(128) DEFAULT USER NOT NULL,
  total_orders  NUMBER,       -- all orders after the statement
  open_orders   NUMBER,       -- NEW + IN_PROGRESS after the statement
  revenue_done  NUMBER(12,2)  -- sum of line_cost of DONE orders
);

CREATE OR REPLACE TRIGGER trg_orders_stats
  AFTER INSERT OR UPDATE OR DELETE
  ON orders
  -- no FOR EACH ROW -> fires ONCE per SQL statement,
  -- whether it touched 0, 1 or 1000 rows
DECLARE
  v_operation VARCHAR2(10);
  v_total     NUMBER;
  v_open      NUMBER;
  v_revenue   NUMBER(12,2);
BEGIN
  v_operation := CASE
                   WHEN INSERTING THEN 'INSERT'
                   WHEN UPDATING  THEN 'UPDATE'
                   ELSE                'DELETE'
                 END;

  SELECT COUNT(*),
         COUNT(CASE WHEN status IN ('NEW','IN_PROGRESS') THEN 1 END)
  INTO   v_total, v_open
  FROM   orders;

  SELECT NVL(SUM(i.line_cost), 0)
  INTO   v_revenue
  FROM   order_items i
  JOIN   orders o ON o.order_id = i.order_id
  WHERE  o.status = 'DONE';

  INSERT INTO order_log (operation, total_orders, open_orders, revenue_done)
  VALUES (v_operation, v_total, v_open, v_revenue);
END;
/
-- WHY statement-level:
--   * the counters describe the whole table, not one order, so one
--     calculation per statement is enough (a row trigger would repeat
--     it for every row);
--   * a row-level trigger on ORDERS could not even SELECT from ORDERS
--     (ORA-04091: table is mutating), a statement-level AFTER trigger can,
--     because the statement has already finished.

-- the triggers we have
SELECT trigger_name, trigger_type, triggering_event, table_name, status
FROM   user_triggers
ORDER  BY trigger_name;


-- =====================================================================
-- 3. DEMO — ROW-LEVEL TRIGGER
-- =====================================================================

-- new order for the BMW (car 3)       -> trg_orders_stats: log row #1
INSERT INTO orders (order_id, car_id, order_date, status)
VALUES (seq_orders.NEXTVAL, 3, DATE '2026-12-03', 'NEW');

-- no line_cost given: 1.0 h * 20.00 (Darius) = 20.00
INSERT INTO order_items (order_id, service_id, mechanic_id, hours_spent)
VALUES (seq_orders.CURRVAL, 3, 4, 1.0);

-- someone tries to type a wrong price: 999 is ignored,
-- 1.5 h * 18.00 (Laura) = 27.00
INSERT INTO order_items (order_id, service_id, mechanic_id, hours_spent, line_cost)
VALUES (seq_orders.CURRVAL, 2, 2, 1.5, 999);

SELECT order_id, service_id, mechanic_id, hours_spent, hourly_rate, line_cost
FROM   order_items
WHERE  order_id = (SELECT MAX(order_id) FROM orders);

-- diagnostics took longer: 2.0 h -> 40.00, recalculated automatically
UPDATE order_items
SET    hours_spent = 2.0
WHERE  order_id = (SELECT MAX(order_id) FROM orders) AND service_id = 3;

-- Darius gets a raise to 22.00 ...
UPDATE mechanics SET hourly_rate = 22.00 WHERE mechanic_id = 4;

-- ... his old finished job (order 3, 4.5 h) still costs 90.00 = 4.5 * 20.00
SELECT order_id, hours_spent, hourly_rate, line_cost
FROM   order_items
WHERE  mechanic_id = 4
ORDER  BY order_id;

-- the diagnostics job is handed over to Tomas (15.00):
-- rate is reloaded, 2.0 h * 15.00 = 30.00
UPDATE order_items
SET    mechanic_id = 1
WHERE  order_id = (SELECT MAX(order_id) FROM orders) AND service_id = 3;

SELECT order_id, service_id, mechanic_id, hours_spent, hourly_rate, line_cost
FROM   order_items
WHERE  order_id = (SELECT MAX(order_id) FROM orders);


-- =====================================================================
-- 4. DEMO — STATEMENT-LEVEL TRIGGER
-- =====================================================================

-- how many orders are in progress now (2: order 5 and the HW3 order)
SELECT COUNT(*) AS in_progress FROM orders WHERE status = 'IN_PROGRESS';

-- ONE statement updates several rows -> exactly ONE new log row
UPDATE orders SET status = 'DONE' WHERE status = 'IN_PROGRESS';

-- one statement deletes the cancelled order (its lines go by CASCADE)
DELETE FROM orders WHERE status = 'CANCELLED';

-- a statement that touches 0 rows still fires the trigger once
UPDATE orders SET status = 'DONE' WHERE order_id = -1;

COMMIT;

-- the log: INSERT, UPDATE (2 rows changed, 1 log row), DELETE, UPDATE (0 rows)
SELECT log_id, operation,
       TO_CHAR(changed_at, 'YYYY-MM-DD HH24:MI:SS') AS changed_at,
       changed_by, total_orders, open_orders, revenue_done
FROM   order_log
ORDER  BY log_id;

-- the final state of all orders
SELECT * FROM v_order_totals ORDER BY order_id;
