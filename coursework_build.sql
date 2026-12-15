-- =====================================================================
--  AUTO SERVICE DATABASE  —  COURSE WORK: FULL BUILD SCRIPT
--  DBMS: Oracle (LiveSQL)
--
--  All four homeworks compiled into ONE script that builds the final
--  (normalized) database from scratch and bulk-loads it with data.
--  Run it once; then use coursework_demo.sql for the live presentation.
--
--  PART 0  Cleanup
--  PART 1  Sequences                                   (HW2)
--  PART 2  Tables, keys, CHECK + REGEXP constraints    (HW1, HW2, HW3)
--  PART 3  Indexes                                     (HW2)
--  PART 4  Synonyms                                    (HW2)
--  PART 5  Views                                       (HW2, HW3)
--  PART 6  Triggers                                    (HW4)
--  PART 7  Reference + hand-made data (INSERT ALL)
--  PART 8  Bulk generated data (PL/SQL)
--  PART 9  Summary
--
--  Schema (9 tables):
--    CLIENTS 1--N CARS N--1 CAR_MODELS
--    CARS    1--N ORDERS 1--N ORDER_ITEMS N--1 SERVICES
--                                  ORDER_ITEMS N--1 MECHANICS N--1 SPECIALIZATIONS
--    ORDER_LOG — filled by the statement-level trigger on ORDERS
-- =====================================================================


-- =====================================================================
-- PART 0. CLEANUP — the script can be re-run any number of times
-- =====================================================================
BEGIN
  FOR t IN (SELECT table_name FROM user_tables
            WHERE table_name IN ('ORDER_LOG','ORDER_ITEMS','ORDERS','CARS','CAR_MODELS',
                                 'MECHANICS','SPECIALIZATIONS','SERVICES','CLIENTS')) LOOP
    EXECUTE IMMEDIATE 'DROP TABLE ' || t.table_name || ' CASCADE CONSTRAINTS PURGE';
  END LOOP;
  FOR s IN (SELECT sequence_name FROM user_sequences
            WHERE sequence_name IN ('SEQ_CLIENTS','SEQ_CARS','SEQ_CAR_MODELS','SEQ_MECHANICS',
                                    'SEQ_SPECIALIZATIONS','SEQ_SERVICES','SEQ_ORDERS',
                                    'SEQ_ORDER_LOG')) LOOP
    EXECUTE IMMEDIATE 'DROP SEQUENCE ' || s.sequence_name;
  END LOOP;
END;
/


-- =====================================================================
-- PART 1. SEQUENCES
-- Automatic, concurrency-safe primary keys (no MAX(id)+1).
-- START WITH 100: ids 1..99 are reserved for the hand-made rows below.
-- =====================================================================
CREATE SEQUENCE seq_clients         START WITH 100 NOCACHE;
CREATE SEQUENCE seq_car_models      START WITH 100 NOCACHE;
CREATE SEQUENCE seq_cars            START WITH 100 NOCACHE;
CREATE SEQUENCE seq_specializations START WITH 100 NOCACHE;
CREATE SEQUENCE seq_mechanics       START WITH 100 NOCACHE;
CREATE SEQUENCE seq_services        START WITH 100 NOCACHE;
CREATE SEQUENCE seq_orders          START WITH 100 NOCACHE;
CREATE SEQUENCE seq_order_log       START WITH 1   NOCACHE;


-- =====================================================================
-- PART 2. TABLES
-- =====================================================================
CREATE TABLE clients (
  client_id     NUMBER        DEFAULT seq_clients.NEXTVAL
                              CONSTRAINT pk_clients PRIMARY KEY,
  first_name    VARCHAR2(50)  NOT NULL,
  last_name     VARCHAR2(50)  NOT NULL,
  phone         VARCHAR2(20)  NOT NULL
                CONSTRAINT uq_clients_phone UNIQUE
                CONSTRAINT ck_clients_phone_fmt                 -- LT mobile: +3706XXXXXXX
                  CHECK (REGEXP_LIKE(phone, '^\+3706[0-9]{7}$')),
  email         VARCHAR2(100)
                CONSTRAINT uq_clients_email UNIQUE
                CONSTRAINT ck_clients_email_fmt
                  CHECK (REGEXP_LIKE(email, '^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$')),
  registered_at DATE          DEFAULT SYSDATE NOT NULL
);

