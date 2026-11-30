"""Validação do dashboard no container Streamlit. Por padrão, apenas leituras."""

import argparse
from pathlib import Path
from unittest.mock import patch

import requests
from streamlit.testing.v1 import AppTest

import database as db
import services
from components import number


def render(page):
    script = f"""
import streamlit as st
from views import {page}
st.sidebar.button("Atualizar dados", key="refresh_data")
{page}()
"""
    app = AppTest.from_string(script, default_timeout=30).run()
    assert not app.exception, app.exception
    return app


def metric_values(app):
    return {metric.label: metric.value for metric in app.metric}


def validate_pages():
    overview = AppTest.from_file(str(Path.cwd() / "app.py"), default_timeout=30).run()
    assert not overview.exception, overview.exception
    assert overview.title[0].value == "HealthTech — Oftalmologia SCS"
    metrics = db.indicators()
    values = metric_values(overview)
    for label, key in {
        "Consultas futuras": "future_scheduled",
        "Pacientes na fila ativa": "patients_waiting_active",
        "Recuperações acumuladas": "recoveries_total",
        "Vagas futuras disponíveis": "future_slots_available",
        "Vagas reservadas": "slots_reserved",
        "Ofertas pendentes": "offers_pending",
        "Vagas recuperadas ocupadas": "recovered_slots_occupied",
    }.items():
        assert values[label] == number(metrics[key]), label
    assert len(overview.get("plotly_chart")) == 3

    agenda = render("agenda")
    agenda.text_input[0].set_value("resultado sem paciente").run()
    assert any("Nenhum registro" in info.value for info in agenda.info)
    agenda.text_input[0].set_value("").run()
    agenda.multiselect[0].set_value(["scheduled"]).run()
    assert not agenda.exception and set(agenda.dataframe[0].value["Status"]) == {"Agendado"}
    example = agenda.dataframe[0].value.iloc[0]
    expected = db.read_frame("""
        SELECT to_char(s.scheduled_at AT TIME ZONE 'America/Sao_Paulo', 'DD/MM/YYYY HH24:MI')
        FROM oftalmo.appointments a JOIN oftalmo.appointment_slots s ON s.id = a.slot_id
        WHERE a.id = %s
    """, (int(example["Agendamento"]),)).iat[0, 0]
    assert example["Consulta"] == expected

    queue = render("queue")
    assert metric_values(queue)["Pacientes na fila ativa"] == number(metrics.patients_waiting_active)
    assert queue.dataframe[0].value["Paciente"].tolist() == db.waiting_list()["patient"].tolist()
    queue.multiselect[1].set_value([3]).run()
    assert not queue.exception and set(queue.dataframe[0].value["Prioridade"]) == {"Preferencial"}

    offers = render("offer_page")
    assert metric_values(offers)["Pendente"] == number(metrics.offers_pending)
    if metrics.offers_accepted:
        offers.multiselect[0].set_value(["accepted"]).run()
        assert not offers.exception and set(offers.dataframe[0].value["Status"]) == {"Aceita"}

    history = render("history")
    cancelled = db.events().query("event_type == 'appointment_cancelled'")
    if not cancelled.empty:
        history.multiselect[0].set_value(["appointment_cancelled"]).run()
        assert not history.exception and set(history.dataframe[0].value["Evento"]) == {"Cancelamento"}
        history.selectbox[0].set_value(int(cancelled.iloc[0]["id"])).run()
        assert not history.exception and len(history.json) == 1

    diagnostics = render("diagnosis")
    diagnostics.button[1].click().run()
    assert not diagnostics.exception and len(diagnostics.success) == 3
    assert db.read_frame("SHOW transaction_read_only").iat[0, 0] == "on"
    print("PASS seis páginas, três gráficos, KPIs, filtros, data local e diagnóstico")


