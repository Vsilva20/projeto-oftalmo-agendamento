"""Páginas do painel administrativo."""

import pandas as pd
import plotly.express as px
import streamlit as st

import database as db
import services
from components import (
    APPOINTMENT_STATUS, AVAILABILITY, ENTITY_TYPE, EVENT_TYPE, OFFER_STATUS,
    PRIORITY, QUEUE_STATUS, SLOT_STATUS, TIMEZONE, date_filter, filter_pick, local_times,
    number, view_table,
)

EVENT_COLUMNS = {
    "created_at": "Horário", "event_type": "Evento", "entity_type": "Entidade",
    "entity_id": "ID", "description": "Descrição",
}
EVENT_LABELS = {"event_type": EVENT_TYPE, "entity_type": ENTITY_TYPE}
PAYLOAD_FIELDS = {
    "appointment_id", "offer_id", "slot_id", "waiting_list_id", "expires_at", "offer_status",
}


def _bar(counts, name, color, *, horizontal=False):
    if counts.empty or counts.sum() == 0:
        st.info("Ainda não há registros para este gráfico.")
        return
    data = counts.rename_axis(name).reset_index(name="Total")
    fig = px.bar(data, x="Total" if horizontal else name, y=name if horizontal else "Total")
    fig.update_traces(marker_color=color, hovertemplate="%{x}<br>%{y}<extra></extra>")
    fig.update_layout(
        height=255, margin=dict(l=8, r=8, t=12, b=8),
        paper_bgcolor="rgba(0,0,0,0)", plot_bgcolor="rgba(0,0,0,0)",
        font=dict(color="#12304A"), showlegend=False,
    )
    fig.update_xaxes(title=None, gridcolor="#DCE5EC")
    fig.update_yaxes(title=None, gridcolor="#DCE5EC")
    st.plotly_chart(fig, width="stretch", config={"displayModeBar": False})


def overview():
    metrics = db.indicators()
    active = db.waiting_list().query("status in ['waiting', 'offered']")
    recent = db.events(limit=6)

    st.title("HealthTech — Oftalmologia SCS")
    st.caption("Gestão inteligente da capacidade de atendimento")
    primary = st.columns(4)
    primary[0].metric("Consultas futuras", number(metrics.future_scheduled), border=True)
    primary[1].metric("Pacientes na fila ativa", number(metrics.patients_waiting_active), border=True)
    primary[2].metric(
        "Recuperações acumuladas", number(metrics.recoveries_total), border=True,
        help="Inclui consultas recuperadas que foram canceladas posteriormente.",
    )
    rate = metrics.historical_no_show_rate
    primary[3].metric(
        "Absenteísmo histórico", f"{number(rate * 100, 1)}%" if pd.notna(rate) else "—",
        border=True, help="Cenário sintético. Não comparecimentos divididos pelas consultas passadas "
        "com desfecho realizado ou não compareceu.",
    )
    secondary = st.columns(4)
    for column, label, value in zip(secondary, (
        "Vagas futuras disponíveis", "Vagas reservadas", "Ofertas pendentes",
        "Vagas recuperadas ocupadas",
    ), (metrics.future_slots_available, metrics.slots_reserved, metrics.offers_pending,
        metrics.recovered_slots_occupied), strict=True):
        column.metric(label, number(value), border=True)

    charts = st.columns([1, 1, 1.25])
    with charts[0], st.container(border=True):
        st.subheader("Agendamentos")
        counts = pd.Series({
            APPOINTMENT_STATUS[status]: metrics[f"appointments_{status}"]
            for status in APPOINTMENT_STATUS
        })
        _bar(counts, "Status", "#287DA8")
    with charts[1], st.container(border=True):
        st.subheader("Fila por prioridade")
        counts = active["priority"].value_counts().reindex([3, 2, 1], fill_value=0)
        _bar(counts.rename(index=PRIORITY), "Prioridade", "#23846C")
    with charts[2], st.container(border=True):
        st.subheader("Demanda na fila")
        _bar(active["procedure"].value_counts(ascending=True), "Procedimento", "#287DA8", horizontal=True)

    st.subheader("Atividade recente")
    view_table(recent, {
        "created_at": "Horário", "event_type": "Evento", "description": "Descrição",
    }, dates=("created_at",), labels={"event_type": EVENT_TYPE})


