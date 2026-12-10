# Hotel Reservation System: Relational Database (MySQL)

B103 Databases & Big Data: individual project.

A normalised (3NF) MySQL database for a chain of three hotels. It manages rooms, room types, amenities, guests, staff, multi-room bookings, payments, extra services and reviews. Business rules are enforced in the database itself, through constraints, triggers and transactional stored procedures, so every application that uses it gets the same guarantees.

* **Video demo:** (https://youtu.be/1QOTiKzDWYo)
* **Report:** (https://github.com/ryanminds7-ui/hotel-reservation-db/blob/main/B103%20Databases%20%26%20Big%20Data%20%E2%80%93%20Ryan's%20Individual%20Project%20Report_%20Hotel%20Reservation%20System.pdf)

![ER diagram](docs/er_diagram.png)

## Features

| Area | What is implemented |
|---|---|
| Schema | 13 InnoDB tables, surrogate PKs, 13 FKs with chosen `ON DELETE` actions, UNIQUE and 14 CHECK constraints, ENUM domains |
| Integrity | Triggers stop double-booking, illegal status changes, payments on cancelled bookings, and reviews before check-out |
| Business logic | `sp_find_available_rooms`, `sp_create_booking` (transaction + row lock), `sp_cancel_booking` (refund policy), `sp_check_out`; functions `fn_booking_total`, `fn_booking_paid`, `fn_is_room_free` |
| Views | `v_booking_summary` (amount due, paid, balance), `v_room_directory` (rooms with amenities) |
| Performance | 5 targeted secondary indexes, with an EXPLAIN comparison before and after |
| Sample data | Reproducible generator: 3 hotels, 45 rooms, 400 guests, 4,000 bookings, 5,400+ payments, 1,800+ reviews |
| Queries | Full CRUD walk-through plus 13 reporting queries (joins, aggregation, HAVING, subqueries, CTEs, recursive CTE, window functions) |
| Tests | 20 negative and positive constraint tests |

## Quick start

Requirements: MySQL 8.0.16 or later (or MariaDB 10.5+) and the `mysql` command-line client.

```bash
git clone <this-repo-url>
cd hotel-reservation-db
./scripts/run_all.sh -u root -p        # builds the DB and writes outputs/
```

Windows / MySQL Workbench: open and execute the files in `sql/` in numeric order (01 to 05 build the database; 06 to 09 are the demos). Run `09_constraint_tests.sql` with *"Continue SQL script execution on errors"* enabled.

To regenerate the sample data: `python3 scripts/generate_seed.py > sql/05_seed.sql`

## Repository layout

```
sql/
  01_schema.sql               tables, keys, constraints, indexes
  02_functions_procedures.sql stored functions and procedures
  03_triggers.sql             cross-row / cross-table business rules
  04_views.sql                reporting views
  05_seed.sql                 generated sample data (do not edit)
  06_crud_operations.sql      Create / Read / Update / Delete walk-through
  07_advanced_queries.sql     13 business reporting queries
  08_optimisation.sql         EXPLAIN with and without indexes
  09_constraint_tests.sql     20 constraint and business-rule tests
scripts/
  run_all.sh                  build + run everything, save outputs
  generate_seed.py            deterministic sample-data generator
docs/
  er_diagram.mmd / .png / .svg
  normalisation.md            1NF -> 3NF/BCNF walk-through and design decisions
  video_script.md             timed plan for the demo video
outputs/                      captured results of scripts 06-09
```

## Data model in one paragraph

A **hotel** has many **rooms**; each room belongs to one **room_type**, which sets capacity, base price and (through **room_type_amenity**) its **amenities**. A **guest** makes **bookings**, either online or through a **staff** member. A booking reserves one or more rooms through **booking_room**, which stores the dates and the nightly rate agreed at the time of sale. Money comes in through **payment**, extras are recorded in **booking_service**, and a completed stay can receive one **review**.

## Key business rules

1. A room can never be double-booked. Stays are half-open intervals, so a guest can arrive on the day the previous one leaves.
2. Booking status only moves forward: `pending → confirmed → checked_in → checked_out`, or `pending/confirmed → cancelled`.
3. Cancelling 7 or more days before arrival refunds completed payments; a later cancellation does not.
4. Check-out is refused while any balance is outstanding.
5. Reviews are allowed only after check-out, one per booking.
6. Bookings and payments are never hard-deleted; financial history is kept.

## Sample data note

Booking statuses in the seed are calculated relative to the reference date **2026-11-24**. The demo queries use `SET @today = '2026-11-24'` so their results are reproducible.
