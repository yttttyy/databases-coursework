-- =====================================================================
--  AUTO SERVICE DATABASE  —  COURSE WORK: LIVE DEMO QUERIES
--  DBMS: Oracle (LiveSQL)
--
--  Run coursework_build.sql first. Then run the blocks below one by one
--  (select a block and press Run) while explaining them.
--
--  1. Reception: find a client, his cars and history     SELECT / JOIN
--  2. A new client comes in                              INSERT + sequences + row trigger
--  3. The work goes on                                   UPDATE + both triggers
--  4. Cleaning up                                        DELETE + CASCADE / RESTRICT
--  5. Manager's reports                                  GROUP BY, HAVING, subqueries,
--                                                        window functions, views
--  6. Data protection                                    CHECK + REGEXP constraints
--  7. Under the hood                                     log, indexes, execution plan
-- =====================================================================


-- =====================================================================
-- 1. RECEPTION
-- =====================================================================

-- 1.1 A client calls: find him by phone (synonym "customers")
SELECT client_id, first_name, last_name, phone, email
FROM   customers
WHERE  phone = '+37061234501';

-- 1.2 ... or by surname, case does not matter (function-based index)
SELECT client_id, first_name, last_name, phone
FROM   customers
WHERE  UPPER(last_name) = UPPER('kazlauskas');

-- 1.3 His cars (synonym "vehicles" + JOIN to the model catalogue)
SELECT v.plate_number,
       cm.make || ' ' || cm.model AS car,
       v.year_made,
       v.vin
FROM   vehicles   v
JOIN   car_models cm ON cm.model_id = v.model_id
WHERE  v.client_id = 1;

-- 1.4 His repair history (view = 7-table join in one word)
SELECT order_id, order_date, plate_number, service_name, mechanic,
       status, hours_spent, line_cost
FROM   v_order_details
WHERE  client_id = 1
ORDER  BY order_date DESC, order_id;

-- 1.5 Only part of the plate is known: "K?A, ends with 3" (regex)
SELECT c.plate_number, cm.make || ' ' || cm.model AS car,
       cl.first_name || ' ' || cl.last_name AS owner
FROM   cars c
JOIN   car_models cm ON cm.model_id  = c.model_id
JOIN   clients    cl ON cl.client_id = c.client_id
WHERE  REGEXP_LIKE(c.plate_number, '^K.A [0-9]{2}3$');


-- =====================================================================
-- 2. A NEW CLIENT COMES IN  (INSERT)
-- =====================================================================

-- new client -> id from the sequence
INSERT INTO clients (client_id, first_name, last_name, phone, email)
VALUES (seq_clients.NEXTVAL, 'Greta', 'Urboniene', '+37069990001', 'greta.urboniene@gmail.com');

-- her car -> CURRVAL links it to the client we have just created
INSERT INTO cars (car_id, client_id, model_id, plate_number, vin, year_made)
VALUES (seq_cars.NEXTVAL, seq_clients.CURRVAL,
        (SELECT model_id FROM car_models WHERE make = 'Audi' AND model = 'A4'),
        'DEF 404', 'WAUZZZ8K9BA123456', 2019);

-- an order: date and status come from DEFAULT        -> log: INSERT
INSERT INTO orders (order_id, car_id)
VALUES (seq_orders.NEXTVAL, seq_cars.CURRVAL);

-- two services; no price given — the row trigger calculates it
INSERT INTO order_items (order_id, service_id, mechanic_id, hours_spent)
VALUES (seq_orders.CURRVAL, 3, 4, 1.0);          -- diagnostics, Darius 20.00/h -> 20.00

INSERT INTO order_items (order_id, service_id, mechanic_id, hours_spent, line_cost)
VALUES (seq_orders.CURRVAL, 1, 1, 0.5, 999);     -- oil change, Tomas 15.00/h -> 7.50 (999 ignored)

COMMIT;

SELECT order_id, order_date, car, plate_number, service_name, mechanic,
       status, hours_spent, hourly_rate, line_cost
