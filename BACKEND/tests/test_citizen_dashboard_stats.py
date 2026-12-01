"""Isolation tests for the citizen analytics endpoint.

The application module performs database setup at import time. Stub that setup
before importing it so these tests never load local environment files or open a
database connection.
"""
import os
import sys
from datetime import datetime, timedelta
from pathlib import Path
from unittest.mock import patch
from zoneinfo import ZoneInfo

import dotenv
import sqlalchemy

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))


class _Connection:
    def __enter__(self):
        return self

    def __exit__(self, *_args):
        return False

    def execute(self, *_args, **_kwargs):
        return None


class _Engine:
    def connect(self):
        return _Connection()

    def begin(self):
        return _Connection()


def _empty_inspector(_engine):
    return type('Inspector', (), {'get_table_names': lambda _self: []})()


# main.py reads environment variables and initializes its schema at import.
# Replace those side effects here; the route tests below use a fake session.
with patch.object(dotenv, 'load_dotenv', lambda *_args, **_kwargs: False), \
        patch.dict(os.environ, {'DATABASE_URL': 'test', 'JWT_SECRET': 'unit-test'}), \
        patch.object(sqlalchemy, 'create_engine', lambda *_args, **_kwargs: _Engine()), \
        patch.object(sqlalchemy, 'inspect', _empty_inspector), \
        patch.object(sqlalchemy.MetaData, 'create_all', lambda *_args, **_kwargs: None):
    from fastapi.testclient import TestClient
    from BACKEND import main as backend


class _Rows:
    def __init__(self, rows):
        self.rows = rows

    def all(self):
        return self.rows

    def one(self):
        return self.rows[0]


class _ComplaintRows(list):
    def order_by(self, *_args):
        return self

    def all(self):
        return self


class _FakeSession:
    def __init__(self, datasets=None):
        self.datasets = datasets or {}
        self.query_user_ids = []

    def execute(self, statement):
        params = statement.compile().params
        user_id = next((v for v in params.values() if isinstance(v, int) and v in self.datasets), None)
        self.query_user_ids.append(user_id)
        data = self.datasets.get(user_id, {})
        if len(self.query_user_ids) % 3 == 1:
            return _Rows(data.get('statuses', []))
        if len(self.query_user_ids) % 3 == 2:
            return _Rows(data.get('daily', []))
        return _Rows([data.get('feedback', (None, 0))])

    def scalars(self, *_args, **_kwargs):
        return _ComplaintRows()


def _client(user=None, session=None):
    session = session or _FakeSession()
    backend.app.dependency_overrides[backend.get_db] = lambda: session
    if user is not None:
        backend.app.dependency_overrides[backend.current_user] = lambda: user
    return TestClient(backend.app), session


def _citizen(user_id):
    return backend.User(
        id=user_id,
        name=f'Citizen {user_id}',
        email=f'citizen{user_id}@example.test',
        password_hash='unused',
        role='citizen',
        active=True,
        is_active=True,
    )


def teardown_function():
    backend.app.dependency_overrides.clear()


def test_each_citizen_gets_only_their_own_aggregates():
    today = datetime.now(ZoneInfo('Asia/Manila')).date()
    session = _FakeSession({
        41: {
            'statuses': [('submitted', 2), ('in_progress', 4), ('resolved', 1)],
            'daily': [
                (today, 'submitted', 2),
                (today - timedelta(days=8), 'in_progress', 4),
            ],
            'feedback': (4, 1),
        },
        42: {
            'statuses': [('closed', 7)],
            'daily': [],
            'feedback': (2, 1),
        },
    })
    client, _ = _client(_citizen(41), session)
    response = client.get('/api/citizen/dashboard-stats?user_id=42')
    assert response.status_code == 200
    payload = response.json()['data']
    assert payload['pending'] == 2
    assert payload['in_progress_delta'] == -100
    assert payload['service_level_percent'] == 14.3
    assert payload['feedback_average'] == 4.0
    assert payload['total_complaints'] == 7
    assert len(payload['daily']) == 14
    assert payload['daily'][-1]['pending'] == 2
    assert set(session.query_user_ids) == {41}

    backend.app.dependency_overrides.clear()
    client, _ = _client(_citizen(42), session)
    response = client.get('/api/citizen/dashboard-stats')
    assert response.json()['data']['service_level_percent'] == 100.0
    assert set(session.query_user_ids[-3:]) == {42}


def test_citizen_without_complaints_gets_zero_values_and_null_rating():
    client, _ = _client(_citizen(53), _FakeSession({53: {}}))
    response = client.get('/api/citizen/dashboard-stats')
    assert response.status_code == 200
    payload = response.json()['data']
    assert payload['total_complaints'] == 0
    assert payload['pending'] == payload['in_progress'] == payload['solved'] == 0
    assert payload['service_level_percent'] == 0
    assert payload['feedback_average'] is None
    assert payload['feedback_count'] == 0
    assert len(payload['daily']) == 14
    assert all(day['pending'] == day['in_progress'] == 0 for day in payload['daily'])


def test_staff_role_is_rejected_and_existing_dashboard_route_remains_available():
    staff = _citizen(61)
    staff.role = 'staff'
    client, _ = _client(staff)
    assert client.get('/api/citizen/dashboard-stats').status_code == 403
    assert client.get('/api/dashboard/summary').status_code == 200
    backend.app.dependency_overrides.clear()
    admin = _citizen(62)
    admin.role = 'admin'
    client, _ = _client(admin)
    assert client.get('/api/dashboard/summary').status_code == 200


def test_unauthenticated_request_is_rejected():
    client, _ = _client(session=_FakeSession())
    assert client.get('/api/citizen/dashboard-stats').status_code == 401
