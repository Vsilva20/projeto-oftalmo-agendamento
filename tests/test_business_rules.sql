\set ON_ERROR_STOP on

CREATE FUNCTION pg_temp.require(p_ok boolean, p_test text)
RETURNS void LANGUAGE plpgsql AS $$
BEGIN
    IF p_ok IS DISTINCT FROM true THEN
        RAISE EXCEPTION 'Falha em %', p_test;
    END IF;
END;
$$;

BEGIN;
SELECT pg_advisory_xact_lock(83201, 2);
SET LOCAL search_path = pg_catalog, oftalmo;

DO $$
DECLARE
    v_cancel jsonb;
    v_response jsonb;
    v_offer_b bigint;
    v_offer_c bigint;
    v_recovery bigint;
    v_entered_at timestamptz;
    v_event_count bigint;
    v_slot_2_time timestamptz;
BEGIN
    PERFORM pg_temp.require(
        (SELECT count(*) = 6 FROM information_schema.tables
         WHERE table_schema = 'oftalmo' AND table_type = 'BASE TABLE'
           AND table_name IN ('patients', 'appointment_slots', 'appointments', 'waiting_list', 'slot_offers', 'events')),
        'T01 tabelas operacionais');
    PERFORM pg_temp.require(
        (SELECT count(*) = 150 FROM patients)
        AND (SELECT count(*) = 100 FROM appointment_slots)
        AND (SELECT count(*) = 50 FROM waiting_list WHERE status = 'waiting')
        AND (SELECT count(*) = 90 FROM appointments)
        AND (SELECT count(*) = 10 FROM appointment_slots s
             WHERE s.status = 'available'
               AND NOT EXISTS (SELECT 1 FROM appointments a WHERE a.slot_id = s.id))
        AND NOT EXISTS (
            SELECT 1 FROM appointments a JOIN appointment_slots s ON s.id = a.slot_id
            WHERE (a.status = 'scheduled' AND (s.status <> 'occupied' OR s.scheduled_at <= now()))
               OR (a.status IN ('completed', 'no_show') AND (s.status <> 'occupied' OR s.scheduled_at >= now()))
               OR (a.status = 'cancelled' AND (s.status <> 'available' OR s.scheduled_at <= now()))
        )
        AND (SELECT appointments_scheduled = 40 AND appointments_completed = 35
                    AND appointments_no_show = 10 AND appointments_cancelled = 5
                    AND future_slots_available = 15 AND slots_reserved = 0
                    AND patients_waiting_active = 50 AND offers_pending = 0
                    AND offers_accepted = 0 AND offers_rejected = 0
                    AND recoveries_total = 0 AND recovered_slots_occupied = 0
                    AND historical_no_show_rate = 10::numeric / 45
             FROM operational_indicators),
        'T02 população, estados e indicadores iniciais');

    -- Libera a vaga em uma transação de teste, para isolar o seletor.
    UPDATE appointment_slots SET status = 'available' WHERE id = 1;
    PERFORM pg_temp.require(select_eligible_patient(1) = 2, 'T03 seleção de B por prioridade e antiguidade');
    UPDATE waiting_list SET available_for_anticipation = true WHERE id = 1;
    PERFORM pg_temp.require(select_eligible_patient(1) = 1, 'T04 A só é elegível quando disponível');
    UPDATE waiting_list SET available_for_anticipation = false WHERE id = 1;
    PERFORM pg_temp.require(
        (SELECT priority = 3 AND available_for_anticipation FROM waiting_list WHERE id = 5)
        AND select_eligible_patient(1) = 2, 'T05 exclui candidato preferencial de glaucoma');

    SELECT scheduled_at INTO v_slot_2_time FROM appointment_slots WHERE id = 2;
    UPDATE appointment_slots SET scheduled_at = (SELECT scheduled_at FROM appointment_slots WHERE id = 1) WHERE id = 2;
    UPDATE appointments SET patient_id = 102 WHERE id = 2;
    PERFORM pg_temp.require(select_eligible_patient(1) = 3, 'T03 exclui agendamento simultâneo');
    UPDATE appointments SET patient_id = 2 WHERE id = 2;
    UPDATE appointment_slots SET scheduled_at = v_slot_2_time WHERE id = 2;
    UPDATE appointment_slots SET status = 'occupied' WHERE id = 1;

    v_cancel := cancel_and_reoffer(1);
    v_offer_b := (v_cancel->>'offer_id')::bigint;
    PERFORM pg_temp.require(
        v_cancel @> '{"success":true,"status":"offer_created","appointment_id":1,"slot_id":1}'
        AND (SELECT status = 'cancelled' AND cancelled_at IS NOT NULL FROM appointments WHERE id = 1)
        AND (SELECT status = 'pending' AND waiting_list_id = 2 AND source_appointment_id = 1
                    AND expires_at - sent_at = interval '30 minutes' FROM slot_offers WHERE id = v_offer_b)
        AND (SELECT status = 'reserved' FROM appointment_slots WHERE id = 1)
        AND (SELECT status = 'offered' FROM waiting_list WHERE id = 2),
        'T06 cancelamento, reserva e oferta para B');

    PERFORM pg_temp.require(select_eligible_patient(97) = 3, 'T03 exclui paciente com outra oferta pendente');
    SELECT count(*) INTO v_event_count FROM events;
    v_response := cancel_and_reoffer(1);
    PERFORM pg_temp.require(
        v_response @> '{"success":false,"error_code":"appointment_not_scheduled"}'
        AND (SELECT count(*) = v_event_count FROM events)
        AND (SELECT count(*) = 1 FROM slot_offers), 'T10 cancelamento duplicado');

    SELECT entered_at INTO v_entered_at FROM waiting_list WHERE id = 2;
    v_response := reject_offer(v_offer_b);
    v_offer_c := (v_response->>'next_offer_id')::bigint;
    PERFORM pg_temp.require(
        v_response @> '{"success":true,"status":"rejected"}'
        AND (SELECT status = 'rejected' AND responded_at IS NOT NULL FROM slot_offers WHERE id = v_offer_b)
        AND (SELECT status = 'pending' AND waiting_list_id = 3 FROM slot_offers WHERE id = v_offer_c),
        'T08 recusa de B e próxima oferta para C');
    PERFORM pg_temp.require(
        (SELECT status = 'waiting' AND priority = 2 AND entered_at = v_entered_at FROM waiting_list WHERE id = 2),
        'T09 preserva prioridade e antiguidade');

    -- Simula indisponibilidade superveniente para testar a revalidação no aceite.
    UPDATE waiting_list SET available_for_anticipation = false WHERE id = 3;
    PERFORM pg_temp.require(
        accept_offer(v_offer_c) @> '{"success":false,"error_code":"patient_unavailable"}',
        'T07 revalidação do paciente no aceite');
    UPDATE waiting_list SET available_for_anticipation = true WHERE id = 3;

    v_response := accept_offer(v_offer_c);
    v_recovery := (v_response->>'appointment_id')::bigint;
    PERFORM pg_temp.require(
        v_response @> '{"success":true,"status":"accepted"}'
        AND v_recovery <> 1
        AND (SELECT slot_id = 1 AND status = 'scheduled' AND patient_id = 103 AND source_offer_id = v_offer_c
             FROM appointments WHERE id = v_recovery)
        AND (SELECT status = 'cancelled' FROM appointments WHERE id = 1)
        AND (SELECT status = 'accepted' AND responded_at IS NOT NULL FROM slot_offers WHERE id = v_offer_c)
        AND (SELECT status = 'occupied' FROM appointment_slots WHERE id = 1)
        AND (SELECT w.status = 'scheduled' AND w.scheduled_at = s.scheduled_at
             FROM waiting_list w CROSS JOIN appointment_slots s WHERE w.id = 3 AND s.id = 1),
        'T07 aceite, histórico e novo agendamento');

    SELECT count(*) INTO v_event_count FROM events;
    v_response := accept_offer(v_offer_c);
    PERFORM pg_temp.require(
        v_response @> '{"success":false,"error_code":"offer_not_pending"}'
        AND (SELECT count(*) = v_event_count FROM events)
        AND (SELECT count(*) = 2 FROM appointments WHERE slot_id = 1), 'T11 aceite duplicado');

    PERFORM pg_temp.require(
        (SELECT array_agg(event_type ORDER BY id) = ARRAY[
            'appointment_cancelled', 'slot_released', 'candidate_selected', 'offer_created',
            'offer_rejected', 'slot_released', 'candidate_selected', 'offer_created',
            'offer_accepted', 'slot_recovered'
        ] FROM events)
        AND (SELECT entity_id = 1 AND payload @> jsonb_build_object('offer_id', v_offer_c, 'appointment_id', v_recovery)
             FROM events WHERE event_type = 'slot_recovered'), 'T14 eventos e vínculo com a recuperação');
    PERFORM pg_temp.require(
        (SELECT recoveries_total = 1 AND recovered_slots_occupied = 1 AND patients_waiting_active = 49
                AND offers_pending = 0 AND offers_accepted = 1 AND offers_rejected = 1
         FROM operational_indicators), 'T15 incrementa recuperação e reduz fila ativa');

    BEGIN
        INSERT INTO appointments (slot_id, patient_id, status) VALUES (1, 104, 'scheduled');
        RAISE EXCEPTION 'Falha em T16 múltiplos agendamentos não cancelados';
    EXCEPTION WHEN unique_violation THEN NULL;
    END;
    BEGIN
        INSERT INTO appointments (slot_id, patient_id, status, source_offer_id, created_at, cancelled_at)
        VALUES (1, 102, 'cancelled', v_offer_b, now(), now());
        RAISE EXCEPTION 'Falha em T16 agendamento com oferta recusada';
    EXCEPTION WHEN foreign_key_violation THEN NULL;
    END;
    BEGIN
        INSERT INTO appointments (slot_id, patient_id, status, source_offer_id, created_at, cancelled_at)
        VALUES (1, 103, 'cancelled', v_offer_c, now(), now());
        RAISE EXCEPTION 'Falha em T16 mesma oferta originou dois agendamentos';
    EXCEPTION WHEN unique_violation THEN NULL;
    END;
    BEGIN
        INSERT INTO waiting_list (patient_id, specialty, procedure, priority, available_for_anticipation, status)
        SELECT patient_id, specialty, procedure, priority, true, 'waiting' FROM waiting_list WHERE id = 2;
        RAISE EXCEPTION 'Falha em T16 ficha duplicada na fila';
    EXCEPTION WHEN unique_violation THEN NULL;
    END;

    v_response := cancel_and_reoffer(v_recovery);
    PERFORM pg_temp.require(v_response @> '{"success":true,"status":"offer_created"}', 'T15 cancela recuperação');
    PERFORM pg_temp.require(
        (SELECT recoveries_total = 1 AND recovered_slots_occupied = 0 FROM operational_indicators),
        'T15 histórico acumulado independe de ocupação atual');