FROM   v_order_details
WHERE  client_phone = '+37069990001';


-- =====================================================================
-- 3. THE WORK GOES ON  (UPDATE)
-- =====================================================================

-- 3.1 the mechanic starts                              -> log: UPDATE
UPDATE orders SET status = 'IN_PROGRESS'
WHERE  order_id = (SELECT MAX(order_id) FROM orders);

-- 3.2 diagnostics took longer: 1.5 h -> cost recalculated to 30.00
UPDATE order_items
SET    hours_spent = 1.5
WHERE  order_id = (SELECT MAX(order_id) FROM orders) AND service_id = 3;

-- 3.3 the order is finished                            -> log: UPDATE
UPDATE orders SET status = 'DONE'
WHERE  order_id = (SELECT MAX(order_id) FROM orders);

SELECT * FROM v_order_totals WHERE order_id = (SELECT MAX(order_id) FROM orders);

-- 3.4 engine specialists get a 10% raise ...
UPDATE mechanics
SET    hourly_rate = ROUND(hourly_rate * 1.10, 2)
WHERE  specialization_id = (SELECT specialization_id FROM specializations
                            WHERE  name = 'Engine & transmission');

-- ... but the price of work already done does not change ("frozen" rate)
SELECT m.first_name || ' ' || m.last_name AS mechanic,
       m.hourly_rate                      AS current_rate,
       oi.order_id, oi.hours_spent,
       oi.hourly_rate                     AS rate_in_invoice,
       oi.line_cost
FROM   order_items oi
JOIN   mechanics   m ON m.mechanic_id = oi.mechanic_id
WHERE  oi.order_id = 3;

-- 3.5 ONE statement closes ALL orders in progress     -> log: ONE row
SELECT COUNT(*) AS in_progress_before FROM orders WHERE status = 'IN_PROGRESS';

UPDATE orders SET status = 'DONE' WHERE status = 'IN_PROGRESS';

COMMIT;


-- =====================================================================
-- 4. CLEANING UP  (DELETE)
-- =====================================================================

-- 4.1 old cancelled orders are deleted; their lines go automatically
--     (ON DELETE CASCADE)                              -> log: DELETE
SELECT COUNT(*) AS cancelled_2025_h1
FROM   orders
WHERE  status = 'CANCELLED' AND order_date < DATE '2025-07-01';

DELETE FROM orders
WHERE  status = 'CANCELLED' AND order_date < DATE '2025-07-01';

-- no orphan lines left
SELECT COUNT(*) AS orphan_lines
FROM   order_items oi
WHERE  NOT EXISTS (SELECT 1 FROM orders o WHERE o.order_id = oi.order_id);

COMMIT;

-- 4.2 a client with repair history can NOT be deleted (FK without cascade)
--     uncomment to show: ORA-02292: integrity constraint (FK_CARS_CLIENT) violated - child record found
-- DELETE FROM clients WHERE client_id = 1;

-- 4.3 a client without cars can be deleted
INSERT INTO clients (first_name, last_name, phone) VALUES ('Temp', 'Client', '+37069990002');
DELETE FROM clients WHERE phone = '+37069990002';
COMMIT;


-- =====================================================================
-- 5. MANAGER'S REPORTS
-- =====================================================================

-- 5.1 Revenue by month, 2026 (GROUP BY on a date expression)
SELECT TO_CHAR(TRUNC(o.order_date, 'MM'), 'YYYY-MM') AS month,
       COUNT(DISTINCT o.order_id)                     AS orders_done,
       SUM(oi.line_cost)                              AS revenue_eur
FROM   orders o
JOIN   order_items oi ON oi.order_id = o.order_id
WHERE  o.status = 'DONE'
AND    o.order_date >= DATE '2026-01-01'
GROUP  BY TRUNC(o.order_date, 'MM')
ORDER  BY TRUNC(o.order_date, 'MM');

-- 5.2 Top 5 services by revenue
SELECT s.service_name,
       COUNT(*)          AS times_done,
       SUM(oi.line_cost) AS revenue_eur