CREATE TABLE car_models (
  model_id  NUMBER       DEFAULT seq_car_models.NEXTVAL
                         CONSTRAINT pk_car_models PRIMARY KEY,
  make      VARCHAR2(30) NOT NULL,
  model     VARCHAR2(30) NOT NULL,
  CONSTRAINT uq_car_models UNIQUE (make, model)
);

CREATE TABLE cars (
  car_id        NUMBER        DEFAULT seq_cars.NEXTVAL
                              CONSTRAINT pk_cars PRIMARY KEY,
  client_id     NUMBER        NOT NULL
                CONSTRAINT fk_cars_client REFERENCES clients (client_id),
  model_id      NUMBER        NOT NULL
                CONSTRAINT fk_cars_model  REFERENCES car_models (model_id),
  plate_number  VARCHAR2(15)  NOT NULL
                CONSTRAINT uq_cars_plate UNIQUE
                CONSTRAINT ck_cars_plate_fmt                    -- LT plate: "ABC 123"
                  CHECK (REGEXP_LIKE(plate_number, '^[A-Z]{3} [0-9]{3}$', 'c')),
  vin           CHAR(17)
                CONSTRAINT uq_cars_vin UNIQUE
                CONSTRAINT ck_cars_vin_fmt                      -- 17 chars, no I/O/Q
                  CHECK (REGEXP_LIKE(vin, '^[A-HJ-NPR-Z0-9]{17}$', 'c')),
  year_made     NUMBER(4)
                CONSTRAINT ck_cars_year CHECK (year_made BETWEEN 1950 AND 2030)
);

CREATE TABLE specializations (
  specialization_id NUMBER       DEFAULT seq_specializations.NEXTVAL
                                 CONSTRAINT pk_specializations PRIMARY KEY,
  name              VARCHAR2(50) NOT NULL CONSTRAINT uq_spec_name UNIQUE
);

CREATE TABLE mechanics (
  mechanic_id       NUMBER        DEFAULT seq_mechanics.NEXTVAL
                                  CONSTRAINT pk_mechanics PRIMARY KEY,
  first_name        VARCHAR2(50)  NOT NULL,
  last_name         VARCHAR2(50)  NOT NULL,
  specialization_id NUMBER
                    CONSTRAINT fk_mech_spec REFERENCES specializations (specialization_id),
  hourly_rate       NUMBER(8,2)   NOT NULL CONSTRAINT ck_mech_rate CHECK (hourly_rate > 0),
  hired_at          DATE          DEFAULT SYSDATE NOT NULL
);

CREATE TABLE services (
  service_id     NUMBER        DEFAULT seq_services.NEXTVAL
                               CONSTRAINT pk_services PRIMARY KEY,
  service_name   VARCHAR2(100) NOT NULL CONSTRAINT uq_services_name UNIQUE,
  standard_hours NUMBER(5,2)   NOT NULL CONSTRAINT ck_serv_hours CHECK (standard_hours > 0),
  description    VARCHAR2(255)
);

CREATE TABLE orders (
  order_id    NUMBER        DEFAULT seq_orders.NEXTVAL
                            CONSTRAINT pk_orders PRIMARY KEY,
  car_id      NUMBER        NOT NULL
              CONSTRAINT fk_orders_car REFERENCES cars (car_id),
  order_date  DATE          DEFAULT SYSDATE NOT NULL,
  status      VARCHAR2(20)  DEFAULT 'NEW' NOT NULL
              CONSTRAINT ck_orders_status
              CHECK (status IN ('NEW','IN_PROGRESS','DONE','CANCELLED'))
);

CREATE TABLE order_items (
  order_id    NUMBER        NOT NULL
              CONSTRAINT fk_items_order    REFERENCES orders (order_id) ON DELETE CASCADE,
  service_id  NUMBER        NOT NULL
              CONSTRAINT fk_items_service  REFERENCES services (service_id),
  mechanic_id NUMBER        NOT NULL
              CONSTRAINT fk_items_mechanic REFERENCES mechanics (mechanic_id),
  hours_spent NUMBER(5,2)   CONSTRAINT ck_items_hours CHECK (hours_spent >= 0),
  hourly_rate NUMBER(8,2)   CONSTRAINT ck_items_rate  CHECK (hourly_rate > 0),  -- rate frozen for this job
  line_cost   NUMBER(10,2)  CONSTRAINT ck_items_cost  CHECK (line_cost >= 0),   -- set by trigger
  CONSTRAINT pk_order_items PRIMARY KEY (order_id, service_id)
);

