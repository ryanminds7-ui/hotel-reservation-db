-- =====================================================================
--  Hotel Reservation System  |  07_advanced_queries.sql
--  Business reporting queries: multi-table joins, aggregation, HAVING,
--  subqueries, CTEs (incl. recursive), and window functions.
--  @today is fixed so results are reproducible against the seed data.
-- =====================================================================
USE hotel_reservation;
SET NAMES utf8mb4;
SET @today = '2026-11-24';

-- ---------------------------------------------------------------------
-- Q1. Front desk: today's arrivals and departures  (5-table join)
-- ---------------------------------------------------------------------
SELECT IF(br.check_in_date = @today, 'ARRIVAL', 'DEPARTURE') AS movement,
       h.name AS hotel, r.room_number, rt.name AS room_type,
       CONCAT(g.first_name, ' ', g.last_name) AS guest,
       b.num_guests, b.special_requests
FROM   booking_room br
JOIN   booking b    ON b.booking_id    = br.booking_id
JOIN   guest g      ON g.guest_id      = b.guest_id
JOIN   room r       ON r.room_id       = br.room_id
JOIN   room_type rt ON rt.room_type_id = r.room_type_id
JOIN   hotel h      ON h.hotel_id      = r.hotel_id
WHERE  b.status <> 'cancelled'
  AND  @today IN (br.check_in_date, br.check_out_date)
ORDER  BY movement, hotel, r.room_number;

-- ---------------------------------------------------------------------
-- Q2. Monthly room revenue per hotel in 2026 (by check-in month)
-- ---------------------------------------------------------------------
SELECT h.name AS hotel,
       DATE_FORMAT(br.check_in_date, '%Y-%m') AS month,
       COUNT(DISTINCT br.booking_id) AS bookings,
       SUM(DATEDIFF(br.check_out_date, br.check_in_date)) AS room_nights,
       SUM(DATEDIFF(br.check_out_date, br.check_in_date) * br.nightly_rate) AS room_revenue
FROM   booking_room br
JOIN   booking b ON b.booking_id = br.booking_id
JOIN   room r    ON r.room_id    = br.room_id
JOIN   hotel h   ON h.hotel_id   = r.hotel_id
WHERE  b.status <> 'cancelled'
  AND  br.check_in_date >= '2026-01-01' AND br.check_in_date < '2027-01-01'
GROUP  BY h.name, month
ORDER  BY h.name, month;

-- ---------------------------------------------------------------------
-- Q3. Occupancy rate per hotel for October 2026.
--     A recursive CTE builds a calendar of nights; each night is joined
--     to the stays covering it. occupancy = room-nights sold / available.
-- ---------------------------------------------------------------------
WITH RECURSIVE nights AS (
    SELECT DATE('2026-10-01') AS night
    UNION ALL
    SELECT night + INTERVAL 1 DAY FROM nights WHERE night < '2026-10-31'
),
capacity AS (
    SELECT hotel_id, COUNT(*) AS rooms FROM room GROUP BY hotel_id
),
sold AS (
    SELECT r.hotel_id, COUNT(*) AS room_nights_sold
    FROM   nights n
    JOIN   booking_room br ON n.night >= br.check_in_date
                          AND n.night <  br.check_out_date
    JOIN   booking b ON b.booking_id = br.booking_id AND b.status <> 'cancelled'
    JOIN   room r    ON r.room_id = br.room_id
    GROUP  BY r.hotel_id
)
SELECT h.name AS hotel,
       c.rooms,
       c.rooms * 31 AS room_nights_available,
       IFNULL(s.room_nights_sold, 0) AS room_nights_sold,
       ROUND(100 * IFNULL(s.room_nights_sold, 0) / (c.rooms * 31), 1) AS occupancy_pct
FROM   hotel h
JOIN   capacity c  ON c.hotel_id = h.hotel_id
LEFT   JOIN sold s ON s.hotel_id = h.hotel_id
ORDER  BY occupancy_pct DESC;

