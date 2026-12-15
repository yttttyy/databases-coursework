# Auto Service Database — Databases course work

An Oracle database for a car repair shop: clients and their cars, mechanics,
a catalogue of services and repair orders. Built step by step in four
homeworks and compiled into one course work.

DBMS: **Oracle** (tested target: [Oracle LiveSQL](https://livesql.oracle.com/)).
Data uses Lithuanian formats: plates `ABC 123`, phones `+3706XXXXXXX`, prices in EUR.

## Schema

9 tables, 7 foreign keys:

```
CLIENTS 1──N CARS N──1 CAR_MODELS
              │
              1
              │
              N
            ORDERS 1──N ORDER_ITEMS N──1 SERVICES
              ┆                 │
              ┆                 N
         (trigger)              │
              ┆                 1
          ORDER_LOG         MECHANICS N──1 SPECIALIZATIONS
```

| Table | Holds |
|---|---|
| `CLIENTS` | Car owners; phone and e-mail validated by regex |
| `CAR_MODELS` | Catalogue of makes and models |
| `CARS` | Plate, VIN, year; owned by a client, of a model |
| `SPECIALIZATIONS` | What a mechanic is trained for |
| `MECHANICS` | Staff and their hourly rate |
| `SERVICES` | Catalogue of works with standard hours |
| `ORDERS` | A visit: car, date, status |
| `ORDER_ITEMS` | Lines of work: service, mechanic, hours, frozen rate, cost |
| `ORDER_LOG` | Shop statistics written by the statement-level trigger |

## Files

| File | What it is |
|---|---|
| `coursework_build.sql` | **The course work.** Builds the final database from scratch: sequences, tables, constraints, indexes, synonyms, views, triggers, reference data and a PL/SQL bulk load (~200 clients, ~270 cars, ~1,200 orders). Re-runnable. |
| `coursework_demo.sql` | Queries for the live defense: SELECT / JOIN, INSERT, UPDATE, DELETE, reports, constraint violations, trigger log, execution plan. Run block by block. |
| `hw1_autoservice.sql` | HW1 — 5 tables, PK/FK, seed data, INSERT/SELECT/UPDATE/DELETE drafts |
| `hw2_autoservice.sql` | HW2 — sequences, indexes, synonyms and aliases, regular expressions, views |
| `hw3_autoservice.sql` | HW3 — normalization with `ALTER TABLE` and data migration |
| `hw4_autoservice.sql` | HW4 — row-level and statement-level triggers |
| `defense_qa.md` | Likely defense questions with short answers (in Russian) |
| `*.txt` | The original task descriptions |

## How to run

**Course work:** run `coursework_build.sql`, then the blocks of `coursework_demo.sql` one by one.

**Homeworks, step by step:** run `hw1` → `hw2` → `hw3` → `hw4` in the same worksheet; each one builds on the previous.

## What each homework adds

- **HW1** — primary, foreign and unique keys, `CHECK` constraints; child rows are deleted before parents (`ORA-02292` otherwise).
- **HW2** — sequences as column `DEFAULT`s; indexes on foreign keys, on `(status, order_date)` and on `UPPER(last_name)`; synonyms `customers`, `vehicles`, `staff`; `REGEXP_LIKE` checks for plate, VIN, phone and e-mail; views `v_order_details`, `v_order_totals`, `v_mechanic_revenue`.
- **HW3** — `ORDERS` split into `ORDERS` + `ORDER_ITEMS` (one visit, many services), `CAR_MODELS` (removes car → model → make), `SPECIALIZATIONS` (removes free-text repetition). `line_cost` is kept on purpose: an old invoice keeps its old price.
- **HW4** — `trg_items_calc_cost` (BEFORE, FOR EACH ROW): `line_cost = hours_spent × hourly_rate`; `trg_orders_stats` (AFTER, statement-level): one `ORDER_LOG` row per DML statement with total orders, open orders and revenue.
