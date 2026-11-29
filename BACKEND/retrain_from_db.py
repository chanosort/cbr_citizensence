"""
Local supervised retraining script (Madyatmadja et al., 2023).

Reads original training data + staff/admin corrections from
classification_corrections_tbl, prints per-category training counts,
and saves an updated BACKEND/model_artifact.joblib locally.
"""

from __future__ import annotations

import os
from typing import List, Tuple

from dotenv import load_dotenv
from sqlalchemy import create_engine, text

from ml_classifier import _CAT_ID_TO_NAME
from train_classifier import train_and_save

_BASE_DIR = os.path.dirname(os.path.abspath(__file__))


def _get_engine():
    load_dotenv(os.path.join(_BASE_DIR, '.env'))
    load_dotenv()
    db_url = os.getenv('DATABASE_URL', '').strip()
    if db_url.startswith('postgres://'):
        db_url = db_url.replace('postgres://', 'postgresql://', 1)
    if db_url:
        try:
            eng = create_engine(db_url, pool_pre_ping=True)
            with eng.connect():
                pass
            return eng
        except Exception as e:
            print(f'[RETRAIN] PostgreSQL unavailable ({e}), falling back to local SQLite.')
    sqlite_path = os.path.join(_BASE_DIR, 'citizensense.db')
    return create_engine(f'sqlite:///{sqlite_path}', connect_args={'check_same_thread': False})


def load_corrections() -> List[Tuple[str, str, List[int]]]:
    eng = _get_engine()
    rows: List[Tuple[str, str, List[int]]] = []
    try:
        with eng.connect() as conn:
            res = conn.execute(text(
                'SELECT description, new_category_id, new_office_id '
                'FROM classification_corrections_tbl '
                'ORDER BY id ASC'
            ))
            for desc, cat_id, off_id in res.fetchall():
                cat_name = _CAT_ID_TO_NAME.get(cat_id)
                if desc and cat_name:
                    oids = [int(off_id)] if off_id else []
                    rows.append((str(desc), cat_name, oids))
    except Exception as e:
        print(f'[RETRAIN] Note reading classification_corrections_tbl: {e}')
    print(f'[RETRAIN] Loaded {len(rows)} correction(s) from database.')
    return rows


if __name__ == '__main__':
    corrections = load_corrections()
    train_and_save(extra_records=corrections)