def _cancel_panel(rows):
    st.subheader("Cancelar consulta")
    if feedback := st.session_state.pop("cancel_feedback", None):
        kind, message = feedback
        if kind == "success":
            st.success(message)
        else:
            st.error(message)

    pending_id = st.session_state.get("cancel_pending")
    if pending_id is not None:
        status = db.appointment_status(pending_id)
        if status == "cancelled":
            st.success(f"O PostgreSQL confirmou o cancelamento do agendamento {pending_id}.")
            del st.session_state["cancel_pending"]
        elif not st.session_state.get("refresh_data"):
            st.warning("Atualize os dados antes de iniciar outra tentativa. A solicitação pode ter sido aplicada.")
            return
        else:
            del st.session_state["cancel_pending"]
            st.info("A situação do agendamento foi consultada novamente no PostgreSQL.")

    candidates = rows.loc[rows["cancellable"].eq(True)].set_index("id")
    if candidates.empty:
        st.info("Nenhum agendamento futuro disponível para cancelamento nesta seleção.")
        return

    with st.container(border=True):
        selected = st.selectbox(
            "Agendamento futuro", candidates.index.tolist(), index=None, key="cancel_selection",
            format_func=lambda value: f"#{value} · {candidates.at[value, 'patient']}",
            placeholder="Selecione um agendamento",
        )
        if selected is None:
            return
        item = candidates.loc[selected]
        time = pd.Timestamp(item.scheduled_at).tz_convert(TIMEZONE)
        st.write(f"**{item.patient}** · {item.procedure}")
        st.caption(f"{time:%d/%m/%Y às %H:%M} · Agendamento #{selected}")
        confirm_key = f"confirm_cancel_{selected}"
        if st.session_state.pop("clear_cancel_confirmation", None) == confirm_key:
            st.session_state.pop(confirm_key, None)
        confirmed = st.checkbox("Confirmo o cancelamento deste agendamento.", key=confirm_key)
        if not st.button("Cancelar agendamento", key="submit_cancel", type="primary", disabled=not confirmed):
            return

    appointment_id = int(selected)
    with st.spinner("Processando cancelamento…"):
        try:
            result = services.cancel_appointment(appointment_id)
        except services.WebhookError as error:
            st.session_state["cancel_feedback"] = ("error", str(error))
            if error.uncertain:
                st.session_state["cancel_pending"] = appointment_id
        else:
            if result["status"] == "offer_created":
                detail = f"Oferta #{result['offer_id']} criada. A vaga ficou reservada."
            else:
                detail = "A vaga foi liberada e permanece disponível porque não há candidato elegível."
            st.session_state["cancel_feedback"] = ("success", f"Agendamento #{appointment_id} cancelado. {detail}")
    st.session_state["clear_cancel_confirmation"] = confirm_key
    st.rerun()


def agenda():
    rows = db.appointments()
    capacity = db.future_capacity()
    st.title("Agenda de consultas")
    st.caption("Capacidade futura e agendamentos do cenário sintético")
    capacity_labels = {"available": "Vagas disponíveis", "reserved": "Vagas reservadas", "occupied": "Vagas ocupadas"}
    for column, (status, label) in zip(st.columns(3), capacity_labels.items(), strict=True):
        column.metric(label, number(capacity.get(status, 0)), border=True)

    left, middle, right = st.columns(3)
    statuses = left.multiselect("Status", list(APPOINTMENT_STATUS), format_func=APPOINTMENT_STATUS.__getitem__)
    procedures = middle.multiselect("Procedimento", sorted(rows["procedure"].unique()))
    patient = right.text_input("Nome ou ID do paciente").strip()
    selected = filter_pick(filter_pick(rows, "status", statuses), "procedure", procedures)
    selected = date_filter(selected, "scheduled_at", "agenda_period")
    if patient:
        names = selected["patient"].str.contains(patient, case=False, regex=False)
        ids = selected["patient_id"].astype(str).eq(patient)
        selected = selected[names | ids]

    st.subheader("Agendamentos")
    view_table(selected, {
        "id": "Agendamento", "patient": "Paciente", "procedure": "Procedimento",
        "scheduled_at": "Consulta", "status": "Status", "slot_status": "Vaga",
        "source_offer_id": "Oferta de origem",
    }, dates=("scheduled_at",), labels={"status": APPOINTMENT_STATUS, "slot_status": SLOT_STATUS},
        integers=("source_offer_id",))
    _cancel_panel(selected)


