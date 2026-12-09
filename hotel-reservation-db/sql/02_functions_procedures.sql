-- =====================================================================
--  Hotel Reservation System  |  02_functions_procedures.sql
--  Stored functions and procedures that hold the business logic.
--  Run with the mysql command-line client (uses DELIMITER).
-- =====================================================================
USE hotel_reservation;
SET NAMES utf8mb4;

DROP FUNCTION  IF EXISTS fn_is_room_free;
DROP FUNCTION  IF EXISTS fn_booking_total;
DROP FUNCTION  IF EXISTS fn_booking_paid;
DROP PROCEDURE IF EXISTS sp_find_available_rooms;
DROP PROCEDURE IF EXISTS sp_create_booking;
DROP PROCEDURE IF EXISTS sp_cancel_booking;
DROP PROCEDURE IF EXISTS sp_check_out;

DELIMITER $$

-- ---------------------------------------------------------------------
-- fn_is_room_free: 1 if no active booking of the room overlaps the
-- half-open interval [p_in, p_out). Two stays overlap when each one
-- starts before the other ends. A guest checking out on the day the
-- next guest checks in is NOT a clash.
-- p_ignore_id lets an UPDATE ignore the row being changed.
-- ---------------------------------------------------------------------
CREATE FUNCTION fn_is_room_free(p_room_id INT UNSIGNED,
                                p_in DATE, p_out DATE,
                                p_ignore_id INT UNSIGNED)
RETURNS TINYINT
READS SQL DATA
BEGIN
    DECLARE v_clashes INT;
    SELECT COUNT(*) INTO v_clashes
    FROM   booking_room br
    JOIN   booking b ON b.booking_id = br.booking_id
    WHERE  br.room_id = p_room_id
      AND  b.status <> 'cancelled'
      AND  br.check_in_date  < p_out
      AND  br.check_out_date > p_in
      AND  br.booking_room_id <> IFNULL(p_ignore_id, 0);
    RETURN IF(v_clashes = 0, 1, 0);
END$$

-- ---------------------------------------------------------------------
-- fn_booking_total: room nights x snapshot rate + extra services
-- ---------------------------------------------------------------------
CREATE FUNCTION fn_booking_total(p_booking_id INT UNSIGNED)
RETURNS DECIMAL(10,2)
READS SQL DATA
BEGIN
    DECLARE v_rooms    DECIMAL(10,2);
    DECLARE v_services DECIMAL(10,2);

    SELECT IFNULL(SUM(DATEDIFF(check_out_date, check_in_date) * nightly_rate), 0)
      INTO v_rooms
      FROM booking_room WHERE booking_id = p_booking_id;

    SELECT IFNULL(SUM(quantity * unit_price), 0)
      INTO v_services
      FROM booking_service WHERE booking_id = p_booking_id;

    RETURN v_rooms + v_services;
END$$

-- ---------------------------------------------------------------------
-- fn_booking_paid: money actually held (completed, not refunded)
-- ---------------------------------------------------------------------
CREATE FUNCTION fn_booking_paid(p_booking_id INT UNSIGNED)
RETURNS DECIMAL(10,2)
READS SQL DATA
BEGIN
    DECLARE v_paid DECIMAL(10,2);
    SELECT IFNULL(SUM(amount), 0) INTO v_paid
      FROM payment
     WHERE booking_id = p_booking_id AND status = 'completed';
    RETURN v_paid;
END$$

-- ---------------------------------------------------------------------
-- sp_find_available_rooms: rooms in a hotel that are bookable for the
-- dates and big enough for the party, cheapest first.
-- ---------------------------------------------------------------------
CREATE PROCEDURE sp_find_available_rooms(IN p_hotel_id INT UNSIGNED,
                                         IN p_in DATE, IN p_out DATE,
                                         IN p_guests TINYINT UNSIGNED)
BEGIN
    IF p_out <= p_in THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Check-out must be after check-in';
    END IF;

    SELECT r.room_id, r.room_number, r.floor, rt.name AS room_type,
           rt.max_occupancy, rt.base_price,
           DATEDIFF(p_out, p_in) * rt.base_price AS quote_total
    FROM   room r
    JOIN   room_type rt ON rt.room_type_id = r.room_type_id
    WHERE  r.hotel_id = p_hotel_id
      AND  r.status = 'available'
      AND  rt.max_occupancy >= p_guests
      AND  NOT EXISTS (                       -- anti-join on clashes
             SELECT 1
             FROM   booking_room br
             JOIN   booking b ON b.booking_id = br.booking_id
             WHERE  br.room_id = r.room_id
               AND  b.status <> 'cancelled'
               AND  br.check_in_date  < p_out
               AND  br.check_out_date > p_in)
    ORDER  BY rt.base_price, r.room_number;
