-- =====================================================================
--  Hotel Reservation System  |  06_crud_operations.sql
--  Walk-through of Create / Read / Update / Delete on the main entities,
--  in the order a front-desk clerk would perform them.
--  Run AFTER 01-05. It changes data, so re-run scripts/run_all.sh to reset.
-- =====================================================================
USE hotel_reservation;
SET NAMES utf8mb4;

-- =====================================================================
-- CREATE
-- =====================================================================

-- C1. Register a new guest
INSERT INTO guest (first_name, last_name, email, phone, date_of_birth, nationality)
VALUES ('Clara', 'Hartmann', 'clara.hartmann@mail.example',
        '+49 151 2345678', '1994-03-17', 'DE');
SET @new_guest = LAST_INSERT_ID();

-- C2. Find a free room: Spree Riverside (hotel 1), 3 nights, 2 people
CALL sp_find_available_rooms(1, '2027-05-14', '2027-05-17', 2);

-- C3. Book the cheapest suitable room through the transactional procedure
--     (validates dates, capacity, room status; trigger blocks overlaps)
SET @room = (SELECT r.room_id FROM room r
             JOIN room_type rt ON rt.room_type_id = r.room_type_id
             WHERE r.hotel_id = 1 AND r.status = 'available'
               AND rt.max_occupancy >= 2
               AND fn_is_room_free(r.room_id, '2027-05-14', '2027-05-17', NULL)
             ORDER BY rt.base_price, r.room_number LIMIT 1);
CALL sp_create_booking(@new_guest, @room, '2027-05-14', '2027-05-17', 2, 2, @new_booking);
SELECT @new_booking AS new_booking_id;

-- C4. Pre-book breakfast for both guests on the first morning
INSERT INTO booking_service (booking_id, service_id, quantity, unit_price, used_on)
SELECT @new_booking, service_id, 2, price, '2027-05-15'
FROM   service WHERE name = 'Breakfast buffet';

-- C5. Take a 30 % deposit
INSERT INTO payment (booking_id, amount, method, status, transaction_ref)
VALUES (@new_booking, ROUND(fn_booking_total(@new_booking) * 0.30, 2),
        'credit_card', 'completed', CONCAT('TXN-DEMO-', @new_booking));

-- =====================================================================
-- READ
-- =====================================================================

-- R1. Front-desk lookup by surname (uses ix_guest_name)
SELECT guest_id, first_name, last_name, email, phone
FROM   guest
WHERE  last_name = 'Hartmann';

-- R2. Full picture of the new booking: rooms, dates, money
SELECT * FROM v_booking_summary WHERE booking_id = @new_booking;

-- R3. Itemised bill (rooms + services) for the same booking
SELECT 'Room' AS item_type,
       CONCAT(rt.name, ' #', r.room_number) AS item,
       DATEDIFF(br.check_out_date, br.check_in_date) AS qty,
       br.nightly_rate AS unit_price,
       DATEDIFF(br.check_out_date, br.check_in_date) * br.nightly_rate AS line_total
FROM   booking_room br
JOIN   room r       ON r.room_id = br.room_id
JOIN   room_type rt ON rt.room_type_id = r.room_type_id
WHERE  br.booking_id = @new_booking
UNION ALL
SELECT 'Service', s.name, bs.quantity, bs.unit_price, bs.quantity * bs.unit_price
FROM   booking_service bs
JOIN   service s ON s.service_id = bs.service_id
WHERE  bs.booking_id = @new_booking;

-- R4. Room directory with amenities (view)
SELECT * FROM v_room_directory WHERE hotel = 'Spree Riverside Hotel' LIMIT 6;

-- =====================================================================
-- UPDATE
-- =====================================================================

-- U1. Guest changes phone number
UPDATE guest SET phone = '+49 160 9876543' WHERE guest_id = @new_guest;

-- U2. Guest extends the stay by one night. The overlap trigger re-checks
--     availability for the new dates before allowing the change.
UPDATE booking_room
SET    check_out_date = DATE_ADD(check_out_date, INTERVAL 1 DAY)
WHERE  booking_id = @new_booking;

-- U3. Annual price rise of 5 % for Double rooms. Existing bookings keep
--     their snapshot nightly_rate, so the bill above does not change.
UPDATE room_type SET base_price = ROUND(base_price * 1.05, 2) WHERE name = 'Double';
SELECT name, base_price FROM room_type WHERE name = 'Double';
SELECT booking_id, nightly_rate FROM booking_room WHERE booking_id = @new_booking;

-- U4. Take a room out of service for repairs
UPDATE room SET status = 'maintenance'
WHERE  hotel_id = 3 AND room_number = '305';

-- U5. Status flow: confirm a pending booking
SET @pending = (SELECT MIN(booking_id) FROM booking WHERE status = 'pending');
UPDATE booking SET status = 'confirmed' WHERE booking_id = @pending;

SELECT * FROM v_booking_summary WHERE booking_id IN (@new_booking, @pending);

-- =====================================================================
-- DELETE
-- =====================================================================

-- D1. Remove a service line added by mistake
DELETE FROM booking_service
WHERE  booking_id = @new_booking
  AND  service_id = (SELECT service_id FROM service WHERE name = 'Breakfast buffet');

-- D2. Delete a guest who registered but never booked (GDPR erasure).
--     A guest WITH bookings is protected by ON DELETE RESTRICT
--     (see 09_constraint_tests.sql).
INSERT INTO guest (first_name, last_name, email)
VALUES ('Test', 'Account', 'test.account@mail.example');
DELETE FROM guest WHERE email = 'test.account@mail.example';

-- D3. Bookings are never hard-deleted: they are cancelled, which keeps
--     the payment trail. The procedure applies the refund policy.
CALL sp_cancel_booking(@new_booking);
SELECT booking_id, status FROM booking WHERE booking_id = @new_booking;
SELECT payment_id, amount, status FROM payment WHERE booking_id = @new_booking;