CREATE TABLE order_log (
  log_id        NUMBER        DEFAULT seq_order_log.NEXTVAL
                              CONSTRAINT pk_order_log PRIMARY KEY,
  operation     VARCHAR2(10)  NOT NULL
                CONSTRAINT ck_log_op CHECK (operation IN ('INSERT','UPDATE','DELETE')),
  changed_at    TIMESTAMP     DEFAULT SYSTIMESTAMP NOT NULL,
  changed_by    VARCHAR2(128) DEFAULT USER NOT NULL,
  total_orders  NUMBER,
  open_orders   NUMBER,
  revenue_done  NUMBER(12,2)
);


-- =====================================================================
-- PART 3. INDEXES
-- PK/UNIQUE columns are indexed automatically; foreign keys are not.
-- =====================================================================
CREATE INDEX idx_cars_client          ON cars        (client_id);
CREATE INDEX idx_cars_model           ON cars        (model_id);
CREATE INDEX idx_mech_spec            ON mechanics   (specialization_id);
CREATE INDEX idx_orders_car           ON orders      (car_id);
CREATE INDEX idx_orders_status_date   ON orders      (status, order_date);   -- "open orders, oldest first"
CREATE INDEX idx_items_service        ON order_items (service_id);
CREATE INDEX idx_items_mechanic       ON order_items (mechanic_id);
CREATE INDEX idx_clients_lname_upper  ON clients     (UPPER(last_name));     -- case-insensitive search


-- =====================================================================
-- PART 4. SYNONYMS — business names for the front office
-- =====================================================================
CREATE OR REPLACE SYNONYM customers FOR clients;
CREATE OR REPLACE SYNONYM vehicles  FOR cars;
CREATE OR REPLACE SYNONYM staff     FOR mechanics;


-- =====================================================================
-- PART 5. VIEWS
-- =====================================================================
-- one row per line of work: the full "order card"
CREATE OR REPLACE VIEW v_order_details AS
SELECT o.order_id,
       o.order_date,
       cl.client_id,
       cl.first_name || ' ' || cl.last_name AS client_name,
       cl.phone                             AS client_phone,
       cm.make || ' ' || cm.model           AS car,
       c.plate_number,
       s.service_name,
       m.first_name || ' ' || m.last_name   AS mechanic,
       o.status,
       oi.hours_spent,
       oi.hourly_rate,
       oi.line_cost
FROM   orders      o
JOIN   order_items oi ON oi.order_id    = o.order_id
JOIN   services    s  ON s.service_id   = oi.service_id
JOIN   mechanics   m  ON m.mechanic_id  = oi.mechanic_id
JOIN   cars        c  ON c.car_id       = o.car_id
JOIN   car_models  cm ON cm.model_id    = c.model_id
JOIN   clients     cl ON cl.client_id   = c.client_id;

-- one row per order with its calculated total
CREATE OR REPLACE VIEW v_order_totals AS
SELECT o.order_id,
       o.order_date,
       o.status,
       c.plate_number,
       COUNT(oi.service_id)      AS services_count,
       NVL(SUM(oi.line_cost), 0) AS total_eur
FROM   orders o
JOIN   cars   c          ON c.car_id     = o.car_id
LEFT JOIN order_items oi ON oi.order_id  = o.order_id
GROUP  BY o.order_id, o.order_date, o.status, c.plate_number;

-- manager's report: finished work per mechanic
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
           WHERE  o.status = 'DONE') oi
       ON oi.mechanic_id = m.mechanic_id
GROUP  BY m.mechanic_id, m.first_name, m.last_name, sp.name;


-- =====================================================================
-- PART 6. TRIGGERS
-- =====================================================================

-- Row-level: line_cost = hours_spent * hourly_rate (same row)
CREATE OR REPLACE TRIGGER trg_items_calc_cost
  BEFORE INSERT OR UPDATE OF hours_spent, hourly_rate, mechanic_id
  ON order_items
  FOR EACH ROW