END;
$$;
ROLLBACK;

BEGIN;
SELECT pg_advisory_xact_lock(83201, 2);
SET LOCAL search_path = pg_catalog, oftalmo;

DO $$
DECLARE
    v_offer bigint;
    v_next_offer bigint;
    v_result jsonb;
    v_now timestamptz := clock_timestamp();
BEGIN
    UPDATE appointment_slots SET scheduled_at = v_now + interval '10 minutes' WHERE id = 1;
    v_result := cancel_and_reoffer(1);
    v_offer := (v_result->>'offer_id')::bigint;
    PERFORM pg_temp.require(
        (SELECT o.expires_at = s.scheduled_at FROM slot_offers o JOIN appointment_slots s ON s.id = o.slot_id
         WHERE o.id = v_offer), 'T12 prazo limitado ao horário da vaga');
    PERFORM pg_temp.require(expire_offer(v_offer) @> '{"success":false,"error_code":"offer_not_expired"}',
        'T12 tentativa de expiração antecipada');

    BEGIN
        INSERT INTO slot_offers (slot_id, waiting_list_id, patient_id, source_appointment_id, status, sent_at, expires_at)
        VALUES (1, 3, 103, 1, 'pending', v_now, v_now + interval '1 minute');
        RAISE EXCEPTION 'Falha em T16 duas ofertas pendentes para a vaga';
    EXCEPTION WHEN unique_violation THEN NULL;
    END;
    BEGIN
        INSERT INTO slot_offers (slot_id, waiting_list_id, patient_id, source_appointment_id, status, sent_at, expires_at)
        VALUES (97, 2, 102, 97, 'pending', v_now, v_now + interval '1 minute');
        RAISE EXCEPTION 'Falha em T16 ofertas conflitantes para o paciente';
    EXCEPTION WHEN unique_violation THEN NULL;
    END;
    BEGIN
        INSERT INTO slot_offers (slot_id, waiting_list_id, patient_id, source_appointment_id, status, sent_at, expires_at)
        VALUES (97, 3, 103, 100, 'pending', v_now, v_now + interval '1 minute');
        RAISE EXCEPTION 'Falha em T16 agendamento de origem pertence a outra vaga';
    EXCEPTION WHEN foreign_key_violation THEN NULL;
    END;
    BEGIN
        INSERT INTO slot_offers (slot_id, waiting_list_id, patient_id, source_appointment_id, status, sent_at, expires_at)
        VALUES (2, 3, 103, 2, 'pending', v_now, v_now + interval '1 minute');
        RAISE EXCEPTION 'Falha em T16 agendamento de origem precisa estar cancelado';
    EXCEPTION WHEN foreign_key_violation THEN NULL;
    END;

    UPDATE slot_offers
    SET sent_at = v_now - interval '2 minutes', expires_at = v_now - interval '1 minute'
    WHERE id = v_offer;
    PERFORM pg_temp.require(
        accept_offer(v_offer) @> '{"success":false,"error_code":"offer_expired"}',
        'T12 aceite vencido devolve erro de negócio');
    PERFORM pg_temp.require(
        (SELECT status = 'expired' AND responded_at >= expires_at FROM slot_offers WHERE id = v_offer)
        AND (SELECT status = 'available' FROM appointment_slots WHERE id = 1)
        AND (SELECT status = 'waiting' FROM waiting_list WHERE id = 2)
        AND (SELECT count(*) = 1 FROM appointments WHERE slot_id = 1)
        AND EXISTS (SELECT 1 FROM events WHERE event_type = 'offer_expired' AND entity_id = v_offer),
        'T12 expiração libera reserva, devolve à fila e registra evento');

    v_result := create_slot_offer(1, 1);
    v_next_offer := (v_result->>'offer_id')::bigint;
    PERFORM pg_temp.require(
        (SELECT waiting_list_id = 3 FROM slot_offers WHERE id = v_next_offer), 'T12 candidato expirado não é chamado novamente');
    UPDATE slot_offers
    SET sent_at = v_now - interval '2 minutes', expires_at = v_now - interval '1 minute'
    WHERE id = v_next_offer;
    PERFORM pg_temp.require(expire_offer(v_next_offer) @> '{"success":true,"status":"expired"}',
        'T12 expiração manual');
    PERFORM pg_temp.require(
        (SELECT status = 'available' FROM appointment_slots WHERE id = 1)
        AND (SELECT status = 'waiting' FROM waiting_list WHERE id = 3)
        AND (SELECT count(*) = 2 FROM events WHERE event_type = 'offer_expired'),
        'T12 expiração manual libera vaga e candidato');
