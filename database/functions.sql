BEGIN;

CREATE OR REPLACE FUNCTION oftalmo._patient_has_conflict(p_patient_id bigint, p_scheduled_at timestamptz)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = pg_catalog, oftalmo
AS $$
    SELECT EXISTS (
        SELECT 1
        FROM appointments a
        JOIN appointment_slots s ON s.id = a.slot_id
        WHERE a.patient_id = p_patient_id
          AND a.status = 'scheduled'
          AND s.scheduled_at = p_scheduled_at
    );
$$;

CREATE OR REPLACE FUNCTION oftalmo.select_eligible_patient(p_slot_id bigint)
RETURNS bigint
LANGUAGE sql VOLATILE
SET search_path = pg_catalog, oftalmo
AS $$
    SELECT w.id
    FROM appointment_slots s
    JOIN waiting_list w ON w.specialty = s.specialty AND w.procedure = s.procedure
    WHERE s.id = p_slot_id
      AND s.status = 'available'
      AND s.scheduled_at > clock_timestamp()
      AND w.status = 'waiting'
      AND w.available_for_anticipation
      AND NOT _patient_has_conflict(w.patient_id, s.scheduled_at)
      AND NOT EXISTS (
          SELECT 1 FROM slot_offers o
          WHERE o.patient_id = w.patient_id AND o.status = 'pending'
      )
      AND NOT EXISTS (
          SELECT 1 FROM slot_offers o
          WHERE o.slot_id = s.id AND o.patient_id = w.patient_id AND o.status IN ('rejected', 'expired')
      )
    ORDER BY w.priority DESC, w.entered_at, w.id
    LIMIT 1;
$$;

CREATE OR REPLACE FUNCTION oftalmo.create_slot_offer(p_slot_id bigint, p_source_appointment_id bigint)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = pg_catalog, oftalmo
AS $$
DECLARE
    v_slot appointment_slots%ROWTYPE;
    v_latest_cancelled bigint;
    v_waiting_id bigint;
    v_patient_id bigint;
    v_offer_id bigint;
    v_now timestamptz;
    v_expires_at timestamptz;
BEGIN
    PERFORM pg_advisory_xact_lock(83201, 2);

    SELECT * INTO v_slot FROM appointment_slots WHERE id = p_slot_id FOR UPDATE;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', false, 'error_code', 'slot_not_found');
    END IF;
    IF v_slot.status <> 'available' THEN
        RETURN jsonb_build_object('success', false, 'error_code', 'slot_not_available');
    END IF;
    IF v_slot.scheduled_at <= clock_timestamp() THEN
        RETURN jsonb_build_object('success', false, 'error_code', 'slot_in_past');
    END IF;

    SELECT id INTO v_latest_cancelled
    FROM appointments
    WHERE slot_id = p_slot_id AND status = 'cancelled'
    ORDER BY cancelled_at DESC, id DESC
    LIMIT 1;
    IF v_latest_cancelled IS NULL OR v_latest_cancelled IS DISTINCT FROM p_source_appointment_id THEN
        RETURN jsonb_build_object('success', false, 'error_code', 'invalid_offer_origin');
    END IF;

    v_waiting_id := select_eligible_patient(p_slot_id);
    IF v_waiting_id IS NOT NULL THEN
        SELECT patient_id INTO STRICT v_patient_id FROM waiting_list WHERE id = v_waiting_id FOR UPDATE;
    END IF;
    v_now := clock_timestamp();
    IF v_slot.scheduled_at <= v_now THEN
        RETURN jsonb_build_object('success', false, 'error_code', 'slot_in_past');
    END IF;
    IF v_waiting_id IS NULL THEN
        INSERT INTO events (event_type, entity_type, entity_id, description, payload)
        VALUES ('no_eligible_candidate', 'slot', p_slot_id, 'Vaga sem candidato elegível.',
                jsonb_build_object('appointment_id', p_source_appointment_id));
        RETURN jsonb_build_object('success', true, 'slot_id', p_slot_id, 'offer_id', NULL,
                                  'status', 'no_eligible_candidate');
    END IF;

    v_expires_at := least(v_now + interval '30 minutes', v_slot.scheduled_at);
    INSERT INTO slot_offers (
        slot_id, waiting_list_id, patient_id, source_appointment_id, status, sent_at, expires_at
    )
    VALUES (p_slot_id, v_waiting_id, v_patient_id, p_source_appointment_id, 'pending', v_now, v_expires_at)
    RETURNING id INTO v_offer_id;

    UPDATE appointment_slots SET status = 'reserved' WHERE id = p_slot_id;
    UPDATE waiting_list SET status = 'offered' WHERE id = v_waiting_id;

    INSERT INTO events (event_type, entity_type, entity_id, description, payload) VALUES
        ('candidate_selected', 'waiting_list', v_waiting_id, 'Candidato selecionado.',
         jsonb_build_object('slot_id', p_slot_id, 'offer_id', v_offer_id)),
        ('offer_created', 'offer', v_offer_id, 'Oferta pendente criada.',
         jsonb_build_object('slot_id', p_slot_id, 'waiting_list_id', v_waiting_id, 'expires_at', v_expires_at));

    RETURN jsonb_build_object('success', true, 'slot_id', p_slot_id, 'offer_id', v_offer_id,
                              'status', 'offer_created');
