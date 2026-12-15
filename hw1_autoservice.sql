-- =====================================================================
--  AUTO SERVICE DATABASE  —  Homework 1
--  DBMS: Oracle (LiveSQL)
--
--  Aim: keep track of a car repair shop: clients and their cars,
--  mechanics, the catalogue of services, and repair orders.
--
--  Tables (5):
--    CLIENTS    – car owners
--    CARS       – cars, each belongs to one client          (CLIENTS 1 : N CARS)
--    MECHANICS  – shop staff with an hourly rate
--    SERVICES   – catalogue of works with standard hours
--    ORDERS     – a repair order: which car, which mechanic, which service
--                 (CARS 1 : N ORDERS, MECHANICS 1 : N ORDERS, SERVICES 1 : N ORDERS)
--
--  Note: in HW1 one order = one service. In HW3 (normalization) this is
--  split into ORDERS + ORDER_ITEMS so that one order can hold many services.
-- =====================================================================


-- ---------------------------------------------------------------------
-- 0. CLEANUP (lets the script be re-run from scratch;
--    also drops the tables that later homeworks add)
-- ---------------------------------------------------------------------
BEGIN
  FOR t IN (SELECT table_name FROM user_tables
            WHERE table_name IN ('ORDER_LOG','ORDER_ITEMS','ORDERS','CARS','CAR_MODELS',
                                 'MECHANICS','SPECIALIZATIONS','SERVICES','CLIENTS')) LOOP
    EXECUTE IMMEDIATE 'DROP TABLE ' || t.table_name || ' CASCADE CONSTRAINTS PURGE';
  END LOOP;
END;
/


-- ---------------------------------------------------------------------
-- 1. TABLES
-- ---------------------------------------------------------------------
CREATE TABLE clients (
  client_id     NUMBER        CONSTRAINT pk_clients PRIMARY KEY,
  first_name    VARCHAR2(50)  NOT NULL,
  last_name     VARCHAR2(50)  NOT NULL,
  phone         VARCHAR2(20)  NOT NULL CONSTRAINT uq_clients_phone UNIQUE,
  email         VARCHAR2(100)          CONSTRAINT uq_clients_email UNIQUE,
  registered_at DATE          DEFAULT SYSDATE NOT NULL
);

CREATE TABLE cars (
  car_id        NUMBER        CONSTRAINT pk_cars PRIMARY KEY,
  client_id     NUMBER        NOT NULL
                CONSTRAINT fk_cars_client REFERENCES clients (client_id),
  make          VARCHAR2(30)  NOT NULL,
  model         VARCHAR2(30)  NOT NULL,
  plate_number  VARCHAR2(15)  NOT NULL CONSTRAINT uq_cars_plate UNIQUE,
  vin           CHAR(17)               CONSTRAINT uq_cars_vin UNIQUE,
  year_made     NUMBER(4)     CONSTRAINT ck_cars_year CHECK (year_made BETWEEN 1950 AND 2030)
);

CREATE TABLE mechanics (
  mechanic_id    NUMBER        CONSTRAINT pk_mechanics PRIMARY KEY,
  first_name     VARCHAR2(50)  NOT NULL,
  last_name      VARCHAR2(50)  NOT NULL,
  specialization VARCHAR2(50),
  hourly_rate    NUMBER(8,2)   NOT NULL CONSTRAINT ck_mech_rate CHECK (hourly_rate > 0),
  hired_at       DATE          DEFAULT SYSDATE NOT NULL
);

CREATE TABLE services (
  service_id     NUMBER        CONSTRAINT pk_services PRIMARY KEY,
  service_name   VARCHAR2(100) NOT NULL CONSTRAINT uq_services_name UNIQUE,
  standard_hours NUMBER(5,2)   NOT NULL CONSTRAINT ck_serv_hours CHECK (standard_hours > 0),
  description    VARCHAR2(255)
);

CREATE TABLE orders (
  order_id      NUMBER        CONSTRAINT pk_orders PRIMARY KEY,
  car_id        NUMBER        NOT NULL
                CONSTRAINT fk_orders_car      REFERENCES cars (car_id),
  mechanic_id   NUMBER        NOT NULL
                CONSTRAINT fk_orders_mechanic REFERENCES mechanics (mechanic_id),
  service_id    NUMBER        NOT NULL
                CONSTRAINT fk_orders_service  REFERENCES services (service_id),
  order_date    DATE          DEFAULT SYSDATE NOT NULL,
  status        VARCHAR2(20)  DEFAULT 'NEW' NOT NULL
                CONSTRAINT ck_orders_status
                CHECK (status IN ('NEW','IN_PROGRESS','DONE','CANCELLED')),
  hours_spent   NUMBER(5,2)   CONSTRAINT ck_orders_hours CHECK (hours_spent >= 0),
  total_cost    NUMBER(10,2)  -- EUR, = hours_spent * mechanic's hourly_rate
                              -- (filled by hand now, by a trigger in HW4)
);