BEGIN
  IF :NEW.hourly_rate IS NULL
     OR (UPDATING('MECHANIC_ID') AND :NEW.mechanic_id <> :OLD.mechanic_id) THEN
    SELECT hourly_rate INTO :NEW.hourly_rate
    FROM   mechanics
    WHERE  mechanic_id = :NEW.mechanic_id;
  END IF;

  :NEW.line_cost := ROUND(:NEW.hours_spent * :NEW.hourly_rate, 2);
END;
/

-- Statement-level: one log row with shop statistics per DML statement
CREATE OR REPLACE TRIGGER trg_orders_stats
  AFTER INSERT OR UPDATE OR DELETE
  ON orders
DECLARE
  v_operation VARCHAR2(10);
  v_total     NUMBER;
  v_open      NUMBER;
  v_revenue   NUMBER(12,2);
BEGIN
  v_operation := CASE WHEN INSERTING THEN 'INSERT'
                      WHEN UPDATING  THEN 'UPDATE'
                      ELSE                'DELETE' END;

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

-- The log is about the shop's work, not about the initial loading:
-- switch the statistics trigger off for the bulk load (1000+ inserts),
-- switch it on again at the end. The cost trigger stays ON — it has to
-- calculate line_cost for every loaded line.
ALTER TRIGGER trg_orders_stats DISABLE;


-- =====================================================================
-- PART 7. REFERENCE + HAND-MADE DATA
-- INSERT ALL = several rows in one statement. Explicit ids are used here:
-- in INSERT ALL a sequence would give the SAME NEXTVAL to every row.
-- =====================================================================
INSERT ALL
  INTO specializations VALUES (1, 'General service')
  INTO specializations VALUES (2, 'Brakes & suspension')
  INTO specializations VALUES (3, 'Tires & wheels')
  INTO specializations VALUES (4, 'Engine & transmission')
  INTO specializations VALUES (5, 'Electrics')
SELECT * FROM dual;

INSERT ALL
  INTO mechanics VALUES (1, 'Tomas',   'Stankevicius', 1, 15.00, DATE '2020-03-01')
  INTO mechanics VALUES (2, 'Laura',   'Vaitkute',     2, 18.00, DATE '2021-06-15')
  INTO mechanics VALUES (3, 'Mantas',  'Zukauskas',    3, 12.50, DATE '2023-01-10')
  INTO mechanics VALUES (4, 'Darius',  'Butkus',       4, 20.00, DATE '2019-09-01')
  INTO mechanics VALUES (5, 'Ieva',    'Kairyte',      5, 16.00, DATE '2022-02-01')
  INTO mechanics VALUES (6, 'Andrius', 'Jonaitis',     1, 14.00, DATE '2023-05-01')
  INTO mechanics VALUES (7, 'Simona',  'Rimkute',      2, 17.00, DATE '2022-08-15')
  INTO mechanics VALUES (8, 'Rokas',   'Navickas',     3, 12.00, DATE '2024-01-10')
SELECT * FROM dual;

INSERT ALL
  INTO services VALUES ( 1, 'Oil change',                0.5, 'Engine oil and filter replacement')
  INTO services VALUES ( 2, 'Brake pads replacement',    1.5, 'Front or rear brake pads')
  INTO services VALUES ( 3, 'Engine diagnostics',        1.0, 'Computer diagnostics of the engine')
  INTO services VALUES ( 4, 'Tire change',               1.0, 'Seasonal tire change, 4 wheels')
  INTO services VALUES ( 5, 'Wheel alignment',           1.0, 'Camber and toe adjustment')
  INTO services VALUES ( 6, 'Timing belt replacement',   4.0, 'Timing belt and tensioner')
  INTO services VALUES ( 7, 'Air conditioning refill',   1.0, 'Refrigerant refill and leak test')
  INTO services VALUES ( 8, 'Battery replacement',       0.5, 'Replace and register a new battery')
  INTO services VALUES ( 9, 'Suspension repair',         3.0, 'Shock absorbers, arms, bushings')
  INTO services VALUES (10, 'Clutch replacement',        5.0, 'Clutch kit replacement')
  INTO services VALUES (11, 'Headlight adjustment',      0.5, 'Beam alignment and bulb check')
  INTO services VALUES (12, 'Technical inspection prep', 1.5, 'Pre-check before the state inspection')
