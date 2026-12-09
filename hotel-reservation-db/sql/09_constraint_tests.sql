-- =====================================================================
--  Hotel Reservation System  |  09_constraint_tests.sql
--  Negative tests: every statement marked EXPECT ERROR must be rejected
--  by a constraint, trigger or procedure. Run with --force so the
--  client continues after each expected error:
--      mysql --force -u root -p < sql/09_constraint_tests.sql
--  Part A runs inside a transaction that is rolled back at the end, so
--  the data is left unchanged.
-- =====================================================================
USE hotel_reservation;
SET NAMES utf8mb4;

-- pick a future, active stay to clash with
SELECT br.room_id, br.check_in_date, br.check_out_date
  INTO @room, @in, @out
  FROM booking_room br JOIN booking b ON b.booking_id = br.booking_id
 WHERE b.status = 'confirmed' ORDER BY br.check_in_date LIMIT 1;
SET @done_booking  = (SELECT MIN(booking_id) FROM booking WHERE status = 'checked_out');
SET @future_booking = (SELECT MIN(booking_id) FROM booking WHERE status = 'confirmed');
SET @cancelled     = (SELECT MIN(booking_id) FROM booking WHERE status = 'cancelled');

START TRANSACTION;
INSERT INTO booking (guest_id, status, num_guests) VALUES (1, 'confirmed', 1);
SET @b = LAST_INSERT_ID();

SELECT 'T1 overlapping stay in an occupied room -> EXPECT ERROR (trigger)' AS test;
INSERT INTO booking_room (booking_id, room_id, check_in_date, check_out_date, nightly_rate)
VALUES (@b, @room, @in, DATE_ADD(@in, INTERVAL 1 DAY), 100);

SELECT 'T2 back-to-back stay (arrive on the day the last guest leaves) -> EXPECT SUCCESS' AS test;
INSERT INTO booking_room (booking_id, room_id, check_in_date, check_out_date, nightly_rate)
VALUES (@b, @room, @out, DATE_ADD(@out, INTERVAL 1 DAY), 100);
SELECT ROW_COUNT() AS rows_inserted;

SELECT 'T3 check-out before check-in -> EXPECT ERROR (CHECK ck_br_dates)' AS test;
INSERT INTO booking_room (booking_id, room_id, check_in_date, check_out_date, nightly_rate)
VALUES (@b, 1, '2027-06-10', '2027-06-08', 100);

SELECT 'T4 room that does not exist -> EXPECT ERROR (FK fk_br_room)' AS test;
INSERT INTO booking_room (booking_id, room_id, check_in_date, check_out_date, nightly_rate)
VALUES (@b, 9999, '2027-06-10', '2027-06-12', 100);

SELECT 'T5 duplicate guest e-mail -> EXPECT ERROR (UNIQUE uq_guest_email)' AS test;
INSERT INTO guest (first_name, last_name, email)
SELECT 'Copy', 'Cat', email FROM guest WHERE guest_id = 1;

SELECT 'T6 malformed e-mail -> EXPECT ERROR (CHECK ck_guest_email)' AS test;
INSERT INTO guest (first_name, last_name, email) VALUES ('No', 'At', 'not-an-email');

SELECT 'T7 review rating 6 -> EXPECT ERROR (CHECK ck_review_rating)' AS test;
DELETE FROM review WHERE booking_id = @done_booking;
INSERT INTO review (booking_id, rating) VALUES (@done_booking, 6);

SELECT 'T8 review before the stay is over -> EXPECT ERROR (trigger)' AS test;
INSERT INTO review (booking_id, rating) VALUES (@future_booking, 5);

SELECT 'T9 negative payment -> EXPECT ERROR (CHECK ck_payment_amount)' AS test;
INSERT INTO payment (booking_id, amount, method, transaction_ref)
VALUES (@future_booking, -50, 'cash', 'TXN-NEG');

SELECT 'T10 payment for a cancelled booking -> EXPECT ERROR (trigger)' AS test;
INSERT INTO payment (booking_id, amount, method, transaction_ref)
VALUES (@cancelled, 50, 'cash', 'TXN-CANCELLED');

SELECT 'T11 re-open a checked-out booking -> EXPECT ERROR (status-flow trigger)' AS test;
UPDATE booking SET status = 'confirmed' WHERE booking_id = @done_booking;

SELECT 'T12 delete a guest who has bookings -> EXPECT ERROR (FK ON DELETE RESTRICT)' AS test;
DELETE FROM guest WHERE guest_id = 1;

SELECT 'T13 delete a hotel that has rooms -> EXPECT ERROR (FK ON DELETE RESTRICT)' AS test;
DELETE FROM hotel WHERE hotel_id = 1;

SELECT 'T14 delete a booking that has payments -> EXPECT ERROR (FK fk_payment_booking)' AS test;
DELETE FROM booking WHERE booking_id = @done_booking;

SELECT 'T15 hotel with 7 stars -> EXPECT ERROR (CHECK ck_hotel_stars)' AS test;
UPDATE hotel SET star_rating = 7 WHERE hotel_id = 1;

ROLLBACK;

-- ---------------------------------------------------------------------
-- Part B: procedure-level business rules (procedures manage their own
-- transactions, so they run outside the block above)
-- ---------------------------------------------------------------------
SELECT 'T16 five guests in a single room -> EXPECT ERROR (sp_create_booking)' AS test;
CALL sp_create_booking(1, 1, '2027-06-01', '2027-06-03', 5, NULL, @x);

SELECT 'T17 booking in the past -> EXPECT ERROR (sp_create_booking)' AS test;
CALL sp_create_booking(1, 1, '2020-01-01', '2020-01-03', 1, NULL, @x);

SELECT 'T18 room under maintenance -> EXPECT ERROR (sp_create_booking)' AS test;
SET @maint = (SELECT MIN(room_id) FROM room WHERE status = 'maintenance');
CALL sp_create_booking(1, @maint, '2027-06-01', '2027-06-03', 1, NULL, @x);

SELECT 'T19 check-out with unpaid balance -> EXPECT ERROR (sp_check_out)' AS test;
SET @inhouse = (SELECT MIN(booking_id) FROM booking WHERE status = 'checked_in');
CALL sp_check_out(@inhouse);

SELECT 'T20 cancel a stay that already happened -> EXPECT ERROR (sp_cancel_booking)' AS test;
CALL sp_cancel_booking(@done_booking);

SELECT 'Data unchanged check' AS test,
       (SELECT COUNT(*) FROM booking) AS bookings,
       (SELECT COUNT(*) FROM guest)   AS guests;