-- ---------------------------------------------------------------------
-- 2. PREPOPULATED DATA
--    Parents first (CLIENTS, MECHANICS, SERVICES), then children.
-- ---------------------------------------------------------------------
-- Lithuanian formats: phone +3706XXXXXXX, plate "ABC 123", prices in EUR
INSERT INTO clients VALUES (1, 'Jonas',  'Kazlauskas',  '+37061234501', 'jonas.kazlauskas@gmail.com', DATE '2026-09-01');
INSERT INTO clients VALUES (2, 'Ruta',   'Petrauskiene','+37061234502', 'ruta.p@inbox.lt',            DATE '2026-09-05');
INSERT INTO clients VALUES (3, 'Mindaugas','Jankauskas','+37061234503', 'mindaugas.j@gmail.com',      DATE '2026-09-12');
INSERT INTO clients VALUES (4, 'Egle',   'Paulauskaite','+37061234504', NULL,                         DATE '2026-10-02');
INSERT INTO clients VALUES (5, 'Lukas',  'Vasiliauskas','+37061234505', 'lukas.vas@yahoo.com',        DATE '2026-10-20');

INSERT INTO cars VALUES (1, 1, 'Volkswagen', 'Golf',    'KHA 123', 'WVWZZZ1JZXW000001', 2015);
INSERT INTO cars VALUES (2, 2, 'Toyota',     'Camry',   'LNB 456', 'JTDBR32E720123456', 2018);
INSERT INTO cars VALUES (3, 3, 'BMW',        '320i',    'MCD 789', 'WBA3A5C51CF256789', 2012);
INSERT INTO cars VALUES (4, 4, 'Hyundai',    'i30',     'JRE 012', 'KMHCT41DAEU123456', 2017);
INSERT INTO cars VALUES (5, 5, 'Skoda',      'Octavia', 'GTF 345', 'TMBJJ7NE8J0123456', 2020);
INSERT INTO cars VALUES (6, 1, 'Honda',      'Accord',  'HZG 678', '1HGCM82633A004352', 2008);

INSERT INTO mechanics VALUES (1, 'Tomas',  'Stankevicius', 'General service',     15.00, DATE '2020-03-01');
INSERT INTO mechanics VALUES (2, 'Laura',  'Vaitkute',     'Brakes & suspension', 18.00, DATE '2021-06-15');
INSERT INTO mechanics VALUES (3, 'Mantas', 'Zukauskas',    'Tires & wheels',      12.50, DATE '2023-01-10');
INSERT INTO mechanics VALUES (4, 'Darius', 'Butkus',       'Engine',              20.00, DATE '2019-09-01');

INSERT INTO services VALUES (1, 'Oil change',               0.5, 'Engine oil and filter replacement');
INSERT INTO services VALUES (2, 'Brake pads replacement',   1.5, 'Front or rear brake pads');
INSERT INTO services VALUES (3, 'Engine diagnostics',       1.0, 'Computer diagnostics of the engine');
INSERT INTO services VALUES (4, 'Tire change',              1.0, 'Seasonal tire change, 4 wheels');
INSERT INTO services VALUES (5, 'Wheel alignment',          1.0, 'Camber and toe adjustment');
INSERT INTO services VALUES (6, 'Timing belt replacement',  4.0, 'Timing belt and tensioner');

--                         id car mech serv date                status         hours cost
INSERT INTO orders VALUES (1, 1,  1,   1,   DATE '2026-10-01', 'DONE',         0.5,   7.50);
INSERT INTO orders VALUES (2, 2,  2,   2,   DATE '2026-10-03', 'DONE',         1.5,  27.00);
INSERT INTO orders VALUES (3, 3,  4,   6,   DATE '2026-10-10', 'DONE',         4.5,  90.00);
INSERT INTO orders VALUES (4, 1,  3,   4,   DATE '2026-10-15', 'DONE',         1.0,  12.50);
INSERT INTO orders VALUES (5, 4,  2,   3,   DATE '2026-11-02', 'IN_PROGRESS',  1.0,  18.00);
INSERT INTO orders VALUES (6, 5,  1,   5,   DATE '2026-11-05', 'NEW',          NULL,  NULL);
INSERT INTO orders VALUES (7, 6,  4,   2,   DATE '2026-11-20', 'CANCELLED',    NULL,  NULL);
INSERT INTO orders VALUES (8, 2,  3,   1,   DATE '2026-11-25', 'NEW',          NULL,  NULL);