END$$

-- ---------------------------------------------------------------------
-- sp_create_booking: validates and creates a one-room booking inside
-- a transaction. SELECT ... FOR UPDATE locks the room row so two
-- clerks cannot sell the same room at the same moment.
-- ---------------------------------------------------------------------
CREATE PROCEDURE sp_create_booking(IN  p_guest_id  INT UNSIGNED,
                                   IN  p_room_id   INT UNSIGNED,
                                   IN  p_in        DATE,
                                   IN  p_out       DATE,
                                   IN  p_guests    TINYINT UNSIGNED,
                                   IN  p_staff_id  INT UNSIGNED,
                                   OUT p_booking_id INT UNSIGNED)
BEGIN
    DECLARE v_status   VARCHAR(20);
    DECLARE v_capacity TINYINT UNSIGNED;
    DECLARE v_price    DECIMAL(8,2);

    -- any error: undo everything, then re-raise to the caller
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    IF p_in < CURDATE() THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Check-in date is in the past';
    END IF;

    START TRANSACTION;

    SELECT r.status, rt.max_occupancy, rt.base_price
      INTO v_status, v_capacity, v_price
      FROM room r JOIN room_type rt ON rt.room_type_id = r.room_type_id
     WHERE r.room_id = p_room_id
       FOR UPDATE;

    IF v_status IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Room does not exist';
    ELSEIF v_status <> 'available' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Room is not in service';
    ELSEIF p_guests > v_capacity THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Too many guests for this room';
    END IF;

    INSERT INTO booking (guest_id, created_by_staff, status, num_guests)
    VALUES (p_guest_id, p_staff_id, 'confirmed', p_guests);
    SET p_booking_id = LAST_INSERT_ID();

    -- the overlap trigger on booking_room makes the final check
    INSERT INTO booking_room (booking_id, room_id, check_in_date,
                              check_out_date, nightly_rate)
    VALUES (p_booking_id, p_room_id, p_in, p_out, v_price);

    COMMIT;
END$$

-- ---------------------------------------------------------------------
-- sp_cancel_booking: cancellation policy
--   * free cancellation if first check-in is 7+ days away
--     -> completed payments are marked refunded
--   * later than that, the booking is cancelled but nothing refunded
-- ---------------------------------------------------------------------
CREATE PROCEDURE sp_cancel_booking(IN p_booking_id INT UNSIGNED)
BEGIN
    DECLARE v_status   VARCHAR(20);
    DECLARE v_first_in DATE;

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    START TRANSACTION;

    SELECT status INTO v_status
      FROM booking WHERE booking_id = p_booking_id FOR UPDATE;

    IF v_status IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Booking not found';
    ELSEIF v_status NOT IN ('pending','confirmed') THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Only pending or confirmed bookings can be cancelled';
    END IF;

    SELECT MIN(check_in_date) INTO v_first_in
      FROM booking_room WHERE booking_id = p_booking_id;

    UPDATE booking SET status = 'cancelled' WHERE booking_id = p_booking_id;

    IF DATEDIFF(v_first_in, CURDATE()) >= 7 THEN
        UPDATE payment SET status = 'refunded'
         WHERE booking_id = p_booking_id AND status = 'completed';
        SELECT p_booking_id AS booking_id, 'cancelled - full refund' AS outcome;
    ELSE
        SELECT p_booking_id AS booking_id, 'cancelled - no refund (late)' AS outcome;
    END IF;

    COMMIT;
END$$

-- ---------------------------------------------------------------------
-- sp_check_out: only allowed once the balance is fully paid
-- ---------------------------------------------------------------------
CREATE PROCEDURE sp_check_out(IN p_booking_id INT UNSIGNED)
BEGIN
    DECLARE v_balance DECIMAL(10,2);

    SET v_balance = fn_booking_total(p_booking_id) - fn_booking_paid(p_booking_id);

    IF v_balance > 0 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Outstanding balance - take payment before check-out';
    END IF;

    UPDATE booking SET status = 'checked_out' WHERE booking_id = p_booking_id;
    SELECT p_booking_id AS booking_id, 'checked out' AS outcome;
END$$

DELIMITER ;
