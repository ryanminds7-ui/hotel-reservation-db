-- =====================================================================
--  Hotel Reservation System  |  01_schema.sql
--  Target: MySQL 8.0.16+ (CHECK constraints enforced). Also runs on
--  MariaDB 10.5+.  Engine: InnoDB (transactions + foreign keys).
--
--  Creates the database and all 13 tables in dependency order.
--  Design is in Third Normal Form (3NF); see docs/normalisation.md.
-- =====================================================================

DROP DATABASE IF EXISTS hotel_reservation;
SET NAMES utf8mb4;
CREATE DATABASE hotel_reservation
    CHARACTER SET utf8mb4
    COLLATE utf8mb4_unicode_ci;
USE hotel_reservation;

-- ---------------------------------------------------------------------
-- 1. hotel : one row per property in the chain
-- ---------------------------------------------------------------------
CREATE TABLE hotel (
    hotel_id      INT UNSIGNED  NOT NULL AUTO_INCREMENT,
    name          VARCHAR(100)  NOT NULL,
    address_line  VARCHAR(150)  NOT NULL,
    city          VARCHAR(60)   NOT NULL,
    country       VARCHAR(60)   NOT NULL,
    phone         VARCHAR(20)   NOT NULL,
    email         VARCHAR(120)  NOT NULL,
    star_rating   TINYINT UNSIGNED NOT NULL,
    CONSTRAINT pk_hotel        PRIMARY KEY (hotel_id),
    CONSTRAINT uq_hotel_name   UNIQUE (name),
    CONSTRAINT uq_hotel_email  UNIQUE (email),
    CONSTRAINT ck_hotel_stars  CHECK (star_rating BETWEEN 1 AND 5)
) ENGINE = InnoDB;

-- ---------------------------------------------------------------------
-- 2. room_type : category of room (price and capacity live here, not
--    on every room, to avoid repeating them -> 3NF)
-- ---------------------------------------------------------------------
CREATE TABLE room_type (
    room_type_id   SMALLINT UNSIGNED NOT NULL AUTO_INCREMENT,
    name           VARCHAR(40)   NOT NULL,
    description    VARCHAR(255)  NULL,
    max_occupancy  TINYINT UNSIGNED NOT NULL,
    base_price     DECIMAL(8,2)  NOT NULL,
    CONSTRAINT pk_room_type          PRIMARY KEY (room_type_id),
    CONSTRAINT uq_room_type_name     UNIQUE (name),
    CONSTRAINT ck_room_type_occ      CHECK (max_occupancy BETWEEN 1 AND 10),
    CONSTRAINT ck_room_type_price    CHECK (base_price > 0)
) ENGINE = InnoDB;

-- ---------------------------------------------------------------------
-- 3. room : a physical room in a hotel
-- ---------------------------------------------------------------------
CREATE TABLE room (
    room_id       INT UNSIGNED  NOT NULL AUTO_INCREMENT,
    hotel_id      INT UNSIGNED  NOT NULL,
    room_type_id  SMALLINT UNSIGNED NOT NULL,
    room_number   VARCHAR(10)   NOT NULL,
    floor         TINYINT       NOT NULL,
    status        ENUM('available','maintenance','out_of_service')
                                NOT NULL DEFAULT 'available',
    CONSTRAINT pk_room              PRIMARY KEY (room_id),
    -- room numbers repeat across hotels but never inside one hotel
    CONSTRAINT uq_room_hotel_number UNIQUE (hotel_id, room_number),
    CONSTRAINT fk_room_hotel        FOREIGN KEY (hotel_id)
        REFERENCES hotel (hotel_id) ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT fk_room_type         FOREIGN KEY (room_type_id)
        REFERENCES room_type (room_type_id) ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT ck_room_floor        CHECK (floor BETWEEN -2 AND 100)
) ENGINE = InnoDB;

-- ---------------------------------------------------------------------
-- 4. amenity  +  5. room_type_amenity (resolves M:N)
-- ---------------------------------------------------------------------
CREATE TABLE amenity (
    amenity_id  SMALLINT UNSIGNED NOT NULL AUTO_INCREMENT,
    name        VARCHAR(50) NOT NULL,
    CONSTRAINT pk_amenity      PRIMARY KEY (amenity_id),
    CONSTRAINT uq_amenity_name UNIQUE (name)
) ENGINE = InnoDB;

CREATE TABLE room_type_amenity (
    room_type_id  SMALLINT UNSIGNED NOT NULL,
    amenity_id    SMALLINT UNSIGNED NOT NULL,
    CONSTRAINT pk_room_type_amenity PRIMARY KEY (room_type_id, amenity_id),
    CONSTRAINT fk_rta_room_type FOREIGN KEY (room_type_id)
        REFERENCES room_type (room_type_id) ON DELETE CASCADE,
    CONSTRAINT fk_rta_amenity   FOREIGN KEY (amenity_id)
        REFERENCES amenity (amenity_id) ON DELETE CASCADE
) ENGINE = InnoDB;

