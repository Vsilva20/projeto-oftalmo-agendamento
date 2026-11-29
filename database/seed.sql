DO $$
DECLARE
    v_base timestamptz := statement_timestamp();
    v_general text := 'Consulta oftalmológica geral';
    v_glaucoma text := 'Avaliação de glaucoma';
    v_retina text := 'Avaliação de retina';
BEGIN
    PERFORM pg_advisory_xact_lock(83201, 2);

    IF EXISTS (SELECT 1 FROM oftalmo.patients)
       OR EXISTS (SELECT 1 FROM oftalmo.appointment_slots)
       OR EXISTS (SELECT 1 FROM oftalmo.appointments)
       OR EXISTS (SELECT 1 FROM oftalmo.waiting_list)
       OR EXISTS (SELECT 1 FROM oftalmo.slot_offers)
       OR EXISTS (SELECT 1 FROM oftalmo.events) THEN
        RAISE EXCEPTION 'O seed exige tabelas vazias. Use reset_demo.sql para restaurar o cenário.';
    END IF;

    INSERT INTO oftalmo.patients (id, name, age_group, communication_channel, created_at)
    SELECT i,
           CASE i
               WHEN 1 THEN 'Paciente fictício original'
               WHEN 101 THEN 'Paciente fictício A'
               WHEN 102 THEN 'Paciente fictício B'
               WHEN 103 THEN 'Paciente fictício C'
               WHEN 104 THEN 'Paciente fictício D'
               ELSE 'Paciente fictício ' || lpad(i::text, 3, '0')
           END,
           (ARRAY['18–39', '40–59', '60+'])[1 + (i % 3)],
           (ARRAY['canal_demo_a', 'canal_demo_b'])[1 + (i % 2)],
           v_base - interval '180 days'
    FROM generate_series(1, 150) AS g(i);

    INSERT INTO oftalmo.appointment_slots (id, specialty, procedure, scheduled_at, status, created_at)
    SELECT i, 'Oftalmologia',
           CASE i % 3 WHEN 1 THEN v_general WHEN 2 THEN v_glaucoma ELSE v_retina END,
           CASE
               WHEN i BETWEEN 41 AND 85 THEN v_base - (86 - i) * interval '1 day'
               ELSE v_base + interval '7 days' + i * interval '2 hours'
           END,
           CASE WHEN i <= 85 THEN 'occupied' ELSE 'available' END,
           v_base - interval '120 days'
    FROM generate_series(1, 100) AS g(i);

    INSERT INTO oftalmo.appointments (id, slot_id, patient_id, status, created_at, cancelled_at)
    SELECT i, i, i,
           CASE
               WHEN i <= 40 THEN 'scheduled'
               WHEN i <= 75 THEN 'completed'
               WHEN i <= 85 THEN 'no_show'
               ELSE 'cancelled'
           END,
           v_base - interval '100 days',
           CASE WHEN i >= 96 THEN v_base - (101 - i) * interval '1 day' END
    FROM generate_series(1, 100) AS g(i)
    WHERE i <= 85 OR i >= 96;

    INSERT INTO oftalmo.waiting_list (
        id, patient_id, specialty, procedure, priority, entered_at, available_for_anticipation, status
    )
    SELECT i, 100 + i, 'Oftalmologia',
           CASE
               WHEN i <= 4 THEN v_general
               WHEN i % 2 = 1 THEN v_glaucoma
               ELSE v_retina
           END,
           CASE WHEN i <= 3 THEN 2 WHEN i = 4 THEN 1 ELSE 1 + (i % 3) END,
           v_base - (CASE i WHEN 1 THEN 90 WHEN 2 THEN 75 WHEN 3 THEN 40 WHEN 4 THEN 120
                            ELSE 130 - i END) * interval '1 day',
           i <> 1 AND (i <= 4 OR i % 7 <> 0),
           'waiting'
    FROM generate_series(1, 50) AS g(i);

    ALTER TABLE oftalmo.patients ALTER COLUMN id RESTART WITH 151;
    ALTER TABLE oftalmo.appointment_slots ALTER COLUMN id RESTART WITH 101;
    ALTER TABLE oftalmo.appointments ALTER COLUMN id RESTART WITH 101;
    ALTER TABLE oftalmo.waiting_list ALTER COLUMN id RESTART WITH 51;
    ALTER TABLE oftalmo.slot_offers ALTER COLUMN id RESTART WITH 1;
    ALTER TABLE oftalmo.events ALTER COLUMN id RESTART WITH 1;
END;
$$;
