# Video demo script (target 4:30, hard limit 5:00)

Record the screen with MySQL Workbench (or a terminal) and this repository open. Run `scripts/run_all.sh` once **before** recording so the database is fresh.

| Time | Show on screen | Say (roughly) |
|---|---|---|
| 0:00–0:20 | GitHub repo front page | Name, module B103, project: a relational database for a chain of three hotels, built in MySQL 8. |
| 0:20–1:00 | `docs/er_diagram.png` | 13 tables. Walk the core path: guest → booking → booking_room → room → room_type / hotel. Point out the two junction tables (room_type_amenity, booking_room) and the one-to-one-or-none review. |
| 1:00–1:40 | `sql/01_schema.sql` | Show the PK, FK, UNIQUE and CHECK constraints on `booking_room`. Explain the price snapshot and why `booking` has no total column (3NF). Show the 5 secondary indexes at the bottom. |
| 1:40–2:00 | Terminal: `./scripts/run_all.sh -u root -p` | One command builds everything: schema, routines, triggers, views and 4,000 seeded bookings. |
| 2:00–2:50 | Run `06_crud_operations.sql` section by section | Create a guest, search availability, book through `sp_create_booking`, show the itemised bill, extend the stay, price rise does not change the bill, cancel with refund. |
| 2:50–3:40 | Run 3 queries from `07_advanced_queries.sql`: Q3, Q5, Q7 | Recursive CTE for occupancy, RANK for top guests, running total and LAG for revenue trend. One sentence each on the business value. |
| 3:40–4:10 | Run T1, T2 and T11 from `09_constraint_tests.sql` | Double booking rejected, back-to-back stay accepted, illegal status change rejected. |
| 4:10–4:30 | `outputs/08_optimisation.txt`, O2 | Without the index: full scan of 4,425 rows. With it: range scan of about 100. Close with one future improvement. |

Tips: zoom the editor to 130 % or more, hide unrelated windows, and do one rehearsal with a timer.