SELECT * FROM dual;

INSERT ALL
  INTO car_models VALUES ( 1, 'Volkswagen',    'Golf')
  INTO car_models VALUES ( 2, 'Volkswagen',    'Passat')
  INTO car_models VALUES ( 3, 'Toyota',        'Camry')
  INTO car_models VALUES ( 4, 'Toyota',        'Corolla')
  INTO car_models VALUES ( 5, 'Toyota',        'RAV4')
  INTO car_models VALUES ( 6, 'BMW',           '320i')
  INTO car_models VALUES ( 7, 'BMW',           'X5')
  INTO car_models VALUES ( 8, 'Hyundai',       'i30')
  INTO car_models VALUES ( 9, 'Hyundai',       'Tucson')
  INTO car_models VALUES (10, 'Skoda',         'Octavia')
  INTO car_models VALUES (11, 'Skoda',         'Fabia')
  INTO car_models VALUES (12, 'Honda',         'Accord')
  INTO car_models VALUES (13, 'Honda',         'Civic')
  INTO car_models VALUES (14, 'Opel',          'Astra')
  INTO car_models VALUES (15, 'Audi',          'A4')
  INTO car_models VALUES (16, 'Audi',          'A6')
  INTO car_models VALUES (17, 'Kia',           'Ceed')
  INTO car_models VALUES (18, 'Renault',       'Megane')
  INTO car_models VALUES (19, 'Ford',          'Focus')
  INTO car_models VALUES (20, 'Mercedes-Benz', 'C200')
  INTO car_models VALUES (21, 'Volvo',         'XC60')
  INTO car_models VALUES (22, 'Nissan',        'Qashqai')
  INTO car_models VALUES (23, 'Peugeot',       '308')
  INTO car_models VALUES (24, 'Kia',           'Sportage')
  INTO car_models VALUES (25, 'Ford',          'Mondeo')
SELECT * FROM dual;

-- hand-made clients/cars/orders — the ones used in the demo by name
INSERT ALL
  INTO clients VALUES (1, 'Jonas',     'Kazlauskas',   '+37061234501', 'jonas.kazlauskas@gmail.com', DATE '2024-09-01')
  INTO clients VALUES (2, 'Ruta',      'Petrauskiene', '+37061234502', 'ruta.p@inbox.lt',            DATE '2024-09-05')
  INTO clients VALUES (3, 'Mindaugas', 'Jankauskas',   '+37061234503', 'mindaugas.j@gmail.com',      DATE '2024-09-12')
  INTO clients VALUES (4, 'Egle',      'Paulauskaite', '+37061234504', NULL,                         DATE '2024-10-02')
  INTO clients VALUES (5, 'Lukas',     'Vasiliauskas', '+37061234505', 'lukas.vas@yahoo.com',        DATE '2024-10-20')
  INTO clients VALUES (6, 'Paulius',   'Grigas',       '+37061234506', 'paulius.grigas@gmail.com',   DATE '2025-01-15')
SELECT * FROM dual;

INSERT ALL
  INTO cars VALUES (1, 1,  1, 'KHA 123', 'WVWZZZ1JZXW000001', 2015)
  INTO cars VALUES (2, 2,  3, 'LNB 456', 'JTDBR32E720123456', 2018)
  INTO cars VALUES (3, 3,  6, 'MCD 789', 'WBA3A5C51CF256789', 2012)
  INTO cars VALUES (4, 4,  8, 'JRE 012', 'KMHCT41DAEU123456', 2017)
  INTO cars VALUES (5, 5, 10, 'GTF 345', 'TMBJJ7NE8J0123456', 2020)
  INTO cars VALUES (6, 1, 12, 'HZG 678', '1HGCM82633A004352', 2008)
  INTO cars VALUES (7, 6, 14, 'PAU 777', 'W0L0AHL4865123456', 2016)
  INTO cars VALUES (8, 2,  1, 'RUT 202', 'WVWZZZ1KZ6W612345', 2006)
SELECT * FROM dual;