def queue():
    rows = db.waiting_list()
    active = rows[rows["status"].isin(["waiting", "offered"])]
    st.title("Fila de espera")
    st.caption("Prioridades experimentais do MVP, sem finalidade de protocolo clínico.")
    total, wait, available = st.columns(3)
    total.metric("Pacientes na fila ativa", number(active["patient_id"].nunique()), border=True)
    wait.metric("Espera média na fila ativa",
                f"{number(active['wait_days'].mean(), 1)} dias" if not active.empty else "—", border=True)
    available.metric(
        "Disponíveis para antecipação",
        number(active.loc[active["available"].eq(True), "patient_id"].nunique()), border=True,
    )

    first, second, third, fourth = st.columns(4)
    procedures = first.multiselect("Procedimento", sorted(rows["procedure"].unique()))
    priorities = second.multiselect("Prioridade", list(PRIORITY), format_func=PRIORITY.__getitem__)
    availability = third.multiselect("Antecipação", list(AVAILABILITY), format_func=AVAILABILITY.__getitem__)
    statuses = fourth.multiselect("Status", list(QUEUE_STATUS), format_func=QUEUE_STATUS.__getitem__)
    for field, values in (("procedure", procedures), ("priority", priorities),
                          ("available", availability), ("status", statuses)):
        rows = filter_pick(rows, field, values)
    view_table(rows, {
        "patient": "Paciente", "procedure": "Procedimento", "priority": "Prioridade",
        "entered_at": "Entrada na fila", "wait_days": "Espera (dias)",
        "available": "Antecipação", "status": "Status",
    }, dates=("entered_at",), labels={
        "priority": PRIORITY, "status": QUEUE_STATUS, "available": AVAILABILITY,
    })


def offer_page():
    rows = db.offers()
    st.title("Ofertas de vagas")
    counts = rows["status"].value_counts()
    for column, (status, label) in zip(st.columns(4), OFFER_STATUS.items(), strict=True):
        column.metric(label, number(counts.get(status, 0)), border=True)

    left, right = st.columns(2)
    statuses = left.multiselect("Status", list(OFFER_STATUS), format_func=OFFER_STATUS.__getitem__)
    procedures = right.multiselect("Procedimento", sorted(rows["procedure"].unique()))
    selected = filter_pick(filter_pick(rows, "status", statuses), "procedure", procedures).copy()
    overdue = selected["overdue"].eq(True)
    selected.loc[overdue, "status"] = "overdue"
    if overdue.any():
        st.warning("Há ofertas pendentes com prazo vencido. O estado exibido no contador é o persistido no banco.")
    view_table(selected, {
        "id": "Oferta", "slot_id": "Vaga", "patient": "Candidato", "procedure": "Procedimento",
        "scheduled_at": "Consulta", "sent_at": "Envio", "expires_at": "Prazo",
        "responded_at": "Resposta", "status": "Status",
    }, dates=("scheduled_at", "sent_at", "expires_at", "responded_at"),
        labels={"status": {**OFFER_STATUS, "overdue": "Pendente · prazo vencido"}})


def history():
    rows = db.events()
    st.title("Histórico operacional")
    st.caption("Eventos registrados pelo fluxo de recuperação de vagas")
    selected_types = st.multiselect("Tipo de evento", list(EVENT_TYPE), format_func=EVENT_TYPE.__getitem__)
    rows = filter_pick(date_filter(rows, "created_at", "history_period"), "event_type", selected_types)
    view_table(rows, EVENT_COLUMNS, dates=("created_at",), labels=EVENT_LABELS)
    if rows.empty:
        return

    items = rows.set_index("id")
    selected = st.selectbox(
        "Detalhes do evento", items.index.tolist(), index=None,
        format_func=lambda value: f"#{value} · {EVENT_TYPE[items.at[value, 'event_type']]}",
        placeholder="Selecione um evento",
    )
    if selected is not None:
        payload = items.at[selected, "payload"]
        details = {key: value for key, value in payload.items()
                   if key in PAYLOAD_FIELDS and isinstance(value, (int, str))}
        if details:
            st.json(details, expanded=True)
        else:
            st.caption("Sem detalhes operacionais adicionais.")


def diagnosis():
    st.title("Diagnóstico")
    st.button("Verificar novamente as conexões")
    st.success("Streamlit em execução.")
    if db.check_postgres():
        st.success("PostgreSQL conectado.")
    else:
        st.error("PostgreSQL indisponível. Verifique o serviço e a configuração do banco.")
    if services.check_n8n():
        st.success("n8n disponível.")
    else:
        st.error("n8n indisponível. Verifique o serviço e tente novamente.")
