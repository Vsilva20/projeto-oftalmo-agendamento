\set ON_ERROR_STOP on

BEGIN;

SELECT pg_advisory_xact_lock(83201, 2);
TRUNCATE
    oftalmo.events,
    oftalmo.slot_offers,
    oftalmo.waiting_list,
    oftalmo.appointments,
    oftalmo.appointment_slots,
    oftalmo.patients
RESTART IDENTITY;

\ir seed.sql

COMMIT;