FROM   order_items oi
JOIN   orders   o ON o.order_id   = oi.order_id
JOIN   services s ON s.service_id = oi.service_id
WHERE  o.status = 'DONE'
GROUP  BY s.service_name
ORDER  BY revenue_eur DESC
FETCH FIRST 5 ROWS ONLY;

-- 5.3 Average check and the biggest order
SELECT ROUND(AVG(total_eur), 2) AS avg_check_eur,
       MAX(total_eur)           AS max_check_eur,
       COUNT(*)                 AS orders_done
FROM   v_order_totals
WHERE  status = 'DONE';

-- 5.4 Mechanics: revenue and rank inside their specialization (window function)
SELECT specialization,
       mechanic,
       jobs_done,
       hours_worked,
       revenue_eur,
       RANK() OVER (PARTITION BY specialization ORDER BY revenue_eur DESC) AS rank_in_team
FROM   v_mechanic_revenue
ORDER  BY specialization, rank_in_team;

-- 5.5 Mechanics who earned more than the average (subquery)
SELECT mechanic, revenue_eur
FROM   v_mechanic_revenue
WHERE  revenue_eur > (SELECT AVG(revenue_eur) FROM v_mechanic_revenue)
ORDER  BY revenue_eur DESC;

-- 5.6 Top 10 clients by money spent
SELECT cl.first_name || ' ' || cl.last_name AS client,
       cl.phone,
       COUNT(DISTINCT o.order_id)           AS visits,
       SUM(oi.line_cost)                    AS spent_eur
FROM   clients cl
JOIN   cars        c  ON c.client_id  = cl.client_id
JOIN   orders      o  ON o.car_id     = c.car_id AND o.status = 'DONE'
JOIN   order_items oi ON oi.order_id  = o.order_id
GROUP  BY cl.client_id, cl.first_name, cl.last_name, cl.phone
ORDER  BY spent_eur DESC
FETCH FIRST 10 ROWS ONLY;

-- 5.7 Clients with more than one car (HAVING)
SELECT cl.first_name || ' ' || cl.last_name AS client,
       COUNT(*)                             AS cars
FROM   clients cl
JOIN   cars c ON c.client_id = cl.client_id
GROUP  BY cl.client_id, cl.first_name, cl.last_name
HAVING COUNT(*) > 1
ORDER  BY cars DESC, client;

-- 5.8 Which makes we service most often
SELECT cm.make,
       COUNT(DISTINCT c.car_id)   AS cars,
       COUNT(o.order_id)          AS orders
FROM   car_models cm
JOIN   cars c        ON c.model_id = cm.model_id
LEFT JOIN orders o   ON o.car_id   = c.car_id
GROUP  BY cm.make
ORDER  BY orders DESC;

-- 5.9 Clients who have not come for 6 months — call them (NOT EXISTS)
SELECT cl.first_name, cl.last_name, cl.phone
FROM   clients cl
WHERE  NOT EXISTS (SELECT 1
                   FROM   cars c
                   JOIN   orders o ON o.car_id = c.car_id
                   WHERE  c.client_id = cl.client_id
                   AND    o.order_date >= ADD_MONTHS(TRUNC(SYSDATE), -6))
ORDER  BY cl.last_name, cl.first_name;

-- 5.10 Cars older than 15 years and their last visit (LEFT JOIN + MAX)
SELECT c.plate_number,
       cm.make || ' ' || cm.model                    AS car,
       c.year_made,
       EXTRACT(YEAR FROM SYSDATE) - c.year_made      AS age,
       MAX(o.order_date)                             AS last_visit
FROM   cars c
JOIN   car_models cm ON cm.model_id = c.model_id
LEFT JOIN orders o   ON o.car_id    = c.car_id
WHERE  EXTRACT(YEAR FROM SYSDATE) - c.year_made > 15
GROUP  BY c.plate_number, cm.make, cm.model, c.year_made
ORDER  BY age DESC;

