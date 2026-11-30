"""Testa a C2 no container Streamlit. A gravação real exige argumentos explícitos."""

import argparse
import os
import re
from unittest.mock import patch

import requests
from streamlit.testing.v1 import AppTest

import database as db
import services
from simulator import _when


def app_for(patient_id=None):
    app = AppTest.from_string(
        "from simulator import simulator\nsimulator()", default_timeout=30
    ).run()
    assert not app.exception, app.exception
    if patient_id is not None:
        choose(app, patient_id)
    return app


def choose(app, patient_id):
    app.selectbox(key="simulator_patient").set_value(int(patient_id)).run()
    assert not app.exception, app.exception


def offer_row(patient_id, offer_id):
    return db.patient_offers(patient_id).set_index("id").loc[offer_id]


def has_button(app, patient_id, offer_id, action):
    return any(button.key == f"simulator_{patient_id}_{offer_id}_{action}" for button in app.button)


def has_message(elements, substring):
    return any(substring in element.value for element in elements)


def chat_html(app):
    return "\n".join(widget.proto.body for widget in app.get("html") if "<style>" not in widget.proto.body)


def displayed_offer_ids(app):
    return {int(value) for value in re.findall(r'data-offer-id="(\d+)"', chat_html(app))}


def isolated(app, patient_id):
    displayed = displayed_offer_ids(app)
    actual = set(db.patient_offers(patient_id)["id"])
    assert displayed == actual, (displayed, actual)


def validate_reply_buttons(pending, patient_id, offer_id):
    cases = (
        ("accept", "accepted", "appointment_id", 987, "Consulta confirmada com sucesso!"),
        ("reject", "rejected", "next_offer_id", offer_id + 10, "Sua recusa foi registrada."),
    )
    for action, status, result_key, result_id, message in cases:
        result = {"success": True, "offer_id": offer_id, "status": status, result_key: result_id}
        response = requests.Response()
        response.status_code = 200
        persisted = pending.assign(
            status=status, actionable=False, responded_at=pending["expires_at"],
            appointment_id=str(result_id) if action == "accept" else None,
            appointment_status="scheduled" if action == "accept" else None,
        )
        with patch.object(db, "patient_offers", return_value=pending):
            app = app_for(patient_id)
        assert has_button(app, patient_id, offer_id, "accept")
        assert has_button(app, patient_id, offer_id, "reject")
        with (
            patch.object(db, "patient_offers", side_effect=[pending, persisted]),
            patch.object(response, "json", return_value=result),
            patch.object(services.requests, "post", return_value=response) as request,
        ):
            app.button(key=f"simulator_{patient_id}_{offer_id}_{action}").click().run()

        assert not app.exception, app.exception
        request.assert_called_once_with(
            f"{os.environ['N8N_BASE_URL'].rstrip('/')}/webhook/offers/respond",
            json={"offer_id": offer_id, "response": action}, timeout=(3, 18), allow_redirects=False,
        )
        assert 'class="sim-bubble sim-sent"' in chat_html(app)
        assert message in chat_html(app)
        assert not has_button(app, patient_id, offer_id, "accept")
        assert not has_button(app, patient_id, offer_id, "reject")


def validate_reads_and_errors():
    patients = db.simulation_patients()
    empty_id = next(int(patient) for patient in patients.id if db.patient_offers(int(patient)).empty)
    app = app_for(empty_id)
    assert "Nenhuma mensagem recebida até o momento." in chat_html(app)
    assert not displayed_offer_ids(app)

    stored = db.read_frame("SELECT id, patient_id FROM oftalmo.slot_offers ORDER BY id LIMIT 1").iloc[0]
    patient_id, offer_id = int(stored.patient_id), int(stored.id)
    rows = db.patient_offers(patient_id)
    choose(app, patient_id)
    assert displayed_offer_ids(app)
    isolated(app, patient_id)
    choose(app, empty_id)
    assert not displayed_offer_ids(app)
    choose(app, patient_id)
    app.button(key="simulator_refresh").click().run()
    isolated(app, patient_id)
    isolated(app_for(patient_id), patient_id)

    fixture = rows.loc[rows["id"].eq(offer_id)].copy()
    for state, message in (
        ("pending", "O prazo terminou. A oferta ainda consta como pendente"),
        ("expired", "Oferta expirada. O encerramento foi registrado."),
    ):
        expired = fixture.assign(status=state, actionable=False, responded_at=fixture["expires_at"])
        with patch.object(db, "patient_offers", return_value=expired):
            page = app_for(patient_id)
            assert message in chat_html(page)
            assert not has_button(page, patient_id, offer_id, "accept")
            assert not has_button(page, patient_id, offer_id, "reject")

    pending = fixture.assign(status="pending", actionable=True)
    with patch.object(db, "patient_offers", return_value=pending):
        page = app_for(patient_id)
        with patch.object(services.requests, "post", side_effect=requests.Timeout) as request:
            page.button(key=f"simulator_{patient_id}_{offer_id}_accept").click().run()
            assert not page.exception and has_message(page.warning, "não respondeu no prazo")
            assert not has_button(page, patient_id, offer_id, "accept")
            page.run()
            request.assert_called_once()
            page.button(key="simulator_refresh").click().run()
            assert not page.exception and has_button(page, patient_id, offer_id, "accept")

        # A releitura após o 410 apresenta o encerramento persistido da oferta.
        expired = fixture.assign(status="expired", actionable=False, responded_at=fixture["expires_at"])
        response = requests.Response()
        response.status_code = 410
        with patch.object(services.requests, "post", return_value=response) as request, patch.object(
            db, "patient_offers", side_effect=[pending, expired]
        ):
            page.button(key=f"simulator_{patient_id}_{offer_id}_accept").click().run()
            assert not page.exception and has_message(page.warning, "prazo de resposta")
            assert "Oferta expirada" in chat_html(page)
            assert not has_button(page, patient_id, offer_id, "accept")
            request.assert_called_once()

    validate_reply_buttons(pending, patient_id, offer_id)

    wrong = {"success": True, "offer_id": offer_id + 1, "status": "accepted", "appointment_id": 101}
    reply = requests.Response()
    reply.status_code = 200
    with patch.object(reply, "json", return_value=wrong), patch.object(services.requests, "post", return_value=reply):
        try:
            services.respond_to_offer(offer_id, "accept")
        except services.WebhookError as error:
            assert error.uncertain
        else:
            raise AssertionError("B2 retornou uma oferta diferente e deveria ser rejeitada")

    print("PASS C2 seleção, vazio, isolamento, histórico, expiração, HTTP 410, timeout, resposta divergente e dois botões B2 simulados")


