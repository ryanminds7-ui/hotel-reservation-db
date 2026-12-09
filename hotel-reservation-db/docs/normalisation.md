# Normalisation and design decisions

## Starting point: one flat "reservations" sheet

A hotel that tracks bookings in a spreadsheet typically keeps one row per booked room:

| booking_ref | guest_name | guest_email | hotel_name | hotel_city | room_no | room_type | type_price | amenities | check_in | check_out | payments | services |
|---|---|---|---|---|---|---|---|---|---|---|---|---|

Problems with this layout:

* **Update anomaly**: a guest's e-mail or a room type's price is repeated on every row; changing it means changing many rows, and missing one leaves the data inconsistent.
* **Insert anomaly**: a new room or room type cannot be recorded until somebody books it.
* **Delete anomaly**: deleting a guest's only booking also deletes the only record of that guest.
* **Repeating groups**: `amenities`, `payments` and `services` hold lists in one cell.

## 1NF: atomic values, no repeating groups

* Each list becomes its own table: `payment`, `booking_service`, and the amenity list becomes `amenity` plus the junction table `room_type_amenity`.
* `guest_name` is split into `first_name`, `last_name`.
* Every table gets a primary key.

## 2NF: no partial dependencies

The natural key of a booked-room row is (booking, room). In the flat sheet, `guest_email` and `booking_date` depend only on *booking*, and `room_type` and `floor` depend only on *room*. Each of these partial dependencies moves to its own table:

* `booking` (header: guest, status, party size, channel)
* `room` (physical room)
* `booking_room` keeps only the attributes of the pair: dates and the agreed rate.

## 3NF: no transitive dependencies

* `room -> room_type_id -> base_price, max_occupancy`: price and capacity move to `room_type`.
* `room -> hotel_id -> hotel city, phone ...`: they move to `hotel`.
* `booking -> guest_id -> guest e-mail ...`: they move to `guest`.
* `review` is keyed by `booking_id` (UNIQUE). Guest and hotel are reached by joining, not stored again.
* `booking` has **no** `hotel_id` and **no** `total_amount`. Both can be derived (from the rooms, and from rooms plus services), so storing them would create a transitive dependency and a risk of mismatch. Totals are calculated by `fn_booking_total()` and the `v_booking_summary` view.

The schema satisfies BCNF as well: in every table, every determinant is a candidate key. `room` has two candidate keys, `room_id` and (`hotel_id`, `room_number`), and both are enforced.

## Deliberate "snapshot" columns (not denormalisation)

`booking_room.nightly_rate` and `booking_service.unit_price` look like copies of `room_type.base_price` and `service.price`, but they record a **different fact**: the price agreed *at the moment of sale*. Room prices change by season and every year, and an invoice must not change when they do (demonstrated in `06_crud_operations.sql`, U3). These columns depend on the full key of their own row, so 3NF is preserved.

## Other key decisions

| Decision | Reason |
|---|---|
| Surrogate `INT UNSIGNED AUTO_INCREMENT` keys | Stable, compact, cheap to join; natural keys (e-mail, room number) can change |
| `booking` and `booking_room` as separate tables | One reservation can hold several rooms (family or group), each with its own rate |
| Dates as a half-open interval `[check_in, check_out)` | Allows back-to-back stays on the same day; makes the overlap test simple |
| Double-booking blocked by trigger | MySQL has no exclusion constraint, and a CHECK cannot look at other rows |
| Bookings are cancelled, never deleted | Keeps the payment and audit trail; `payment` uses `ON DELETE RESTRICT` |
| `ON DELETE CASCADE` only for dependent detail rows | Junction rows, booking lines and reviews have no meaning without their parent |
| `ON DELETE SET NULL` for `booking.created_by_staff` | Staff leave, but their bookings must stay |
| ENUMs for small fixed lists (status, method, role) | Self-documenting and rejects invalid values; a lookup table would be preferable if the lists change often |
| `utf8mb4` everywhere | International guest names (Müller, García, O'Brien) |
