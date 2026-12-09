-- =====================================================================
--  Hotel Reservation System  |  04_views.sql
--  Read-only views that hide join logic from reports and the front desk.
-- =====================================================================
USE hotel_reservation;
SET NAMES utf8mb4;

-- ---------------------------------------------------------------------
-- v_booking_summary: one row per booking with money owed and paid
-- ---------------------------------------------------------------------
CREATE OR REPLACE VIEW v_booking_summary AS
SELECT b.booking_id,
       b.status,
       CONCAT(g.first_name, ' ', g.last_name)          AS guest_name,
       h.name                                           AS hotel,
       MIN(br.check_in_date)                            AS check_in,
       MAX(br.check_out_date)                           AS check_out,
       COUNT(br.room_id)                                AS rooms,
       SUM(DATEDIFF(br.check_out_date, br.check_in_date)) AS room_nights,
       fn_booking_total(b.booking_id)                   AS total_due,
       fn_booking_paid(b.booking_id)                    AS total_paid,
       fn_booking_total(b.booking_id)
         - fn_booking_paid(b.booking_id)                AS balance
FROM   booking b
JOIN   guest g         ON g.guest_id   = b.guest_id
JOIN   booking_room br ON br.booking_id = b.booking_id
JOIN   room r          ON r.room_id    = br.room_id
JOIN   hotel h         ON h.hotel_id   = r.hotel_id
GROUP  BY b.booking_id, b.status, g.first_name, g.last_name, h.name;

-- ---------------------------------------------------------------------
-- v_room_directory: rooms with their type, price and amenity list
-- ---------------------------------------------------------------------
CREATE OR REPLACE VIEW v_room_directory AS
SELECT h.name  AS hotel,
       r.room_number,
       r.floor,
       r.status,
       rt.name AS room_type,
       rt.max_occupancy,
       rt.base_price,
       GROUP_CONCAT(a.name ORDER BY a.name SEPARATOR ', ') AS amenities
FROM   room r
JOIN   hotel h      ON h.hotel_id      = r.hotel_id
JOIN   room_type rt ON rt.room_type_id = r.room_type_id
LEFT   JOIN room_type_amenity rta ON rta.room_type_id = rt.room_type_id
LEFT   JOIN amenity a             ON a.amenity_id     = rta.amenity_id
GROUP  BY h.name, r.room_number, r.floor, r.status,
          rt.name, rt.max_occupancy, rt.base_price;