END;
$$;
ROLLBACK;

BEGIN;
SELECT pg_advisory_xact_lock(83201, 2);
SET LOCAL search_path = pg_catalog, oftalmo;

DO $$
DECLARE
    v_result jsonb;
    v_offer bigint;
BEGIN
    UPDATE waiting_list SET available_for_anticipation = false;
    v_result := cancel_and_reoffer(1);
    PERFORM pg_temp.require(
        v_result @> '{"success":true,"status":"no_eligible_candidate","appointment_id":1,"slot_id":1,"offer_id":null}'
        AND (SELECT status = 'available' FROM appointment_slots WHERE id = 1)
        AND (SELECT count(*) = 0 FROM slot_offers)
        AND EXISTS (SELECT 1 FROM events WHERE event_type = 'no_eligible_candidate' AND entity_id = 1),
        'T13 cancelamento sem elegíveis');

    UPDATE waiting_list SET available_for_anticipation = true WHERE id = 2;
    v_result := create_slot_offer(100, 100);
    v_offer := (v_result->>'offer_id')::bigint;
    v_result := reject_offer(v_offer);
    PERFORM pg_temp.require(
        v_result @> '{"success":true,"status":"rejected","next_offer_id":null}'
        AND (SELECT status = 'available' FROM appointment_slots WHERE id = 100)
        AND (SELECT status = 'waiting' FROM waiting_list WHERE id = 2),
        'T08 recusa sem próximo candidato');
    PERFORM pg_temp.require(
        create_slot_offer(100, 100) @> '{"success":true,"status":"no_eligible_candidate","offer_id":null}',
        'T13 não oferece novamente ao candidato que recusou');

    UPDATE appointment_slots SET scheduled_at = clock_timestamp() - interval '1 minute' WHERE id IN (2, 97);
    PERFORM pg_temp.require(
        cancel_and_reoffer(2) @> '{"success":false,"error_code":"slot_in_past"}'
        AND (SELECT status = 'scheduled' FROM appointments WHERE id = 2),
        'T06 cancelamento de vaga passada');
    PERFORM pg_temp.require(
        create_slot_offer(97, 97) @> '{"success":false,"error_code":"slot_in_past"}',
        'T03 oferta para vaga passada');
END;
$$;
ROLLBACK;

\echo T01 a T16 passaram.
