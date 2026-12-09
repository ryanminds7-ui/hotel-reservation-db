-- =====================================================================
--  Hotel Reservation System  |  03_triggers.sql
--  Rules that a CHECK constraint cannot express because they look at
--  other rows or other tables. MySQL has no exclusion constraint, so
--  double-booking is prevented here.
-- =====================================================================
USE hotel_reservation;
SET NAMES utf8mb4;

DROP TRIGGER IF EXISTS trg_br_no_overlap_ins;
DROP TRIGGER IF EXISTS trg_br_no_overlap_upd;
DROP TRIGGER IF EXISTS trg_booking_status_flow;
DROP TRIGGER IF EXISTS trg_payment_not_cancelled;
DROP TRIGGER IF EXISTS trg_review_after_stay;

DELIMITER $$

-- 1. No double-booking of a room (insert)
CREATE TRIGGER trg_br_no_overlap_ins
BEFORE INSERT ON booking_room
FOR EACH ROW
BEGIN
    IF fn_is_room_free(NEW.room_id, NEW.check_in_date,
                       NEW.check_out_date, NULL) = 0 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Room already booked for some of these dates';
    END IF;
END$$

-- 2. No double-booking of a room (date or room change)
CREATE TRIGGER trg_br_no_overlap_upd
BEFORE UPDATE ON booking_room
FOR EACH ROW
BEGIN
    IF fn_is_room_free(NEW.room_id, NEW.check_in_date,
                       NEW.check_out_date, OLD.booking_room_id) = 0 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Room already booked for some of these dates';
    END IF;
END$$

-- 3. Booking status may only move forward:
--    pending -> confirmed -> checked_in -> checked_out
--    pending/confirmed -> cancelled
CREATE TRIGGER trg_booking_status_flow
BEFORE UPDATE ON booking
FOR EACH ROW
BEGIN
    IF NEW.status <> OLD.status AND NOT (
          (OLD.status = 'pending'    AND NEW.status IN ('confirmed','cancelled'))
       OR (OLD.status = 'confirmed'  AND NEW.status IN ('checked_in','cancelled'))
       OR (OLD.status = 'checked_in' AND NEW.status = 'checked_out')
    ) THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Illegal booking status change';
    END IF;
END$$

-- 4. No new payments against a cancelled booking
CREATE TRIGGER trg_payment_not_cancelled
BEFORE INSERT ON payment
FOR EACH ROW
BEGIN
    IF (SELECT status FROM booking WHERE booking_id = NEW.booking_id) = 'cancelled' THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Cannot take payment for a cancelled booking';
    END IF;
END$$

-- 5. Guests may only review a stay they have completed
CREATE TRIGGER trg_review_after_stay
BEFORE INSERT ON review
FOR EACH ROW
BEGIN
    IF (SELECT status FROM booking WHERE booking_id = NEW.booking_id) <> 'checked_out' THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Reviews are only allowed after check-out';
    END IF;
END$$

DELIMITER ;