INSERT ALL
  INTO orders VALUES (1, 1, DATE '2026-10-01', 'DONE')
  INTO orders VALUES (2, 2, DATE '2026-10-03', 'DONE')
  INTO orders VALUES (3, 3, DATE '2026-10-10', 'DONE')
  INTO orders VALUES (4, 1, DATE '2026-10-15', 'DONE')
  INTO orders VALUES (5, 4, DATE '2026-11-02', 'IN_PROGRESS')
  INTO orders VALUES (6, 5, DATE '2026-11-05', 'NEW')
  INTO orders VALUES (7, 6, DATE '2026-11-20', 'CANCELLED')
  INTO orders VALUES (8, 2, DATE '2026-11-25', 'NEW')
  INTO orders VALUES (9, 1, DATE '2026-12-01', 'IN_PROGRESS')
SELECT * FROM dual;

-- order lines: no rate, no cost — the row trigger fills both
INSERT INTO order_items (order_id, service_id, mechanic_id, hours_spent) VALUES (1, 1, 1, 0.5);
INSERT INTO order_items (order_id, service_id, mechanic_id, hours_spent) VALUES (2, 2, 2, 1.5);
INSERT INTO order_items (order_id, service_id, mechanic_id, hours_spent) VALUES (3, 6, 4, 4.5);
INSERT INTO order_items (order_id, service_id, mechanic_id, hours_spent) VALUES (4, 4, 3, 1.0);
INSERT INTO order_items (order_id, service_id, mechanic_id, hours_spent) VALUES (5, 3, 4, 1.0);
INSERT INTO order_items (order_id, service_id, mechanic_id, hours_spent) VALUES (6, 5, 3, NULL);
INSERT INTO order_items (order_id, service_id, mechanic_id, hours_spent) VALUES (7, 2, 2, NULL);
INSERT INTO order_items (order_id, service_id, mechanic_id, hours_spent) VALUES (8, 1, 1, NULL);
INSERT INTO order_items (order_id, service_id, mechanic_id, hours_spent) VALUES (9, 4, 3, 1.0);
INSERT INTO order_items (order_id, service_id, mechanic_id, hours_spent) VALUES (9, 5, 3, 1.0);
INSERT INTO order_items (order_id, service_id, mechanic_id, hours_spent) VALUES (9, 1, 1, 0.5);

COMMIT;


-- =====================================================================
-- PART 8. BULK LOAD — generated, realistic data
--   200 clients, ~260 cars, 1200 orders with 1-3 services each
--   (2025-01-01 .. 2026-12-03).
--   DBMS_RANDOM.SEED(42) makes the data identical on every run.
--   Every generated value passes the same CHECK/REGEXP constraints
--   as hand-typed data; ids come from the sequences (DEFAULT).
-- =====================================================================
DECLARE
  TYPE t_names IS TABLE OF VARCHAR2(40);
  TYPE t_nums  IS TABLE OF NUMBER;

  v_m_first t_names := t_names('Jonas','Tomas','Lukas','Mantas','Darius','Paulius','Andrius',
                               'Rokas','Mindaugas','Karolis','Matas','Domantas','Justas',
                               'Vytautas','Arnas');
  v_m_last  t_names := t_names('Kazlauskas','Jankauskas','Petrauskas','Stankevicius',
                               'Vasiliauskas','Zukauskas','Butkus','Paulauskas','Urbonas',
                               'Kavaliauskas','Navickas','Rimkus');
  v_f_first t_names := t_names('Ruta','Egle','Ieva','Laura','Simona','Greta','Austeja',
                               'Gabija','Indre','Monika','Agne','Kristina');
  v_f_last  t_names := t_names('Kazlauskiene','Jankauskaite','Petrauskiene','Stankeviciute',
                               'Vasiliauskiene','Zukauskaite','Butkiene','Paulauskaite',
                               'Urboniene','Kavaliauskaite','Navickiene','Rimkute');
  v_domains t_names := t_names('gmail.com','inbox.lt','yahoo.com','outlook.com','one.lt');

  v_car_ids   t_nums;
  v_srv_ids   t_nums;
  v_srv_hours t_nums;

  v_client_id NUMBER;
  v_first     VARCHAR2(40);
  v_last      VARCHAR2(40);
  v_email     VARCHAR2(100);
  v_cars_cnt  PLS_INTEGER;
  v_car_no    PLS_INTEGER := 0;
  v_model     NUMBER;
  v_make      car_models.make%TYPE;
  v_wmi       VARCHAR2(3);
  v_k         PLS_INTEGER;
  v_plate     VARCHAR2(15);

  v_order_id  NUMBER;
  v_date      DATE;
  v_status    VARCHAR2(20);
  v_items     PLS_INTEGER;
  v_r         NUMBER;
  v_idx       PLS_INTEGER;
  v_spec      NUMBER;
  v_mech      NUMBER;
  v_hours     NUMBER;

  FUNCTION pick(p t_names) RETURN VARCHAR2 IS
  BEGIN
    RETURN p(TRUNC(DBMS_RANDOM.VALUE(1, p.COUNT + 1)));
  END;

  FUNCTION rnd(a NUMBER, b NUMBER) RETURN PLS_INTEGER IS     -- integer in [a, b]
  BEGIN
    RETURN TRUNC(DBMS_RANDOM.VALUE(a, b + 1));
  END;