def validate_real_rejection(offer_id, patient_id, slot_id):
    first = offer_row(patient_id, offer_id)
    assert first.actionable and first.slot_id == slot_id
    queue_before = db.waiting_list().set_index("id").loc[first.waiting_list_id]

    app = app_for(patient_id)
    assert f"Oferta #{offer_id} · Pendente" in chat_html(app)
    assert first.procedure in chat_html(app)
    date, hour = _when(first.scheduled_at).split(" às ")
    assert f"Data {date}" in chat_html(app)
    hour = hour.replace(":", "h")
    assert f"Horário {hour}" in chat_html(app)
    assert _when(first.expires_at) in chat_html(app)
    app.button(key=f"simulator_{patient_id}_{offer_id}_reject").click().run()
    assert not app.exception and "Sua recusa foi registrada." in chat_html(app)
    assert not has_button(app, patient_id, offer_id, "reject")
    assert offer_row(patient_id, offer_id).status == "rejected"
    returned = db.waiting_list().set_index("id").loc[first.waiting_list_id]
    assert returned.status == "waiting"
    assert returned.priority == queue_before.priority and returned.entered_at == queue_before.entered_at
    isolated(app, patient_id)

    new_offer = db.read_frame("""
        SELECT id, patient_id FROM oftalmo.slot_offers
        WHERE slot_id = %s AND status = 'pending'
    """, (slot_id,))
    if not new_offer.empty:
        next_offer, next_patient = map(int, new_offer.iloc[0])
        assert has_message(app.success, f"Reoferta gerada · #{next_offer}")
        choose(app, next_patient)
        isolated(app, next_patient)
        assert has_button(app, next_patient, next_offer, "accept")
        print(f"PASS recusa {offer_id}: reoferta {next_offer} para paciente {next_patient}, vaga {slot_id}")
    else:
        print(f"PASS recusa {offer_id}: vaga {slot_id} sem reoferta")


def validate_real_acceptance(offer_id, patient_id, slot_id):
    offer = offer_row(patient_id, offer_id)
    assert offer.actionable and offer.slot_id == slot_id
    baseline = db.indicators()
    baseline_events = set(db.events()["id"])

    app = app_for(patient_id)
    isolated(app, patient_id)
    assert has_button(app, patient_id, offer_id, "accept")
    app.button(key=f"simulator_{patient_id}_{offer_id}_accept").click().run()
    assert not app.exception and "Consulta confirmada com sucesso!" in chat_html(app)
    accepted = offer_row(patient_id, offer_id)
    assert accepted.status == "accepted" and accepted.appointment_status == "scheduled"
    appointment_id = int(accepted.appointment_id)
    assert f"Agendamento #{appointment_id}" in chat_html(app)
    assert not has_button(app, patient_id, offer_id, "accept")
    assert not has_button(app, patient_id, offer_id, "reject")

    reopened = app_for(patient_id)
    isolated(reopened, patient_id)
    assert f"Agendamento #{appointment_id}" in chat_html(reopened)
    appointment = db.appointments().set_index("id").loc[appointment_id]
    assert appointment.slot_status == "occupied" and appointment.patient_id == patient_id
    assert db.waiting_list().set_index("id").at[accepted.waiting_list_id, "status"] == "scheduled"
    updated = db.indicators()
    assert updated.recoveries_total == baseline.recoveries_total + 1
    assert updated.recovered_slots_occupied == baseline.recovered_slots_occupied + 1
    events = set(db.events().loc[lambda data: ~data.id.isin(baseline_events), "event_type"])
    assert {"offer_accepted", "slot_recovered"} <= events

    manager = AppTest.from_file("/app/app.py", default_timeout=30).run()
    manager_metrics = {metric.label: metric.value for metric in manager.metric}
    assert not manager.exception and manager_metrics["Recuperações acumuladas"] == str(updated.recoveries_total)
    print(f"PASS aceite {offer_id}: agendamento {appointment_id}, vaga {slot_id}, recuperações {updated.recoveries_total}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--reject", type=int, nargs=3, metavar=("OFERTA", "PACIENTE", "VAGA"))
    mode.add_argument("--accept", type=int, nargs=3, metavar=("OFERTA", "PACIENTE", "VAGA"))
    args = parser.parse_args()
    if args.reject:
        validate_real_rejection(*args.reject)
    elif args.accept:
        validate_real_acceptance(*args.accept)
    else:
        validate_reads_and_errors()
