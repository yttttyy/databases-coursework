-- =====================================================================
--  AUTO SERVICE DATABASE  —  Homework 2
--  DBMS: Oracle (LiveSQL)
--
--  Run AFTER hw1_autoservice.sql (in the same worksheet: paste hw1, then
--  this file). HW1 recreates the tables, so the indexes and constraints
--  below are recreated cleanly every time.
--
--  1. Sequences  – automatic primary keys
--  2. Indexes    – on columns used in joins and filters
--  3. Aliases & synonyms
--  4. Regular expressions – data format validation + text processing
--  5. Views
--  6. Demo
-- =====================================================================


-- ---------------------------------------------------------------------
-- 0. CLEANUP of HW2 objects that survive DROP TABLE (sequences)
-- ---------------------------------------------------------------------
BEGIN
  FOR s IN (SELECT sequence_name FROM user_sequences
            WHERE sequence_name IN ('SEQ_CLIENTS','SEQ_CARS','SEQ_MECHANICS',
                                    'SEQ_SERVICES','SEQ_ORDERS')) LOOP
    EXECUTE IMMEDIATE 'DROP SEQUENCE ' || s.sequence_name;
  END LOOP;
END;
/


-- =====================================================================
-- 1. SEQUENCES
-- WHY: in HW1 ids were typed by hand. That is error-prone (duplicates)
--      and "SELECT MAX(id)+1" breaks when two users insert at the same
--      time. A sequence hands out unique numbers safely to every session.
--      START WITH 100 — ids 1..99 are taken by the seeded/test data.
--      NOCACHE — numbers go without gaps, easier to follow on the demo.
--      (In production CACHE 20 is faster; gaps after a restart are fine
--      because an id only has to be unique, not consecutive.)
-- =====================================================================
CREATE SEQUENCE seq_clients   START WITH 100 INCREMENT BY 1 NOCACHE;
CREATE SEQUENCE seq_cars      START WITH 100 INCREMENT BY 1 NOCACHE;
CREATE SEQUENCE seq_mechanics START WITH 100 INCREMENT BY 1 NOCACHE;
CREATE SEQUENCE seq_services  START WITH 100 INCREMENT BY 1 NOCACHE;
CREATE SEQUENCE seq_orders    START WITH 100 INCREMENT BY 1 NOCACHE;

-- The sequence becomes the column DEFAULT (Oracle 12c+), so an INSERT
-- that omits the id gets the next number automatically.
ALTER TABLE clients   MODIFY (client_id   DEFAULT seq_clients.NEXTVAL);
ALTER TABLE cars      MODIFY (car_id      DEFAULT seq_cars.NEXTVAL);
ALTER TABLE mechanics MODIFY (mechanic_id DEFAULT seq_mechanics.NEXTVAL);
ALTER TABLE services  MODIFY (service_id  DEFAULT seq_services.NEXTVAL);
ALTER TABLE orders    MODIFY (order_id    DEFAULT seq_orders.NEXTVAL);


-- =====================================================================
-- 2. INDEXES
-- WHY: Oracle indexes PRIMARY KEY and UNIQUE columns automatically
--      (ids, phone, email, plate_number, vin are already covered),
--      but NOT foreign keys. FK columns are used in every JOIN, and an
--      unindexed FK also makes Oracle lock the whole child table when a
--      parent row is deleted/updated.
-- =====================================================================

-- FK columns: every "cars of a client" / "orders of a car/mechanic" join
CREATE INDEX idx_cars_client     ON cars   (client_id);
CREATE INDEX idx_orders_car      ON orders (car_id);
CREATE INDEX idx_orders_mechanic ON orders (mechanic_id);
CREATE INDEX idx_orders_service  ON orders (service_id);

-- The front desk constantly asks "which orders are open, oldest first":
-- WHERE status IN (...) ORDER BY order_date  -> composite index
CREATE INDEX idx_orders_status_date ON orders (status, order_date);

-- Clients are searched by surname at the reception desk.
-- Function-based index so that the case-insensitive search
-- WHERE UPPER(last_name) = 'KAZLAUSKAS' can still use an index.
CREATE INDEX idx_clients_lname_upper ON clients (UPPER(last_name));

-- check what we have
SELECT table_name, index_name, column_name, column_position
FROM   user_ind_columns
WHERE  table_name IN ('CLIENTS','CARS','MECHANICS','SERVICES','ORDERS')
ORDER  BY table_name, index_name, column_position;