def validate_errors():
    for status in (400, 404, 409, 410, 500, 200):
        response = requests.Response()
        response.status_code = status
        with patch.object(services.requests, "post", return_value=response) as request:
            try:
                services.cancel_appointment(4)
            except services.WebhookError as error:
                assert error.uncertain == (status in {500, 200})
            else:
                raise AssertionError(f"HTTP {status} deveria falhar neste teste")
            request.assert_called_once()

    for error_type in (requests.Timeout, requests.ConnectionError):
        with patch.object(services.requests, "post", side_effect=error_type) as request:
            try:
                services.cancel_appointment(4)
            except services.WebhookError as error:
                assert error.uncertain
            else:
                raise AssertionError("Falha de transporte deveria ser tratada")
            request.assert_called_once()

    candidates = db.appointments().loc[lambda rows: rows["cancellable"]]
    if not candidates.empty:
        appointment = int(candidates.iloc[0]["id"])
        app = select_future(appointment)
        app.checkbox(key=f"confirm_cancel_{appointment}").check().run()
        with patch.object(
            services, "cancel_appointment", side_effect=services.WebhookError("Timeout de teste.", uncertain=True)
        ) as cancel:
            app.button(key="submit_cancel").click().run()
            assert not app.exception and len(app.warning) == 1 and not app.selectbox
            app.run()
            cancel.assert_called_once_with(appointment)
            app.button(key="refresh_data").click().run()
            assert not app.exception and app.selectbox
            cancel.assert_called_once_with(appointment)
    print("PASS falhas de HTTP, resposta inválida e timeout sem repetição automática")


def select_future(appointment_id):
    app = render("agenda")
    app.selectbox(key="cancel_selection").set_value(appointment_id).run()
    assert not app.exception, app.exception
    assert app.button(key="submit_cancel").proto.disabled
    return app


def validate_cancellation(appointment_id):
    before = db.appointments().set_index("id").loc[appointment_id]
    assert before.cancellable, "O agendamento indicado precisa estar agendado no futuro."
    old_ids = set(db.events()["id"])
    initial = db.indicators()

    app = select_future(appointment_id)
    app.checkbox(key=f"confirm_cancel_{appointment_id}").check().run()
    assert not app.button(key="submit_cancel").proto.disabled
    app.button(key="submit_cancel").click().run()
    assert not app.exception and len(app.success) == 1, (app.exception, app.error)
    after = app.dataframe[0].value.set_index("Agendamento").loc[appointment_id]
    assert after["Status"] == "Cancelado" and db.appointment_status(appointment_id) == "cancelled"
    assert not db.appointments().set_index("id").at[appointment_id, "cancellable"]

    changes = db.events().loc[lambda rows: ~rows["id"].isin(old_ids)]
    assert "appointment_cancelled" in set(changes["event_type"])
    app_changes = changes.loc[changes["event_type"].eq("appointment_cancelled"), "entity_id"]
    assert app_changes.tolist() == [appointment_id]
    new_metrics = db.indicators()
    assert new_metrics.future_scheduled == initial.future_scheduled - 1
    created = changes.loc[changes["event_type"].eq("offer_created"), "entity_id"].tolist()
    if created:
        assert len(created) == 1 and after["Vaga"] == "Reservada"
        offer = db.offers().set_index("id").loc[created[0]]
        assert offer.status == "pending"
        assert new_metrics.offers_pending == initial.offers_pending + 1
        assert f"Oferta #{created[0]}" in app.success[0].value
    else:
        assert after["Vaga"] == "Disponível"
        assert "no_eligible_candidate" in set(changes["event_type"])

    print(f"PASS cancelamento real pela Agenda, agendamento {appointment_id}, ofertas {created}, eventos {len(changes)}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--cancel-appointment", type=int, metavar="ID")
    args = parser.parse_args()
    if args.cancel_appointment is None:
        validate_pages()
        validate_errors()
    else:
        validate_cancellation(args.cancel_appointment)