-- ---------------------------------------------------------------------
-- Q4. Room-type KPIs: ADR (average daily rate) and share of revenue
--     (window function over the grouped result)
-- ---------------------------------------------------------------------
SELECT rt.name AS room_type,
       SUM(DATEDIFF(br.check_out_date, br.check_in_date)) AS room_nights,
       ROUND(SUM(DATEDIFF(br.check_out_date, br.check_in_date) * br.nightly_rate)
             / SUM(DATEDIFF(br.check_out_date, br.check_in_date)), 2) AS adr,
       SUM(DATEDIFF(br.check_out_date, br.check_in_date) * br.nightly_rate) AS revenue,
       ROUND(100 * SUM(DATEDIFF(br.check_out_date, br.check_in_date) * br.nightly_rate)
             / SUM(SUM(DATEDIFF(br.check_out_date, br.check_in_date) * br.nightly_rate)) OVER (), 1)
             AS pct_of_revenue
FROM   booking_room br
JOIN   booking b    ON b.booking_id = br.booking_id
JOIN   room r       ON r.room_id = br.room_id
JOIN   room_type rt ON rt.room_type_id = r.room_type_id
WHERE  b.status <> 'cancelled'
GROUP  BY rt.name
ORDER  BY revenue DESC;

-- ---------------------------------------------------------------------
-- Q5. Top 10 guests by lifetime spend, ranked (RANK window function)
-- ---------------------------------------------------------------------
WITH spend AS (
    SELECT b.guest_id, COUNT(*) AS stays, SUM(fn_booking_total(b.booking_id)) AS total_spend
    FROM   booking b
    WHERE  b.status = 'checked_out'
    GROUP  BY b.guest_id
)
SELECT RANK() OVER (ORDER BY s.total_spend DESC) AS spend_rank,
       CONCAT(g.first_name, ' ', g.last_name) AS guest,
       g.nationality, s.stays, s.total_spend
FROM   spend s
JOIN   guest g ON g.guest_id = s.guest_id
ORDER  BY spend_rank
LIMIT  10;

-- ---------------------------------------------------------------------
-- Q6. Guest satisfaction per hotel: average rating, review count and
--     share of 5-star reviews; only hotels with 10+ reviews (HAVING)
-- ---------------------------------------------------------------------
SELECT h.name AS hotel,
       COUNT(*) AS reviews,
       ROUND(AVG(rv.rating), 2) AS avg_rating,
       ROUND(100 * SUM(rv.rating = 5) / COUNT(*), 1) AS pct_five_star,
       SUM(rv.rating <= 2) AS complaints
FROM   review rv
JOIN   booking_room br ON br.booking_id = rv.booking_id
JOIN   room r          ON r.room_id     = br.room_id
JOIN   hotel h         ON h.hotel_id    = r.hotel_id
-- a multi-room booking has one review: count it once per hotel
WHERE  br.booking_room_id = (SELECT MIN(booking_room_id) FROM booking_room
                             WHERE booking_id = rv.booking_id)
GROUP  BY h.name
HAVING COUNT(*) >= 10
ORDER  BY avg_rating DESC;

-- ---------------------------------------------------------------------
-- Q7. Cumulative 2026 revenue and month-on-month change
--     (SUM() OVER and LAG() window functions on completed payments)
-- ---------------------------------------------------------------------
WITH monthly AS (
    SELECT DATE_FORMAT(paid_at, '%Y-%m') AS month, SUM(amount) AS cash_in
    FROM   payment
    WHERE  status = 'completed'
      AND  paid_at >= '2026-01-01' AND paid_at < '2027-01-01'
    GROUP  BY month
)
SELECT month,
       cash_in,
       SUM(cash_in) OVER (ORDER BY month) AS cumulative,
       cash_in - LAG(cash_in) OVER (ORDER BY month) AS change_vs_prev,
       ROUND(100 * (cash_in - LAG(cash_in) OVER (ORDER BY month))
             / LAG(cash_in) OVER (ORDER BY month), 1) AS pct_change
FROM   monthly
ORDER  BY month;

-- ---------------------------------------------------------------------
-- Q8. Cancellation rate and average booking lead time per hotel
--     (conditional aggregation)
-- ---------------------------------------------------------------------
SELECT h.name AS hotel,
       COUNT(*) AS bookings,
       SUM(b.status = 'cancelled') AS cancelled,
       ROUND(100 * SUM(b.status = 'cancelled') / COUNT(*), 1) AS cancel_rate_pct,
       ROUND(AVG(DATEDIFF(f.first_in, b.booking_date)), 1) AS avg_lead_days