-- ---------------------------------------------------------------------
-- 6. guest : a customer (person who books)
-- ---------------------------------------------------------------------
CREATE TABLE guest (
    guest_id       INT UNSIGNED NOT NULL AUTO_INCREMENT,
    first_name     VARCHAR(50)  NOT NULL,
    last_name      VARCHAR(50)  NOT NULL,
    email          VARCHAR(120) NOT NULL,
    phone          VARCHAR(20)  NULL,
    date_of_birth  DATE         NULL,
    nationality    CHAR(2)      NULL COMMENT 'ISO 3166-1 alpha-2',
    created_at     DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT pk_guest        PRIMARY KEY (guest_id),
    CONSTRAINT uq_guest_email  UNIQUE (email),
    CONSTRAINT ck_guest_email  CHECK (email LIKE '%_@_%._%')
) ENGINE = InnoDB;

-- ---------------------------------------------------------------------
-- 7. staff : employees who can take bookings on a guest's behalf
-- ---------------------------------------------------------------------
CREATE TABLE staff (
    staff_id    INT UNSIGNED NOT NULL AUTO_INCREMENT,
    hotel_id    INT UNSIGNED NOT NULL,
    first_name  VARCHAR(50)  NOT NULL,
    last_name   VARCHAR(50)  NOT NULL,
    role        ENUM('manager','receptionist','housekeeping','concierge')
                             NOT NULL,
    email       VARCHAR(120) NOT NULL,
    hire_date   DATE         NOT NULL,
    CONSTRAINT pk_staff        PRIMARY KEY (staff_id),
    CONSTRAINT uq_staff_email  UNIQUE (email),
    CONSTRAINT fk_staff_hotel  FOREIGN KEY (hotel_id)
        REFERENCES hotel (hotel_id) ON UPDATE CASCADE ON DELETE RESTRICT
) ENGINE = InnoDB;

-- ---------------------------------------------------------------------
-- 8. booking : the reservation header (one per guest request)
-- ---------------------------------------------------------------------
CREATE TABLE booking (
    booking_id        INT UNSIGNED NOT NULL AUTO_INCREMENT,
    guest_id          INT UNSIGNED NOT NULL,
    created_by_staff  INT UNSIGNED NULL COMMENT 'NULL = booked online by guest',
    booking_date      DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    status            ENUM('pending','confirmed','checked_in',
                           'checked_out','cancelled')
                                   NOT NULL DEFAULT 'pending',
    num_guests        TINYINT UNSIGNED NOT NULL,
    special_requests  VARCHAR(255) NULL,
    CONSTRAINT pk_booking        PRIMARY KEY (booking_id),
    CONSTRAINT fk_booking_guest  FOREIGN KEY (guest_id)
        REFERENCES guest (guest_id) ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT fk_booking_staff  FOREIGN KEY (created_by_staff)
        REFERENCES staff (staff_id) ON UPDATE CASCADE ON DELETE SET NULL,
    CONSTRAINT ck_booking_guests CHECK (num_guests BETWEEN 1 AND 20)
) ENGINE = InnoDB;

-- ---------------------------------------------------------------------
-- 9. booking_room : which rooms a booking holds, for which dates.
--    nightly_rate is a snapshot of the price at booking time, so later
--    price changes in room_type do not rewrite history.
-- ---------------------------------------------------------------------
CREATE TABLE booking_room (
    booking_room_id  INT UNSIGNED NOT NULL AUTO_INCREMENT,
    booking_id       INT UNSIGNED NOT NULL,
    room_id          INT UNSIGNED NOT NULL,
    check_in_date    DATE         NOT NULL,
    check_out_date   DATE         NOT NULL,
    nightly_rate     DECIMAL(8,2) NOT NULL,
    CONSTRAINT pk_booking_room   PRIMARY KEY (booking_room_id),
    CONSTRAINT uq_booking_room   UNIQUE (booking_id, room_id),
    CONSTRAINT fk_br_booking     FOREIGN KEY (booking_id)
        REFERENCES booking (booking_id) ON DELETE CASCADE,
    CONSTRAINT fk_br_room        FOREIGN KEY (room_id)
        REFERENCES room (room_id) ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT ck_br_dates       CHECK (check_out_date > check_in_date),
    CONSTRAINT ck_br_max_stay    CHECK (DATEDIFF(check_out_date, check_in_date) <= 60),
    CONSTRAINT ck_br_rate        CHECK (nightly_rate > 0)
) ENGINE = InnoDB;