BEGIN
  DBMS_RANDOM.SEED(42);

  ---------------------------------------------------------------- clients + cars
  FOR i IN 1 .. 200 LOOP
    IF DBMS_RANDOM.VALUE < 0.5 THEN
      v_first := pick(v_m_first);  v_last := pick(v_m_last);
    ELSE
      v_first := pick(v_f_first);  v_last := pick(v_f_last);
    END IF;

    IF DBMS_RANDOM.VALUE < 0.8 THEN
      v_email := LOWER(v_first || '.' || v_last) || i || '@' || pick(v_domains);
    ELSE
      v_email := NULL;                                   -- e-mail is optional
    END IF;

    INSERT INTO clients (first_name, last_name, phone, email, registered_at)
    VALUES (v_first, v_last,
            '+3706' || LPAD(TO_CHAR(5000000 + i), 7, '0'),
            v_email,
            DATE '2022-01-01' + rnd(0, 1095))
    RETURNING client_id INTO v_client_id;

    v_cars_cnt := CASE WHEN DBMS_RANDOM.VALUE < 0.3 THEN 2 ELSE 1 END;

    FOR c IN 1 .. v_cars_cnt LOOP
      v_car_no := v_car_no + 1;
      v_model  := rnd(1, 25);
      SELECT make INTO v_make FROM car_models WHERE model_id = v_model;

      -- first 3 VIN chars = manufacturer code (WMI)
      v_wmi := CASE v_make
                 WHEN 'Volkswagen'    THEN 'WVW'  WHEN 'Toyota'  THEN 'JTD'
                 WHEN 'BMW'           THEN 'WBA'  WHEN 'Hyundai' THEN 'KMH'
                 WHEN 'Skoda'         THEN 'TMB'  WHEN 'Honda'   THEN '1HG'
                 WHEN 'Opel'          THEN 'W0L'  WHEN 'Audi'    THEN 'WAU'
                 WHEN 'Kia'           THEN 'KNA'  WHEN 'Renault' THEN 'VF1'
                 WHEN 'Ford'          THEN 'WF0'  WHEN 'Volvo'   THEN 'YV1'
                 WHEN 'Mercedes-Benz' THEN 'WDD'  WHEN 'Nissan'  THEN 'JN1'
                 WHEN 'Peugeot'       THEN 'VF3'  ELSE 'XXX'
               END;

      -- unique letters: 7919 is coprime with 26^3, so every car number
      -- maps to a different 3-letter combination
      v_k     := MOD(v_car_no * 7919, 17576);
      v_plate := CHR(65 + TRUNC(v_k / 676))
              || CHR(65 + MOD(TRUNC(v_k / 26), 26))
              || CHR(65 + MOD(v_k, 26))
              || ' ' || LPAD(TO_CHAR(MOD(v_car_no * 37, 1000)), 3, '0');

      BEGIN
        INSERT INTO cars (client_id, model_id, plate_number, vin, year_made)
        VALUES (v_client_id, v_model, v_plate,
                v_wmi || 'ZZZLTAK' || LPAD(TO_CHAR(v_car_no), 7, '0'),
                rnd(2000, 2025));
      EXCEPTION
        WHEN DUP_VAL_ON_INDEX THEN NULL;   -- clash with a hand-made plate: skip this car
      END;
    END LOOP;
  END LOOP;

  ---------------------------------------------------------------- orders + lines
  SELECT car_id BULK COLLECT INTO v_car_ids FROM cars;
  SELECT service_id, standard_hours
  BULK COLLECT INTO v_srv_ids, v_srv_hours
  FROM services ORDER BY service_id;

  FOR i IN 1 .. 1200 LOOP
    v_date := DATE '2025-01-01' + rnd(0, DATE '2026-12-03' - DATE '2025-01-01');

    IF v_date < DATE '2026-11-20' THEN               -- old orders are finished
      v_status := CASE WHEN DBMS_RANDOM.VALUE < 0.92 THEN 'DONE' ELSE 'CANCELLED' END;
    ELSE                                             -- recent ones are still open
      v_status := CASE WHEN DBMS_RANDOM.VALUE < 0.5  THEN 'NEW'  ELSE 'IN_PROGRESS' END;
    END IF;

    INSERT INTO orders (car_id, order_date, status)
    VALUES (v_car_ids(rnd(1, v_car_ids.COUNT)), v_date, v_status)
    RETURNING order_id INTO v_order_id;

    v_r     := DBMS_RANDOM.VALUE;                    -- 60% one, 30% two, 10% three services
    v_items := CASE WHEN v_r < 0.6 THEN 1 WHEN v_r < 0.9 THEN 2 ELSE 3 END;

    FOR j IN 1 .. v_items LOOP
      v_idx := rnd(1, v_srv_ids.COUNT);

      -- the job goes to a mechanic with the matching specialization
      v_spec := CASE v_srv_ids(v_idx)
                  WHEN 2 THEN 2  WHEN 9 THEN 2                  -- brakes & suspension
                  WHEN 4 THEN 3  WHEN 5 THEN 3                  -- tires & wheels
                  WHEN 3 THEN 4  WHEN 6 THEN 4  WHEN 10 THEN 4  -- engine & transmission
                  WHEN 7 THEN 5  WHEN 8 THEN 5  WHEN 11 THEN 5  -- electrics
                  ELSE 1                                        -- general service
                END;
      SELECT mechanic_id INTO v_mech
      FROM  (SELECT mechanic_id FROM mechanics
             WHERE  specialization_id = v_spec
             ORDER  BY DBMS_RANDOM.VALUE)
      WHERE  ROWNUM = 1;

      -- real time = standard time * 0.8..1.5, rounded to a quarter hour;
      -- NEW and CANCELLED orders have no work done yet
      v_hours := CASE WHEN v_status IN ('DONE','IN_PROGRESS')
                      THEN GREATEST(0.25, ROUND(v_srv_hours(v_idx) * DBMS_RANDOM.VALUE(0.8, 1.5) * 4) / 4)
                 END;

      BEGIN
        INSERT INTO order_items (order_id, service_id, mechanic_id, hours_spent)
        VALUES (v_order_id, v_srv_ids(v_idx), v_mech, v_hours);   -- trigger sets rate + cost
      EXCEPTION
        WHEN DUP_VAL_ON_INDEX THEN NULL;   -- same service drawn twice for one order: skip
      END;
    END LOOP;
  END LOOP;

  COMMIT;
END;
/

ALTER TRIGGER trg_orders_stats ENABLE;


-- =====================================================================
-- PART 9. SUMMARY — what was built
-- =====================================================================
SELECT 'CLIENTS'         AS table_name, COUNT(*) AS row_count FROM clients         UNION ALL
SELECT 'CAR_MODELS',                    COUNT(*)              FROM car_models      UNION ALL
SELECT 'CARS',                          COUNT(*)              FROM cars            UNION ALL
SELECT 'SPECIALIZATIONS',               COUNT(*)              FROM specializations UNION ALL
SELECT 'MECHANICS',                     COUNT(*)              FROM mechanics       UNION ALL
SELECT 'SERVICES',                      COUNT(*)              FROM services        UNION ALL
SELECT 'ORDERS',                        COUNT(*)              FROM orders          UNION ALL
SELECT 'ORDER_ITEMS',                   COUNT(*)              FROM order_items     UNION ALL
SELECT 'ORDER_LOG',                     COUNT(*)              FROM order_log;

SELECT object_type, object_name, status
FROM   user_objects
WHERE  object_type IN ('TABLE','VIEW','SEQUENCE','TRIGGER','SYNONYM','INDEX')
ORDER  BY object_type, object_name;