FROM   booking b
JOIN   (SELECT booking_id, MIN(check_in_date) AS first_in, MIN(room_id) AS a_room
        FROM booking_room GROUP BY booking_id) f ON f.booking_id = b.booking_id
JOIN   room r  ON r.room_id  = f.a_room
JOIN   hotel h ON h.hotel_id = r.hotel_id
GROUP  BY h.name
ORDER  BY cancel_rate_pct DESC;

-- ---------------------------------------------------------------------
-- Q9. Booking channel: online (no staff) vs front desk
-- ---------------------------------------------------------------------
SELECT IF(b.created_by_staff IS NULL, 'Online', 'Front desk') AS channel,
       COUNT(*) AS bookings,
       ROUND(AVG(fn_booking_total(b.booking_id)), 2) AS avg_booking_value,
       ROUND(AVG(b.num_guests), 2) AS avg_party_size
FROM   booking b
WHERE  b.status <> 'cancelled'
GROUP  BY channel;

-- ---------------------------------------------------------------------
-- Q10. Extra services: revenue, usage and share (window over groups)
-- ---------------------------------------------------------------------
SELECT s.name AS service,
       SUM(bs.quantity) AS units_sold,
       SUM(bs.quantity * bs.unit_price) AS revenue,
       ROUND(100 * SUM(bs.quantity * bs.unit_price)
             / SUM(SUM(bs.quantity * bs.unit_price)) OVER (), 1) AS pct_share
FROM   booking_service bs
JOIN   service s ON s.service_id = bs.service_id
GROUP  BY s.name
ORDER  BY revenue DESC;

-- ---------------------------------------------------------------------
-- Q11. Loyal guests who never left a review (correlated NOT EXISTS)
-- ---------------------------------------------------------------------
SELECT g.guest_id, CONCAT(g.first_name, ' ', g.last_name) AS guest, g.email,
       COUNT(*) AS completed_stays
FROM   guest g
JOIN   booking b ON b.guest_id = g.guest_id AND b.status = 'checked_out'
WHERE  NOT EXISTS (SELECT 1 FROM review rv
                   JOIN booking b2 ON b2.booking_id = rv.booking_id
                   WHERE b2.guest_id = g.guest_id)
GROUP  BY g.guest_id, g.first_name, g.last_name, g.email
HAVING COUNT(*) >= 2
ORDER  BY completed_stays DESC;

-- ---------------------------------------------------------------------
-- Q12. Money at risk: in-house and upcoming bookings with an unpaid
--      balance, largest first (view + filter)
-- ---------------------------------------------------------------------
SELECT booking_id, status, guest_name, hotel, check_in, check_out,
       total_due, total_paid, balance
FROM   v_booking_summary
WHERE  status IN ('pending','confirmed','checked_in')
  AND  balance > 0
ORDER  BY balance DESC
LIMIT  10;

-- ---------------------------------------------------------------------
-- Q13. Each guest's most recent stay (ROW_NUMBER per partition)
-- ---------------------------------------------------------------------
WITH ranked AS (
    SELECT b.guest_id, b.booking_id, br.check_in_date, h.name AS hotel,
           ROW_NUMBER() OVER (PARTITION BY b.guest_id
                              ORDER BY br.check_in_date DESC) AS rn
    FROM   booking b
    JOIN   booking_room br ON br.booking_id = b.booking_id
    JOIN   room r  ON r.room_id  = br.room_id
    JOIN   hotel h ON h.hotel_id = r.hotel_id
    WHERE  b.status = 'checked_out'
)
SELECT CONCAT(g.first_name, ' ', g.last_name) AS guest,
       rk.hotel AS last_hotel, rk.check_in_date AS last_stay,
       DATEDIFF(@today, rk.check_in_date) AS days_since
FROM   ranked rk
JOIN   guest g ON g.guest_id = rk.guest_id
WHERE  rk.rn = 1
ORDER  BY days_since DESC
LIMIT  10;