-- =====================================================================
-- 3. ALIASES AND SYNONYMS
-- WHY (synonyms): the front office talks about "customers", "vehicles"
--      and "staff". A synonym gives that business name to a table
--      without copying data. Code that uses the synonym does not care
--      if the real table is renamed or moved to another schema later —
--      only the synonym is re-pointed.
-- WHY (aliases): short table aliases make multi-table joins readable;
--      column aliases give human-friendly headers in reports.
-- =====================================================================
CREATE OR REPLACE SYNONYM customers FOR clients;
CREATE OR REPLACE SYNONYM vehicles  FOR cars;
CREATE OR REPLACE SYNONYM staff     FOR mechanics;

-- HW1 "cars of a client", rewritten with synonyms + aliases
SELECT cu.first_name || ' ' || cu.last_name AS "Customer",
       v.make || ' ' || v.model             AS "Vehicle",
       v.plate_number                       AS "Plate"
FROM   customers cu
JOIN   vehicles  v ON v.client_id = cu.client_id
ORDER  BY "Customer";

-- HW1 "mechanics with rate above 15", rewritten
SELECT s.first_name || ' ' || s.last_name AS "Mechanic",
       s.specialization                   AS "Speciality",
       s.hourly_rate                      AS "Rate, EUR/h"
FROM   staff s
WHERE  s.hourly_rate > 15
ORDER  BY s.hourly_rate DESC;

-- Workload: how many orders each mechanic has in every status
SELECT s.last_name AS "Mechanic",
       o.status    AS "Status",
       COUNT(*)    AS "Orders"
FROM   staff  s
JOIN   orders o ON o.mechanic_id = s.mechanic_id
GROUP  BY s.last_name, o.status
ORDER  BY s.last_name, o.status;

-- Case-insensitive surname search (uses idx_clients_lname_upper)
SELECT cu.client_id, cu.first_name, cu.last_name, cu.phone
FROM   customers cu
WHERE  UPPER(cu.last_name) = UPPER('kazlauskas');


-- =====================================================================
-- 4. REGULAR EXPRESSIONS
-- WHY: plate numbers, VINs, phones and e-mails are typed by hand at the
--      reception. A typo ("kha123", a VIN with the letter O) would make
--      a car impossible to find later. CHECK constraints with
--      REGEXP_LIKE stop bad data at the door, for every program that
--      writes to the database, not only for one form.
--      'c' = case-sensitive match.
-- =====================================================================

-- Lithuanian plate: 3 capital letters, space, 3 digits  ("KHA 123")
ALTER TABLE cars ADD CONSTRAINT ck_cars_plate_fmt
  CHECK (REGEXP_LIKE(plate_number, '^[A-Z]{3} [0-9]{3}$', 'c'));

-- VIN: exactly 17 chars, digits and capitals except I, O, Q
-- (excluded by the ISO 3779 standard so they are not confused with 1 and 0)
ALTER TABLE cars ADD CONSTRAINT ck_cars_vin_fmt
  CHECK (REGEXP_LIKE(vin, '^[A-HJ-NPR-Z0-9]{17}$', 'c'));

-- Lithuanian mobile phone: +370 6XX XXXXX
ALTER TABLE clients ADD CONSTRAINT ck_clients_phone_fmt
  CHECK (REGEXP_LIKE(phone, '^\+3706[0-9]{7}$'));

-- E-mail: something@domain.tld  (NULL is allowed — e-mail is optional)
ALTER TABLE clients ADD CONSTRAINT ck_clients_email_fmt
  CHECK (REGEXP_LIKE(email, '^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$'));

-- Regex in queries ------------------------------------------------------

-- Which e-mail providers our clients use (REGEXP_SUBSTR, group 1 = domain)
SELECT REGEXP_SUBSTR(email, '@(.+)$', 1, 1, NULL, 1) AS "Domain",
       COUNT(*)                                       AS "Clients"
FROM   clients
WHERE  email IS NOT NULL
GROUP  BY REGEXP_SUBSTR(email, '@(.+)$', 1, 1, NULL, 1)
ORDER  BY "Clients" DESC;

-- Phone in a readable form: +37061234501 -> +370 612 34501
SELECT first_name, last_name,
       REGEXP_REPLACE(phone, '^(\+370)([0-9]{3})([0-9]{5})$', '\1 \2 \3') AS "Phone"
FROM   clients;

-- Find a car when only part of the plate is remembered: "letters K?A, ends with 3"
SELECT plate_number, make, model
FROM   cars
WHERE  REGEXP_LIKE(plate_number, '^K.A [0-9]{2}3$');