-- ---------------------------------------------------------------------
-- 10. payment : money received (or refunded) against a booking
-- ---------------------------------------------------------------------
CREATE TABLE payment (
    payment_id       INT UNSIGNED NOT NULL AUTO_INCREMENT,
    booking_id       INT UNSIGNED NOT NULL,
    amount           DECIMAL(10,2) NOT NULL,
    method           ENUM('credit_card','debit_card','paypal',
                          'bank_transfer','cash') NOT NULL,
    status           ENUM('pending','completed','failed','refunded')
                                   NOT NULL DEFAULT 'pending',
    transaction_ref  VARCHAR(40)   NOT NULL,
    paid_at          DATETIME      NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT pk_payment         PRIMARY KEY (payment_id),
    CONSTRAINT uq_payment_txn     UNIQUE (transaction_ref),
    -- financial records must never disappear with a booking
    CONSTRAINT fk_payment_booking FOREIGN KEY (booking_id)
        REFERENCES booking (booking_id) ON DELETE RESTRICT,
    CONSTRAINT ck_payment_amount  CHECK (amount > 0)
) ENGINE = InnoDB;

-- ---------------------------------------------------------------------
-- 11. service  +  12. booking_service : extras (spa, breakfast ...)
-- ---------------------------------------------------------------------
CREATE TABLE service (
    service_id  SMALLINT UNSIGNED NOT NULL AUTO_INCREMENT,
    name        VARCHAR(60)  NOT NULL,
    price       DECIMAL(8,2) NOT NULL,
    CONSTRAINT pk_service       PRIMARY KEY (service_id),
    CONSTRAINT uq_service_name  UNIQUE (name),
    CONSTRAINT ck_service_price CHECK (price >= 0)
) ENGINE = InnoDB;

CREATE TABLE booking_service (
    booking_service_id INT UNSIGNED NOT NULL AUTO_INCREMENT,
    booking_id   INT UNSIGNED      NOT NULL,
    service_id   SMALLINT UNSIGNED NOT NULL,
    quantity     SMALLINT UNSIGNED NOT NULL DEFAULT 1,
    unit_price   DECIMAL(8,2)      NOT NULL COMMENT 'price snapshot',
    used_on      DATE              NOT NULL,
    CONSTRAINT pk_booking_service PRIMARY KEY (booking_service_id),
    CONSTRAINT fk_bs_booking FOREIGN KEY (booking_id)
        REFERENCES booking (booking_id) ON DELETE CASCADE,
    CONSTRAINT fk_bs_service FOREIGN KEY (service_id)
        REFERENCES service (service_id) ON DELETE RESTRICT,
    CONSTRAINT ck_bs_qty   CHECK (quantity BETWEEN 1 AND 100),
    CONSTRAINT ck_bs_price CHECK (unit_price >= 0)
) ENGINE = InnoDB;

-- ---------------------------------------------------------------------
-- 13. review : at most one review per completed booking (1:0..1)
-- ---------------------------------------------------------------------
CREATE TABLE review (
    review_id   INT UNSIGNED NOT NULL AUTO_INCREMENT,
    booking_id  INT UNSIGNED NOT NULL,
    rating      TINYINT UNSIGNED NOT NULL,
    comment     VARCHAR(500) NULL,
    created_at  DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT pk_review          PRIMARY KEY (review_id),
    CONSTRAINT uq_review_booking  UNIQUE (booking_id),
    CONSTRAINT fk_review_booking  FOREIGN KEY (booking_id)
        REFERENCES booking (booking_id) ON DELETE CASCADE,
    CONSTRAINT ck_review_rating   CHECK (rating BETWEEN 1 AND 5)
) ENGINE = InnoDB;

-- ---------------------------------------------------------------------
-- Secondary indexes (InnoDB already indexes every PK, UNIQUE and FK).
-- Each one supports a specific query pattern; see 09_optimisation.sql.
-- ---------------------------------------------------------------------
-- Availability search: "is room X free between d1 and d2?"
CREATE INDEX ix_br_room_dates      ON booking_room (room_id, check_in_date, check_out_date);
-- Arrivals / departures lists and date-range revenue reports
CREATE INDEX ix_br_checkin         ON booking_room (check_in_date);
-- Front-desk lookup of a guest by surname
CREATE INDEX ix_guest_name         ON guest (last_name, first_name);
-- Dashboards filter bookings by status
CREATE INDEX ix_booking_status     ON booking (status, booking_date);
-- Revenue reports: completed payments in a period
CREATE INDEX ix_payment_status_dt  ON payment (status, paid_at);