END;
$$;

CREATE OR REPLACE FUNCTION oftalmo.cancel_and_reoffer(p_appointment_id bigint)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = pg_catalog, oftalmo
AS $$
DECLARE
    v_appointment appointments%ROWTYPE;
    v_slot appointment_slots%ROWTYPE;
    v_now timestamptz;
    v_result jsonb;
BEGIN
    PERFORM pg_advisory_xact_lock(83201, 2);

    SELECT * INTO v_appointment FROM appointments WHERE id = p_appointment_id FOR UPDATE;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', false, 'error_code', 'appointment_not_found');
    END IF;
    IF v_appointment.status <> 'scheduled' THEN
        RETURN jsonb_build_object('success', false, 'error_code', 'appointment_not_scheduled');
    END IF;
    SELECT * INTO STRICT v_slot FROM appointment_slots WHERE id = v_appointment.slot_id FOR UPDATE;
    IF v_slot.status <> 'occupied' THEN
        RETURN jsonb_build_object('success', false, 'error_code', 'slot_not_occupied');
    END IF;
    v_now := clock_timestamp();
    IF v_slot.scheduled_at <= v_now THEN
        RETURN jsonb_build_object('success', false, 'error_code', 'slot_in_past');
    END IF;

    UPDATE appointments SET status = 'cancelled', cancelled_at = v_now WHERE id = p_appointment_id;
    UPDATE appointment_slots SET status = 'available' WHERE id = v_slot.id;

    INSERT INTO events (event_type, entity_type, entity_id, description, payload) VALUES
        ('appointment_cancelled', 'appointment', p_appointment_id, 'Agendamento cancelado.',
         jsonb_build_object('slot_id', v_slot.id)),
        ('slot_released', 'slot', v_slot.id, 'Vaga liberada pelo cancelamento.',
         jsonb_build_object('appointment_id', p_appointment_id));

    v_result := create_slot_offer(v_slot.id, p_appointment_id);
    -- O horário pode chegar entre o cancelamento e a tentativa de reoferta.
    IF v_result->>'error_code' = 'slot_in_past' THEN
        INSERT INTO events (event_type, entity_type, entity_id, description, payload)
        VALUES ('no_eligible_candidate', 'slot', v_slot.id, 'O horário chegou antes da reoferta.',
                jsonb_build_object('appointment_id', p_appointment_id));
        v_result := jsonb_build_object('success', true, 'slot_id', v_slot.id, 'offer_id', NULL,
                                       'status', 'no_eligible_candidate');
    ELSIF NOT (v_result->>'success')::boolean THEN
        RAISE EXCEPTION 'Falha inesperada na reoferta após cancelamento. Código %', v_result->>'error_code';
    END IF;
    RETURN v_result || jsonb_build_object('appointment_id', p_appointment_id);
END;
$$;