-- =====================================================================
-- 5. VIEWS
-- WHY: the "order card" needs a 5-table join. Writing it every time is
--      long and easy to get wrong. A view stores the query once; the
--      reception just does SELECT * FROM v_order_details. It also hides
--      columns the user does not need (ids, VIN, rates) — a simple
--      security layer: access can be granted to the view, not the tables.
-- =====================================================================
CREATE OR REPLACE VIEW v_order_details AS
SELECT o.order_id,
       o.order_date,
       cl.first_name || ' ' || cl.last_name AS client_name,
       cl.phone                             AS client_phone,
       c.make || ' ' || c.model             AS car,
       c.plate_number,
       s.service_name,
       m.first_name || ' ' || m.last_name   AS mechanic,
       o.status,
       o.hours_spent,
       o.total_cost
FROM   orders    o
JOIN   cars      c  ON c.car_id      = o.car_id
JOIN   clients   cl ON cl.client_id  = c.client_id
JOIN   services  s  ON s.service_id  = o.service_id
JOIN   mechanics m  ON m.mechanic_id = o.mechanic_id;

-- Manager's report: revenue per mechanic, finished orders only
CREATE OR REPLACE VIEW v_mechanic_revenue AS
SELECT m.mechanic_id,
       m.first_name || ' ' || m.last_name AS mechanic,
       COUNT(o.order_id)                  AS orders_done,
       NVL(SUM(o.hours_spent), 0)         AS hours_worked,
       NVL(SUM(o.total_cost), 0)          AS revenue_eur
FROM   mechanics m
LEFT JOIN orders o ON o.mechanic_id = m.mechanic_id
                  AND o.status = 'DONE'
GROUP  BY m.mechanic_id, m.first_name, m.last_name;

-- using the views
SELECT * FROM v_order_details
WHERE  status IN ('NEW', 'IN_PROGRESS')
ORDER  BY order_date;

SELECT mechanic, orders_done, revenue_eur
FROM   v_mechanic_revenue
ORDER  BY revenue_eur DESC;


-- =====================================================================
-- 6. DEMO — sequences + constraints at work
-- =====================================================================

-- a) explicit NEXTVAL, then CURRVAL to link the child row to the new parent
INSERT INTO clients (client_id, first_name, last_name, phone, email)
VALUES (seq_clients.NEXTVAL, 'Paulius', 'Grigas', '+37061234506', 'paulius.grigas@gmail.com');

INSERT INTO cars (car_id, client_id, make, model, plate_number, vin, year_made)
VALUES (seq_cars.NEXTVAL, seq_clients.CURRVAL, 'Opel', 'Astra', 'PAU 777', 'W0L0AHL4865123456', 2016);

-- b) id omitted -> filled by the DEFAULT seq_xxx.NEXTVAL
INSERT INTO mechanics (first_name, last_name, specialization, hourly_rate)
VALUES ('Ieva', 'Kairyte', 'Electrics', 16.00);

INSERT INTO services (service_name, standard_hours, description)
VALUES ('Air conditioning refill', 1.0, 'Refrigerant refill and leak test');

INSERT INTO orders (order_id, car_id, mechanic_id, service_id)      -- status = 'NEW' by default
VALUES (seq_orders.NEXTVAL, seq_cars.CURRVAL, 1, 1);

COMMIT;

-- new rows got ids 100, 101, ...
SELECT client_id, first_name, last_name FROM clients   WHERE client_id   >= 100;
SELECT mechanic_id, first_name, last_name FROM mechanics WHERE mechanic_id >= 100;
SELECT * FROM v_order_details WHERE order_id >= 100;

SELECT sequence_name, last_number FROM user_sequences ORDER BY sequence_name;

-- c) regex constraints reject bad data — uncomment one at a time to show
--    ORA-02290: check constraint (...CK_CARS_PLATE_FMT) violated
-- INSERT INTO cars (client_id, make, model, plate_number) VALUES (1, 'Audi', 'A4', 'kha123');
--    ORA-02290: ... CK_CARS_VIN_FMT     (letter O is not allowed in a VIN)
-- INSERT INTO cars (client_id, make, model, plate_number, vin) VALUES (1, 'Audi', 'A4', 'AAA 111', 'WAUZZZ8KOBA123456');
--    ORA-02290: ... CK_CLIENTS_PHONE_FMT
-- INSERT INTO clients (first_name, last_name, phone) VALUES ('Bad', 'Phone', '861234567');
--    ORA-02290: ... CK_CLIENTS_EMAIL_FMT
-- INSERT INTO clients (first_name, last_name, phone, email) VALUES ('Bad', 'Mail', '+37061230000', 'no-at-sign.lt');