COMMIT;


-- =====================================================================
-- 3. SQL CALLS (drafts) — INSERT / SELECT / UPDATE / DELETE per table
--    Run top to bottom: inserts add a test row (id 99) to every table,
--    updates change them, deletes remove them child-first.
-- =====================================================================

-- ---------------- INSERT ----------------
INSERT INTO clients (client_id, first_name, last_name, phone, email)
VALUES (99, 'Test', 'Client', '+37069999999', 'test.client@gmail.com');

INSERT INTO cars (car_id, client_id, make, model, plate_number, vin, year_made)
VALUES (99, 99, 'Kia', 'Rio', 'ZZZ 999', 'Z94CB41AAER999999', 2019);

INSERT INTO mechanics (mechanic_id, first_name, last_name, specialization, hourly_rate)
VALUES (99, 'Test', 'Mechanic', 'Electrics', 16.00);

INSERT INTO services (service_id, service_name, standard_hours, description)
VALUES (99, 'Battery replacement', 0.5, 'Replace and register a new battery');

INSERT INTO orders (order_id, car_id, mechanic_id, service_id, status)
VALUES (99, 99, 99, 99, 'NEW');          -- order_date takes DEFAULT SYSDATE


-- ---------------- SELECT ----------------
-- all clients, alphabetically
SELECT * FROM clients ORDER BY last_name, first_name;

-- cars of one client
SELECT car_id, make, model, plate_number, year_made
FROM   cars
WHERE  client_id = 1;

-- mechanics with rate above 15
SELECT first_name, last_name, specialization, hourly_rate
FROM   mechanics
WHERE  hourly_rate > 15
ORDER  BY hourly_rate DESC;

-- services that take at least one hour
SELECT service_name, standard_hours
FROM   services
WHERE  standard_hours >= 1;

-- open orders (not finished, not cancelled)
SELECT order_id, car_id, order_date, status
FROM   orders
WHERE  status IN ('NEW', 'IN_PROGRESS')
ORDER  BY order_date;

-- bonus: full order card (JOIN of all 5 tables)
SELECT o.order_id,
       o.order_date,
       cl.first_name || ' ' || cl.last_name AS client,
       c.make || ' ' || c.model             AS car,
       c.plate_number,
       s.service_name,
       m.first_name || ' ' || m.last_name   AS mechanic,
       o.status,
       o.total_cost
FROM   orders o
JOIN   cars      c  ON c.car_id       = o.car_id
JOIN   clients   cl ON cl.client_id   = c.client_id
JOIN   services  s  ON s.service_id   = o.service_id
JOIN   mechanics m  ON m.mechanic_id  = o.mechanic_id
ORDER  BY o.order_date;

-- bonus: revenue per mechanic (finished orders only)
SELECT m.first_name || ' ' || m.last_name AS mechanic,
       COUNT(o.order_id)                  AS orders_done,
       NVL(SUM(o.total_cost), 0)          AS revenue
FROM   mechanics m
LEFT JOIN orders o ON o.mechanic_id = m.mechanic_id AND o.status = 'DONE'
GROUP  BY m.first_name, m.last_name
ORDER  BY revenue DESC;


-- ---------------- UPDATE ----------------
UPDATE clients   SET email = 'new.mail@gmail.com'          WHERE client_id = 99;
UPDATE cars      SET plate_number = 'ZZZ 111'              WHERE car_id = 99;
UPDATE mechanics SET hourly_rate = hourly_rate * 1.10      WHERE mechanic_id = 99;  -- +10% raise
UPDATE services  SET standard_hours = 0.75                 WHERE service_id = 99;

-- finish the test order: set hours and compute cost from the mechanic's rate
UPDATE orders o
SET    o.status      = 'DONE',
       o.hours_spent = 0.75,
       o.total_cost  = 0.75 * (SELECT m.hourly_rate FROM mechanics m
                               WHERE  m.mechanic_id = o.mechanic_id)
WHERE  o.order_id = 99;


-- ---------------- DELETE ----------------
-- Child rows first, otherwise the foreign keys block the delete
-- (ORA-02292: integrity constraint violated - child record found).
DELETE FROM orders    WHERE order_id    = 99;
DELETE FROM cars      WHERE car_id      = 99;
DELETE FROM clients   WHERE client_id   = 99;
DELETE FROM mechanics WHERE mechanic_id = 99;
DELETE FROM services  WHERE service_id  = 99;

COMMIT;
