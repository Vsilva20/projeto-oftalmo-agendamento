"""Consultas de leitura do dashboard administrativo."""

import os
from contextlib import closing

import pandas as pd
import psycopg


class DatabaseUnavailable(RuntimeError):
    """Falha de acesso apresentada sem detalhes de conexão."""


def read_frame(sql, params=None):
    try:
        with closing(
            psycopg.connect(
                host=os.environ["DB_HOST"],
                port=os.environ["DB_PORT"],
                dbname=os.environ["POSTGRES_DB"],
                user=os.environ["POSTGRES_USER"],
                password=os.environ["POSTGRES_PASSWORD"],
                connect_timeout=3,
                autocommit=True,
                options="-c default_transaction_read_only=on -c statement_timeout=5000",
            )
        ) as connection, connection.cursor() as cursor:
            cursor.execute(sql, params)
            return pd.DataFrame.from_records(
                cursor.fetchall(), columns=[column.name for column in cursor.description]
            )
    except (KeyError, psycopg.Error) as error:
        raise DatabaseUnavailable from error


def check_postgres():
    try:
        return read_frame("SELECT 1 AS ready").iat[0, 0] == 1
    except DatabaseUnavailable:
        return False


def indicators():
    return read_frame("""
        SELECT i.*, (
            SELECT count(*)
            FROM oftalmo.appointments a
            JOIN oftalmo.appointment_slots s ON s.id = a.slot_id
            WHERE a.status = 'scheduled' AND s.scheduled_at > statement_timestamp()
        ) AS future_scheduled
        FROM oftalmo.operational_indicators i
    """).iloc[0]


def appointments():
    return read_frame("""
        SELECT a.id, p.id AS patient_id, p.name AS patient, s.procedure,
               s.scheduled_at, a.status, s.status AS slot_status, a.source_offer_id,
               (a.status = 'scheduled' AND s.status = 'occupied'
                   AND s.scheduled_at > statement_timestamp()) AS cancellable
        FROM oftalmo.appointments a
        JOIN oftalmo.appointment_slots s ON s.id = a.slot_id
        JOIN oftalmo.patients p ON p.id = a.patient_id
        ORDER BY s.scheduled_at, a.id
    """)


def appointment_status(appointment_id):
    rows = read_frame(
        "SELECT status FROM oftalmo.appointments WHERE id = %s", (appointment_id,)
    )
    return rows.iat[0, 0] if not rows.empty else None


def future_capacity():
    return read_frame("""
        SELECT status, count(*) AS total
        FROM oftalmo.appointment_slots
        WHERE scheduled_at > statement_timestamp()
        GROUP BY status
    """).set_index("status")["total"]


def waiting_list():
    return read_frame("""
        SELECT w.id, w.patient_id, p.name AS patient, w.procedure, w.priority,
               w.entered_at, w.available_for_anticipation AS available, w.status,
               greatest(0, floor(extract(epoch FROM (
                   coalesce(acceptance.responded_at, statement_timestamp()) - w.entered_at
               )) / 86400))::int AS wait_days
        FROM oftalmo.waiting_list w
        JOIN oftalmo.patients p ON p.id = w.patient_id
        LEFT JOIN LATERAL (
            SELECT o.responded_at
            FROM oftalmo.slot_offers o
            WHERE o.waiting_list_id = w.id AND o.status = 'accepted'
            ORDER BY o.responded_at DESC, o.id DESC
            LIMIT 1
        ) acceptance ON w.status = 'scheduled'
        ORDER BY w.priority DESC, w.entered_at, w.id
    """)


def offers():
    return read_frame("""
        SELECT o.id, o.slot_id, p.name AS patient, s.procedure, s.scheduled_at,
               o.sent_at, o.expires_at, o.responded_at, o.status,
               (o.status = 'pending' AND o.expires_at <= statement_timestamp()) AS overdue
        FROM oftalmo.slot_offers o
        JOIN oftalmo.appointment_slots s ON s.id = o.slot_id
        JOIN oftalmo.patients p ON p.id = o.patient_id
        ORDER BY o.sent_at DESC, o.id DESC
    """)


def events(limit=None):
    return read_frame("""
        SELECT id, event_type, entity_type, entity_id, description, payload, created_at
        FROM oftalmo.events
        ORDER BY created_at DESC, id DESC
        LIMIT %s
    """, (limit,))


def simulation_patients():
    return read_frame("""
        SELECT p.id, p.name, p.age_group, count(o.id) AS awaiting_response
        FROM oftalmo.patients p
        LEFT JOIN oftalmo.slot_offers o ON o.patient_id = p.id
            AND o.status = 'pending' AND o.expires_at > statement_timestamp()
        GROUP BY p.id
        ORDER BY awaiting_response DESC, p.id
    """)


def patient_offers(patient_id):
    return read_frame("""
        SELECT o.id, o.slot_id, o.patient_id, w.id AS waiting_list_id,
               s.specialty, s.procedure, s.scheduled_at, o.sent_at, o.expires_at,
               o.responded_at, o.status, a.id::text AS appointment_id, a.status AS appointment_status,
               (o.status = 'pending' AND o.expires_at > statement_timestamp()) AS actionable
        FROM oftalmo.slot_offers o
        JOIN oftalmo.appointment_slots s ON s.id = o.slot_id
        JOIN oftalmo.waiting_list w ON w.id = o.waiting_list_id AND w.patient_id = o.patient_id
        LEFT JOIN oftalmo.appointments a ON a.source_offer_id = o.id
        WHERE o.patient_id = %s
        ORDER BY o.sent_at, o.id
    """, (patient_id,))
