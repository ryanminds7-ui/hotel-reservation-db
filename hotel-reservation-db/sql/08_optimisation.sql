-- =====================================================================
--  Hotel Reservation System  |  08_optimisation.sql
--  Shows the effect of the secondary indexes created in 01_schema.sql.
--  Each query is EXPLAINed twice: once forced to ignore the index
--  (IGNORE INDEX) and once normally. Compare `type`, `key` and `rows`.
--    type = ALL   -> full table scan (reads every row)
--    type = ref / range -> index lookup (reads only matching rows)
-- =====================================================================
USE hotel_reservation;
SET NAMES utf8mb4;

-- Make sure the optimiser has fresh statistics
ANALYZE TABLE booking_room, guest, booking, payment;

-- ---------------------------------------------------------------------
-- O1. Arrivals for one day  ->  ix_br_checkin
-- ---------------------------------------------------------------------
EXPLAIN SELECT * FROM booking_room IGNORE INDEX (ix_br_checkin)
        WHERE check_in_date = '2026-11-24';
EXPLAIN SELECT * FROM booking_room
        WHERE check_in_date = '2026-11-24';

-- ---------------------------------------------------------------------
-- O2. Availability / overlap test for one room  ->  ix_br_room_dates
--     (InnoDB also reuses this index for the room_id foreign key, so no
--     separate FK index is created)
--     (the query run by the double-booking trigger on every insert)
-- ---------------------------------------------------------------------
EXPLAIN SELECT COUNT(*) FROM booking_room IGNORE INDEX (ix_br_room_dates)
        WHERE room_id = 12 AND check_in_date < '2027-01-10' AND check_out_date > '2027-01-05';
EXPLAIN SELECT COUNT(*) FROM booking_room
        WHERE room_id = 12 AND check_in_date < '2027-01-10' AND check_out_date > '2027-01-05';

-- ---------------------------------------------------------------------
-- O3. Guest search by surname  ->  ix_guest_name
-- ---------------------------------------------------------------------
EXPLAIN SELECT guest_id, first_name, last_name FROM guest IGNORE INDEX (ix_guest_name)
        WHERE last_name = 'Weber';
EXPLAIN SELECT guest_id, first_name, last_name FROM guest
        WHERE last_name = 'Weber';

-- ---------------------------------------------------------------------
-- O4. Completed payments in a month  ->  ix_payment_status_dt
-- ---------------------------------------------------------------------
EXPLAIN SELECT SUM(amount) FROM payment IGNORE INDEX (ix_payment_status_dt)
        WHERE status = 'completed' AND paid_at >= '2026-10-01' AND paid_at < '2026-11-01';
EXPLAIN SELECT SUM(amount) FROM payment
        WHERE status = 'completed' AND paid_at >= '2026-10-01' AND paid_at < '2026-11-01';

-- ---------------------------------------------------------------------
-- O5. All indexes on the busiest table
-- ---------------------------------------------------------------------
SELECT index_name, GROUP_CONCAT(column_name ORDER BY seq_in_index) AS columns,
       IF(non_unique = 0, 'UNIQUE', 'NON-UNIQUE') AS kind
FROM   information_schema.statistics
WHERE  table_schema = 'hotel_reservation' AND table_name = 'booking_room'
GROUP  BY index_name, non_unique
ORDER  BY index_name;