-- 5.11 Orders by status
SELECT status, COUNT(*) AS orders
FROM   orders
GROUP  BY status
ORDER  BY orders DESC;

-- 5.12 Open orders queue for today — oldest first (index status + date)
SELECT order_id, order_date, plate_number, services_count, status
FROM   v_order_totals
WHERE  status IN ('NEW', 'IN_PROGRESS')
ORDER  BY order_date;

-- 5.13 E-mail providers of our clients (REGEXP_SUBSTR)
SELECT REGEXP_SUBSTR(email, '@(.+)$', 1, 1, NULL, 1) AS domain,
       COUNT(*)                                       AS clients
FROM   clients
WHERE  email IS NOT NULL
GROUP  BY REGEXP_SUBSTR(email, '@(.+)$', 1, 1, NULL, 1)
ORDER  BY clients DESC;

-- 5.14 Phone book of the shop: clients and staff in one list (UNION ALL)
SELECT 'Mechanic' AS role, s.first_name, s.last_name, sp.name AS details
FROM   staff s
LEFT JOIN specializations sp ON sp.specialization_id = s.specialization_id
UNION ALL
SELECT 'Client', cu.first_name, cu.last_name,
       REGEXP_REPLACE(cu.phone, '^(\+370)([0-9]{3})([0-9]{5})$', '\1 \2 \3')
FROM   customers cu
WHERE  cu.client_id < 10
ORDER  BY 1 DESC, 3;


-- =====================================================================
-- 6. DATA PROTECTION — uncomment one line at a time;
--    every one is rejected with ORA-02290 / ORA-00001 / ORA-02291
-- =====================================================================
-- wrong plate format                         (CK_CARS_PLATE_FMT)
-- INSERT INTO cars (client_id, model_id, plate_number) VALUES (1, 1, 'kha123');
-- letter O in a VIN                          (CK_CARS_VIN_FMT)
-- INSERT INTO cars (client_id, model_id, plate_number, vin) VALUES (1, 1, 'AAA 111', 'WAUZZZ8KOBA123456');
-- not a Lithuanian mobile number             (CK_CLIENTS_PHONE_FMT)
-- INSERT INTO clients (first_name, last_name, phone) VALUES ('Bad', 'Phone', '861234567');
-- e-mail without @                           (CK_CLIENTS_EMAIL_FMT)
-- INSERT INTO clients (first_name, last_name, phone, email) VALUES ('Bad', 'Mail', '+37069990003', 'no-at-sign.lt');
-- the same phone twice                       (UQ_CLIENTS_PHONE, ORA-00001)
-- INSERT INTO clients (first_name, last_name, phone) VALUES ('Copy', 'Jonas', '+37061234501');
-- unknown status                             (CK_ORDERS_STATUS)
-- UPDATE orders SET status = 'LOST' WHERE order_id = 1;
-- order for a car that does not exist        (FK_ORDERS_CAR, ORA-02291)
-- INSERT INTO orders (car_id) VALUES (999999);
-- negative hours                             (CK_ITEMS_HOURS)
-- UPDATE order_items SET hours_spent = -1 WHERE order_id = 1;


-- =====================================================================
-- 7. UNDER THE HOOD
-- =====================================================================

-- 7.1 what the statement-level trigger wrote during this demo
SELECT log_id, operation,
       TO_CHAR(changed_at, 'HH24:MI:SS') AS at_time,
       changed_by, total_orders, open_orders, revenue_done
FROM   order_log
ORDER  BY log_id;

-- 7.2 all database objects of the project
SELECT object_type, COUNT(*) AS objects
FROM   user_objects
WHERE  object_type IN ('TABLE','VIEW','SEQUENCE','TRIGGER','SYNONYM','INDEX')
GROUP  BY object_type
ORDER  BY object_type;

-- 7.3 does Oracle really use our index? (execution plan)
EXPLAIN PLAN FOR
SELECT * FROM orders WHERE status = 'NEW' ORDER BY order_date;

SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY);