-- Compartilha o bloqueio e as transições comuns de aceite, recusa e expiração.
CREATE OR REPLACE FUNCTION oftalmo._respond_to_offer(p_offer_id bigint, p_action text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = pg_catalog, oftalmo
AS $$
DECLARE
    v_offer slot_offers%ROWTYPE;
    v_slot appointment_slots%ROWTYPE;
    v_waiting waiting_list%ROWTYPE;
    v_now timestamptz;
    v_status text;
    v_description text;
    v_appointment_id bigint;
    v_next_offer jsonb;
BEGIN
    PERFORM pg_advisory_xact_lock(83201, 2);

    IF p_action IS NULL OR p_action NOT IN ('accept', 'reject', 'expire') THEN
        RAISE EXCEPTION 'Ação interna inválida para oferta';
    END IF;
    SELECT * INTO v_offer FROM slot_offers WHERE id = p_offer_id FOR UPDATE;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', false, 'error_code', 'offer_not_found');
    END IF;
    IF v_offer.status = 'expired' THEN
        IF p_action = 'expire' THEN
            RETURN jsonb_build_object('success', true, 'offer_id', p_offer_id, 'status', 'expired');
        END IF;
        RETURN jsonb_build_object('success', false, 'offer_id', p_offer_id, 'error_code', 'offer_expired');
    END IF;
    IF v_offer.status <> 'pending' THEN
        RETURN jsonb_build_object('success', false, 'offer_id', p_offer_id, 'error_code', 'offer_not_pending');
    END IF;

    SELECT * INTO STRICT v_slot FROM appointment_slots WHERE id = v_offer.slot_id FOR UPDATE;
    SELECT * INTO STRICT v_waiting FROM waiting_list WHERE id = v_offer.waiting_list_id FOR UPDATE;
    IF v_slot.status <> 'reserved' OR v_waiting.status <> 'offered' THEN
        RETURN jsonb_build_object('success', false, 'offer_id', p_offer_id, 'error_code', 'invalid_reservation');
    END IF;
    v_now := clock_timestamp();

    IF v_now >= v_offer.expires_at THEN
        v_status := 'expired';
        v_description := 'Oferta expirada.';
    ELSIF p_action = 'expire' THEN
        RETURN jsonb_build_object('success', false, 'offer_id', p_offer_id, 'error_code', 'offer_not_expired');
    ELSIF p_action = 'accept' THEN
        IF NOT v_waiting.available_for_anticipation
            OR v_waiting.specialty <> v_slot.specialty OR v_waiting.procedure <> v_slot.procedure
            OR v_now >= v_slot.scheduled_at
            OR _patient_has_conflict(v_offer.patient_id, v_slot.scheduled_at) THEN
            RETURN jsonb_build_object('success', false, 'offer_id', p_offer_id,
                                      'error_code', 'patient_unavailable');
        END IF;
        v_status := 'accepted';
        v_description := 'Oferta aceita.';
    ELSE
        v_status := 'rejected';
        v_description := 'Oferta recusada.';
    END IF;

    UPDATE slot_offers SET status = v_status, responded_at = v_now WHERE id = p_offer_id;
    INSERT INTO events (event_type, entity_type, entity_id, description, payload)
    VALUES ('offer_' || v_status, 'offer', p_offer_id, v_description,
            jsonb_build_object('slot_id', v_slot.id, 'waiting_list_id', v_waiting.id));

    IF v_status = 'accepted' THEN
        INSERT INTO appointments (slot_id, patient_id, status, created_at, source_offer_id)
        VALUES (v_slot.id, v_offer.patient_id, 'scheduled', v_now, p_offer_id)
        RETURNING id INTO v_appointment_id;
        UPDATE appointment_slots SET status = 'occupied' WHERE id = v_slot.id;
        UPDATE waiting_list
        SET status = 'scheduled', scheduled_at = v_slot.scheduled_at
        WHERE id = v_waiting.id;
        INSERT INTO events (event_type, entity_type, entity_id, description, payload)
        VALUES ('slot_recovered', 'slot', v_slot.id, 'Vaga recuperada.',
                jsonb_build_object('offer_id', p_offer_id, 'appointment_id', v_appointment_id));
        RETURN jsonb_build_object('success', true, 'offer_id', p_offer_id, 'status', 'accepted',
                                  'appointment_id', v_appointment_id);
    END IF;

    UPDATE waiting_list SET status = 'waiting' WHERE id = v_waiting.id;
    UPDATE appointment_slots SET status = 'available' WHERE id = v_slot.id;
    INSERT INTO events (event_type, entity_type, entity_id, description, payload)
    VALUES ('slot_released', 'slot', v_slot.id, 'Vaga liberada após encerramento da oferta.',
            jsonb_build_object('offer_id', p_offer_id, 'offer_status', v_status));

    IF v_status = 'expired' THEN
        IF p_action = 'expire' THEN
            RETURN jsonb_build_object('success', true, 'offer_id', p_offer_id, 'status', 'expired');
        END IF;
        RETURN jsonb_build_object('success', false, 'offer_id', p_offer_id, 'error_code', 'offer_expired');
    END IF;

    v_next_offer := create_slot_offer(v_slot.id, v_offer.source_appointment_id);
    IF NOT (v_next_offer->>'success')::boolean AND v_next_offer->>'error_code' <> 'slot_in_past' THEN
        RAISE EXCEPTION 'Falha inesperada na reoferta após recusa. Código %', v_next_offer->>'error_code';
    END IF;
    RETURN jsonb_build_object('success', true, 'offer_id', p_offer_id, 'status', 'rejected',
                              'next_offer_id', v_next_offer->'offer_id');
END;
$$;

CREATE OR REPLACE FUNCTION oftalmo.accept_offer(p_offer_id bigint)
RETURNS jsonb
LANGUAGE sql
SET search_path = pg_catalog, oftalmo
AS $$ SELECT _respond_to_offer(p_offer_id, 'accept'); $$;

CREATE OR REPLACE FUNCTION oftalmo.reject_offer(p_offer_id bigint)
RETURNS jsonb
LANGUAGE sql
SET search_path = pg_catalog, oftalmo
AS $$ SELECT _respond_to_offer(p_offer_id, 'reject'); $$;

CREATE OR REPLACE FUNCTION oftalmo.expire_offer(p_offer_id bigint)
RETURNS jsonb
LANGUAGE sql
SET search_path = pg_catalog, oftalmo
AS $$ SELECT _respond_to_offer(p_offer_id, 'expire'); $$;

COMMIT;
