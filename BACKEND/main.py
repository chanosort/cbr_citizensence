import os, re, io, base64, hashlib, hmac, json, secrets, time, random, mimetypes
from datetime import date, datetime, timedelta, timezone
from typing import Annotated, Optional
from zoneinfo import ZoneInfo

from dotenv import load_dotenv
import bcrypt
import jwt
from fastapi import FastAPI, Depends, HTTPException, Header, Request
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse, FileResponse, Response
from pydantic import BaseModel, EmailStr, Field, StringConstraints, ValidationError
from sqlalchemy import create_engine, String, Integer, DateTime, Text, Boolean, Float, LargeBinary, ForeignKey, select, func, text
from sqlalchemy.orm import DeclarativeBase, Mapped, mapped_column, sessionmaker, Session

try:
    from ml_classifier import classifier as ml_classifier
    from routing_service import (
        create_routing_models,
        get_assigned_offices,
        get_office_responses,
        record_office_response,
        sync_complaint_offices,
    )
    from review_router import build_review_router
except ImportError:
    from BACKEND.ml_classifier import classifier as ml_classifier
    from BACKEND.routing_service import (
        create_routing_models,
        get_assigned_offices,
        get_office_responses,
        record_office_response,
        sync_complaint_offices,
    )
    from BACKEND.review_router import build_review_router

UPLOAD_DIR = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'uploads')
os.makedirs(UPLOAD_DIR, exist_ok=True)

_env_path = os.path.join(os.path.dirname(os.path.abspath(__file__)), '.env')
load_dotenv(_env_path)
load_dotenv()
DATABASE_URL = os.getenv('DATABASE_URL', '').strip()
if DATABASE_URL.startswith('postgres://'):
    DATABASE_URL = DATABASE_URL.replace('postgres://', 'postgresql://', 1)
JWT_SECRET = os.getenv('JWT_SECRET', '').strip()
SMTP_HOST = (os.getenv('SMTP_HOST') or os.getenv('SMTP_SERVER') or 'smtp.gmail.com').strip()
SMTP_PORT = int(os.getenv('SMTP_PORT', '587'))
SMTP_USER = os.getenv('SMTP_USER', '').strip()
SMTP_PASS = os.getenv('SMTP_PASS', '').replace(' ', '').strip()
BREVO_API_KEY = os.getenv('BREVO_API_KEY', '').strip()
APP_EMAIL_FROM = os.getenv('APP_EMAIL_FROM', SMTP_USER).strip()
if not JWT_SECRET:
    raise RuntimeError('JWT_SECRET is missing. Set a long random secret in backend/.env.')

if not DATABASE_URL:
    raise RuntimeError('DATABASE_URL is missing. Set a PostgreSQL connection string in environment or .env.')

try:
    db_engine = create_engine(DATABASE_URL, pool_pre_ping=True)
    with db_engine.connect() as conn:
        pass
    print('Connected to PostgreSQL successfully.')
except Exception as e:
    raise RuntimeError(f'Could not connect to PostgreSQL: {e}') from e

engine = db_engine
SessionLocal = sessionmaker(bind=engine, autoflush=False, expire_on_commit=False)

class Base(DeclarativeBase): pass

# ─── Models ──────────────────────────────────────────────────────────────────



OFFICE_SEEDS = [
    (1, 'City Engineering Office'),
    (2, 'City Health Office'),
    (3, 'City Environment & Natural Resources Office (CENRO)'),
    (4, 'City Social Welfare & Development Office (CSWDO)'),
    (5, 'City Disaster Risk Reduction & Management Office (CDRRMO)'),
    (6, 'City Public Safety Office (PSO)'),
    (7, "City Mayor's Office"),
]
BARANGAY_SEEDS = [
    (1, 'Antonio Luna'), (2, 'Bay-ang'), (3, 'Bayabas'), (4, 'Caasinan'),
    (5, 'Cabinet'), (6, 'Calamba'), (7, 'Calibunan'), (8, 'Comagascas'),
    (9, 'Concepcion'), (10, 'Del Pilar'), (11, 'Katugasan'), (12, 'Kauswagan'),
    (13, 'La Union'), (14, 'Mabini'), (15, 'Mahaba'), (16, 'Poblacion 1'),
    (17, 'Poblacion 2'), (18, 'Poblacion 3'), (19, 'Poblacion 4'),
    (20, 'Poblacion 5'), (21, 'Poblacion 6'), (22, 'Poblacion 7'),
    (23, 'Poblacion 8'), (24, 'Poblacion 9'), (25, 'Poblacion 10'),
    (26, 'Poblacion 11'), (27, 'Poblacion 12'), (28, 'Puting Bato'),
    (29, 'Sanghan'), (30, 'Soriano'), (31, 'Tolosa'),
]


class Office(Base):
    __tablename__ = 'citizensense_offices_tbl'
    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=False)
    name: Mapped[str] = mapped_column(String(160), unique=True)
    active: Mapped[bool] = mapped_column(Boolean, default=True)


class Barangay(Base):
    __tablename__ = 'citizensense_barangays_tbl'
    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=False)
    name: Mapped[str] = mapped_column(String(100), unique=True)


class ComplaintCategory(Base):
    __tablename__ = 'categories_tbl'
    category_id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=False)
    category_name: Mapped[str] = mapped_column(String(100), unique=True)
    description: Mapped[Optional[str]] = mapped_column(Text, nullable=True)
    created_at: Mapped[Optional[datetime]] = mapped_column(DateTime, nullable=True)


class ComplaintStatus(Base):
    __tablename__ = 'complaint_statuses_tbl'
    status_id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=False)
    status_name: Mapped[str] = mapped_column(String(50), unique=True)
    description: Mapped[Optional[str]] = mapped_column(Text, nullable=True)


class RiskLevel(Base):
    __tablename__ = 'risk_levels_tbl'
    risk_level_id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=False)
    risk_name: Mapped[str] = mapped_column(String(50), unique=True)
    description: Mapped[Optional[str]] = mapped_column(Text, nullable=True)


class User(Base):
    __tablename__ = 'citizensense_users_tbl'
    id: Mapped[int] = mapped_column(Integer, primary_key=True, index=True)
    name: Mapped[str] = mapped_column(String(160))
    username: Mapped[Optional[str]] = mapped_column(String(50), unique=True, index=True, nullable=True)
    email: Mapped[str] = mapped_column(String(254), unique=True, index=True)
    password_hash: Mapped[str] = mapped_column(String(256))
    # Roles: 'citizen' (default on self-registration), 'staff', 'admin'
    # Staff and admin accounts are created ONLY by an existing admin.
    role: Mapped[str] = mapped_column(String(20), default='citizen')
    office_id: Mapped[Optional[int]] = mapped_column(
        Integer, ForeignKey('citizensense_offices_tbl.id', ondelete='SET NULL'), nullable=True
    )
    active: Mapped[bool] = mapped_column(Boolean, default=True)
    is_active: Mapped[bool] = mapped_column(Boolean, default=True)
    # Email must be verified before the account can log in
    email_verified: Mapped[bool] = mapped_column(Boolean, default=False)
    avatar_url: Mapped[Optional[str]] = mapped_column(String(255), nullable=True)
    failed_login_attempts: Mapped[int] = mapped_column(Integer, default=0)
    locked_until: Mapped[Optional[datetime]] = mapped_column(DateTime(timezone=True), nullable=True)
    last_active_at: Mapped[Optional[datetime]] = mapped_column(DateTime(timezone=True), nullable=True)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=lambda: datetime.now(timezone.utc))

class UserAccessLog(Base):
    __tablename__ = 'citizensense_user_access_logs_tbl'
    id: Mapped[int] = mapped_column(Integer, primary_key=True, index=True)
    target_user_id: Mapped[Optional[int]] = mapped_column(
        ForeignKey('citizensense_users_tbl.id', ondelete='SET NULL'), nullable=True, index=True
    )
    changed_by_id: Mapped[Optional[int]] = mapped_column(
        ForeignKey('citizensense_users_tbl.id', ondelete='SET NULL'), nullable=True, index=True
    )
    action: Mapped[str] = mapped_column(String(20))
    reason: Mapped[Optional[str]] = mapped_column(Text, nullable=True)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=lambda: datetime.now(timezone.utc))

class ComplaintRow(Base):
    __tablename__ = 'complaints_tbl'
    id: Mapped[int] = mapped_column('complaint_id', Integer, primary_key=True, autoincrement=True)
    citizen_id: Mapped[int] = mapped_column(
        'user_id', Integer, ForeignKey('citizensense_users_tbl.id', ondelete='RESTRICT'), index=True
    )
    office_id: Mapped[Optional[int]] = mapped_column(
        Integer, ForeignKey('citizensense_offices_tbl.id', ondelete='SET NULL'), nullable=True
    )
    category_id: Mapped[Optional[int]] = mapped_column(
        Integer, ForeignKey('categories_tbl.category_id', ondelete='RESTRICT'), nullable=True, default=1
    )
    location_id: Mapped[Optional[int]] = mapped_column(
        Integer, ForeignKey('citizensense_barangays_tbl.id', ondelete='SET NULL'), nullable=True, default=1
    )
    location_details: Mapped[Optional[str]] = mapped_column(String(250), nullable=True)
    purok: Mapped[Optional[str]] = mapped_column(String(100), nullable=True)
    landmark: Mapped[Optional[str]] = mapped_column(String(250), nullable=True)
    risk_level_id: Mapped[Optional[int]] = mapped_column(
        Integer, ForeignKey('risk_levels_tbl.risk_level_id', ondelete='RESTRICT'), nullable=True, default=2
    )
    status_id: Mapped[Optional[int]] = mapped_column(
        Integer, ForeignKey('complaint_statuses_tbl.status_id', ondelete='RESTRICT'), nullable=True, default=1
    )
    title: Mapped[str] = mapped_column(String(200))
    description: Mapped[str] = mapped_column(Text)
    attachment_name: Mapped[Optional[str]] = mapped_column('attachment', String(255), nullable=True)
    date_resolved: Mapped[Optional[datetime]] = mapped_column(DateTime, nullable=True)
    status: Mapped[Optional[str]] = mapped_column(String(30), default='submitted', nullable=True)
    priority: Mapped[Optional[str]] = mapped_column(String(20), default='medium', nullable=True)
    sentiment: Mapped[Optional[str]] = mapped_column(String(20), default='neutral', nullable=True)
    confidence: Mapped[Optional[float]] = mapped_column(Float, default=0.0, nullable=True)
    response_message: Mapped[Optional[str]] = mapped_column(Text, nullable=True)
    co_office_ids: Mapped[Optional[str]] = mapped_column(String(100), default='', nullable=True)
    rating: Mapped[Optional[int]] = mapped_column(Integer, nullable=True)
    feedback_comment: Mapped[Optional[str]] = mapped_column(Text, nullable=True)
    feedback_at: Mapped[Optional[datetime]] = mapped_column(DateTime(timezone=True), nullable=True)
    flagged: Mapped[bool] = mapped_column(Boolean, default=False)
    flag_reason: Mapped[Optional[str]] = mapped_column(Text, nullable=True)
    needs_review: Mapped[bool] = mapped_column(Boolean, default=False)
    created_at: Mapped[datetime] = mapped_column('date_submitted', DateTime, default=lambda: datetime.now(timezone.utc), index=True)

# Stores OTP codes for email verification and password reset.
# Each row is single-use and expires after OTP_TTL_MINUTES.
class OtpToken(Base):
    __tablename__ = 'citizensense_otp_tokens_tbl'
    id: Mapped[int] = mapped_column(Integer, primary_key=True, index=True)
    email: Mapped[str] = mapped_column(String(254), index=True)
    # purpose: 'verify_email' | 'reset_password'
    purpose: Mapped[str] = mapped_column(String(30))
    code_hash: Mapped[str] = mapped_column(String(128))
    expires_at: Mapped[datetime] = mapped_column(DateTime(timezone=True))
    used: Mapped[bool] = mapped_column(Boolean, default=False)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=lambda: datetime.now(timezone.utc))

# ─── Notifications model ──────────────────────────────────────────────────────
# Stores in-app notifications per user.
# type: 'new_complaint' | 'status_update'
class Notification(Base):
    __tablename__ = 'citizensense_notifications_tbl'
    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True, index=True)
    # recipient user id
    user_id: Mapped[int] = mapped_column(
        Integer, ForeignKey('citizensense_users_tbl.id', ondelete='CASCADE'), index=True
    )
    complaint_id: Mapped[Optional[int]] = mapped_column(
        Integer, ForeignKey('complaints_tbl.complaint_id', ondelete='SET NULL'), nullable=True
    )
    # type: 'new_complaint' | 'status_update'
    type: Mapped[str] = mapped_column(String(30), default='new_complaint')
    text: Mapped[str] = mapped_column(Text)
    is_read: Mapped[bool] = mapped_column(Boolean, default=False)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=lambda: datetime.now(timezone.utc), index=True)

class ComplaintMessage(Base):
    __tablename__ = 'citizensense_complaint_messages_tbl'
    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True, index=True)
    complaint_id: Mapped[int] = mapped_column(
        Integer, ForeignKey('complaints_tbl.complaint_id', ondelete='CASCADE'), index=True
    )
    sender_id: Mapped[Optional[int]] = mapped_column(
        ForeignKey('citizensense_users_tbl.id', ondelete='SET NULL'), nullable=True
    )
    sender_role: Mapped[str] = mapped_column(String(20))
    sender_name: Mapped[str] = mapped_column(String(160))
    message: Mapped[str] = mapped_column(Text)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=lambda: datetime.now(timezone.utc), index=True)

class ActivityLog(Base):
    __tablename__ = 'citizensense_activity_logs_tbl'
    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True, index=True)
    actor_id: Mapped[Optional[int]] = mapped_column(
        ForeignKey('citizensense_users_tbl.id', ondelete='SET NULL'), nullable=True
    )
    actor_name: Mapped[str] = mapped_column(String(160))
    actor_role: Mapped[str] = mapped_column(String(20))
    action: Mapped[str] = mapped_column(String(60))
    summary: Mapped[str] = mapped_column(Text)
    target_type: Mapped[Optional[str]] = mapped_column(String(40), nullable=True)
    target_id: Mapped[Optional[int]] = mapped_column(Integer, nullable=True)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=lambda: datetime.now(timezone.utc), index=True)

class Announcement(Base):
    __tablename__ = 'citizensense_announcements_tbl'
    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True, index=True)
    title: Mapped[str] = mapped_column(String(200))
    content: Mapped[str] = mapped_column(Text)
    category: Mapped[str] = mapped_column(String(40), default='Announcement')
    status: Mapped[str] = mapped_column(String(20), default='approved')  # approved | pending | rejected
    is_active: Mapped[bool] = mapped_column(Boolean, default=True)
    created_by_id: Mapped[Optional[int]] = mapped_column(
        ForeignKey('citizensense_users_tbl.id', ondelete='SET NULL'), nullable=True, index=True
    )
    created_by_name: Mapped[str] = mapped_column(String(160))
    created_by_role: Mapped[str] = mapped_column(String(20), default='admin')
    reviewed_by_name: Mapped[Optional[str]] = mapped_column(String(160), nullable=True)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=lambda: datetime.now(timezone.utc), index=True)

class LoginAttempt(Base):
    __tablename__ = 'citizensense_login_attempts_tbl'
    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True, index=True)
    ip_address: Mapped[str] = mapped_column(String(64), index=True)
    account: Mapped[Optional[str]] = mapped_column(String(254), nullable=True)
    success: Mapped[bool] = mapped_column(Boolean, default=False)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=lambda: datetime.now(timezone.utc), index=True)

class SecurityQuestion(Base):
    __tablename__ = 'citizensense_security_questions_tbl'
    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True, index=True)
    user_id: Mapped[int] = mapped_column(
        Integer, ForeignKey('citizensense_users_tbl.id', ondelete='CASCADE'), index=True
    )
    question: Mapped[str] = mapped_column(String(512))
    answer_hash: Mapped[str] = mapped_column(String(256))
    position: Mapped[int] = mapped_column(Integer, default=1)

class ComplaintAttachment(Base):
    __tablename__ = 'complaint_attachments_tbl'
    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
    complaint_id: Mapped[int] = mapped_column(
        Integer, ForeignKey('complaints_tbl.complaint_id', ondelete='CASCADE'), unique=True, index=True
    )
    filename: Mapped[str] = mapped_column(String(255))
    content_type: Mapped[str] = mapped_column(String(100))
    data: Mapped[bytes] = mapped_column(LargeBinary)
    size_bytes: Mapped[int] = mapped_column(Integer)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=lambda: datetime.now(timezone.utc))

def _rename_tables_to_tbl(db_engine):
    """Rename legacy tables without _tbl suffix so every table ends with _tbl."""
    from sqlalchemy import text, inspect
    renames = [
        ('citizensense_users', 'citizensense_users_tbl'),
        ('citizensense_otp_tokens', 'citizensense_otp_tokens_tbl'),
        ('citizensense_notifications', 'citizensense_notifications_tbl'),
        ('citizensense_complaint_messages', 'citizensense_complaint_messages_tbl'),
        ('citizensense_activity_logs', 'citizensense_activity_logs_tbl'),
        ('citizensense_announcements', 'citizensense_announcements_tbl'),
        ('citizensense_login_attempts', 'citizensense_login_attempts_tbl'),
        ('citizensense_security_questions', 'citizensense_security_questions_tbl'),
    ]
    try:
        existing = set(inspect(db_engine).get_table_names())
        for old_name, new_name in renames:
            if old_name in existing and new_name not in existing:
                try:
                    with db_engine.begin() as conn:
                        conn.execute(text(f'ALTER TABLE "{old_name}" RENAME TO "{new_name}"'))
                except Exception as e:
                    print(f'Table rename note ({old_name} -> {new_name}): {e}')
    except Exception as e:
        print(f'Table inspect note: {e}')

ComplaintOffice, ComplaintResponse, ClassificationCorrection = create_routing_models(Base)
_rename_tables_to_tbl(engine)
Base.metadata.create_all(bind=engine)

def _run_migrations(db_engine):
    try:
        from sqlalchemy import text
        alters = [
            f'ALTER TABLE complaints_tbl ADD COLUMN {col} {col_type}'
            for col, col_type in [
                ('co_office_ids', 'VARCHAR(100)'),
                ('attachment', 'VARCHAR(255)'),
                ('response_message', 'TEXT'),
                ('sentiment', "VARCHAR(20) DEFAULT 'neutral'"),
                ('confidence', 'FLOAT DEFAULT 0.0'),
                ('status', "VARCHAR(30) DEFAULT 'submitted'"),
                ('priority', "VARCHAR(20) DEFAULT 'medium'"),
                ('rating', 'INTEGER'),
                ('feedback_comment', 'TEXT'),
                ('feedback_at', 'TIMESTAMP'),
                ('flagged', 'BOOLEAN DEFAULT FALSE'),
                ('flag_reason', 'TEXT'),
                ('needs_review', 'BOOLEAN DEFAULT FALSE'),
                ('location_details', 'VARCHAR(250)'),
                ('purok', 'VARCHAR(100)'),
                ('landmark', 'VARCHAR(250)'),
            ]
        ] + [
            'ALTER TABLE citizensense_users_tbl ADD COLUMN avatar_url VARCHAR(255)',
            'ALTER TABLE citizensense_users_tbl ADD COLUMN failed_login_attempts INTEGER DEFAULT 0',
            'ALTER TABLE citizensense_users_tbl ADD COLUMN locked_until TIMESTAMP',
            'ALTER TABLE citizensense_users_tbl ADD COLUMN last_active_at TIMESTAMP',
            'ALTER TABLE citizensense_users_tbl ADD COLUMN IF NOT EXISTS is_active BOOLEAN NOT NULL DEFAULT TRUE',
            'ALTER TABLE citizensense_security_questions_tbl ALTER COLUMN question TYPE VARCHAR(512)',
        ]
        for stmt in alters:
            try:
                with db_engine.begin() as conn:
                    conn.execute(text(stmt))
            except Exception:
                pass
    except Exception as e:
        print(f'Migration note: {e}')

_run_migrations(engine)

def _log_activity(db: Session, user: Optional['User'], action: str, summary: str, target_type: Optional[str] = None, target_id: Optional[int] = None):
    """Record a human-readable activity log entry for administrators."""
    try:
        entry = ActivityLog(
            actor_id=user.id if user else None,
            actor_name=user.name if user else 'System',
            actor_role=user.role if user else 'system',
            action=action,
            summary=summary,
            target_type=target_type,
            target_id=target_id,
        )
        db.add(entry)
        db.commit()
    except Exception as e:
        print(f'[activity_log] error: {e}')

# ─── Notification helpers ─────────────────────────────────────────────────────

def _push_notification(db: Session, user_id: int, complaint_id: int, notif_type: str, text: str):
    """Insert a single in-app notification row."""
    try:
        n = Notification(
            user_id=user_id,
            complaint_id=complaint_id,
            type=notif_type,
            text=text,
            is_read=False,
        )
        db.add(n)
    except Exception as e:
        print(f'[notify] push failed: {e}')

def _notify_new_complaint(db: Session, complaint: 'ComplaintRow', submitter: 'User'):
    """
    When a citizen submits a complaint:
     - Notify all admins (normal complaints show submitter name)
     - Notify all staff of the target office and co-offices (masked as Anonymous Citizen)
    """
    try:
        label = complaint.title[:60]
        admin_text = f"New complaint: \"{label}\" submitted by {submitter.name}."
        staff_text = f"New complaint: \"{label}\" submitted by Anonymous Citizen."

        # All admins
        admins = list(db.scalars(select(User).where(User.role == 'admin', User.active == True)))
        for a in admins:
            _push_notification(db, a.id, complaint.id, 'new_complaint', admin_text)

        # Staff of primary office and co-offices
        office_ids = {complaint.office_id}
        co_ids_raw = (complaint.co_office_ids or '').split(',')
        for x in co_ids_raw:
            x = x.strip()
            if x.isdigit():
                office_ids.add(int(x))

        staff_list = list(db.scalars(
            select(User).where(User.role == 'staff', User.active == True, User.office_id.in_(office_ids))
        ))
        for s in staff_list:
            _push_notification(db, s.id, complaint.id, 'new_complaint', staff_text)

        db.commit()
    except Exception as e:
        print(f'[notify] new_complaint error: {e}')

def _notify_status_change(
    db: Session,
    complaint: 'ComplaintRow',
    new_status: str,
    changed_by: 'User',
    office_id: Optional[int] = None,
):
    """
    Notify the citizen about an overall status transition or an office-specific update.
    """
    try:
        status_labels = {
            'received': 'has been received',
            'reviewed': 'has been reviewed',
            'in_progress': 'is now being processed',
            'resolved': 'has been resolved',
            'closed': 'has been closed',
        }
        label = status_labels.get(new_status, f'is now {new_status}')
        if office_id is not None:
            office_name = _OFFICE_NAMES.get(office_id, f'Office {office_id}')
            text = f"Update from {office_name} on your complaint \"{complaint.title[:60]}\": "
            text += (complaint.response_message or 'The office updated its progress.')[:180]
        else:
            text = f"Your complaint \"{complaint.title[:60]}\" {label}."
            if complaint.response_message:
                text += f" Response: {complaint.response_message[:100]}"

        _push_notification(db, complaint.citizen_id, complaint.id, 'status_update', text)
        db.commit()
    except Exception as e:
        print(f'[notify] status_change error: {e}')

app = FastAPI(title='CBR CitizenSense API', version='0.2.0')

app.add_middleware(
    CORSMiddleware,
    allow_origin_regex=r'.*',
    allow_credentials=True,
    allow_methods=['*'],
    allow_headers=['*'],
)

@app.exception_handler(HTTPException)
async def api_error_handler(request: Request, exc: HTTPException):
    detail = exc.detail if isinstance(exc.detail, dict) else {'code': 'REQUEST_ERROR', 'message': str(exc.detail), 'details': {}}
    return JSONResponse(status_code=exc.status_code, content={'error': {'code': detail.get('code', 'REQUEST_ERROR'), 'message': detail.get('message', 'Request failed.'), 'details': detail.get('details', {})}})

@app.exception_handler(Exception)
async def global_exception_handler(request: Request, exc: Exception):
    import traceback
    err_tb = traceback.format_exc()
    print(f'[GLOBAL 500] {exc}\n{err_tb}')
    return JSONResponse(status_code=500, content={'error': {'code': 'INTERNAL_ERROR', 'message': str(exc), 'details': {'traceback': err_tb}}})

# ─── DB helpers ──────────────────────────────────────────────────────────────

def get_db():
    db = SessionLocal()
    try: yield db
    finally: db.close()

def ok(data): return {'data': data}
def fail(status, code, message, details=None):
    raise HTTPException(status_code=status, detail={'code': code, 'message': message, 'details': details or {}})

# ─── Password & Security Policy ───────────────────────────────────────────────

OTP_TTL_MINUTES = 5
IDLE_TIMEOUT_MINUTES = 15
IP_BLOCK_THRESHOLD = 10
IP_BLOCK_WINDOW_MINUTES = 10

def _client_ip(request: Request) -> str:
    fwd = request.headers.get('x-forwarded-for', '').strip()
    if fwd:
        return fwd.split(',')[0].strip()[:64]
    return (request.client.host if request.client else 'unknown')[:64]

def _normalize_answer(answer: str) -> str:
    return re.sub(r'\s+', ' ', answer.strip().lower())

def _hash_answer(answer: str) -> str:
    return hash_password(_normalize_answer(answer))

def _verify_answer(answer: str, stored_hash: str) -> bool:
    return verify_password(_normalize_answer(answer), stored_hash)

def _encryption_keys() -> tuple[bytes, bytes]:
    secret = (os.getenv('DATA_ENCRYPTION_KEY', '').strip() or JWT_SECRET).encode('utf-8')
    enc_key = hashlib.sha256(b'citizensense-enc:' + secret).digest()
    mac_key = hashlib.sha256(b'citizensense-mac:' + secret).digest()
    return enc_key, mac_key

def _keystream(enc_key: bytes, nonce: bytes, length: int) -> bytes:
    out = bytearray()
    counter = 0
    while len(out) < length:
        out.extend(hashlib.sha256(enc_key + nonce + counter.to_bytes(4, 'big')).digest())
        counter += 1
    return bytes(out[:length])

def _encrypt_text(plaintext: str) -> str:
    """Encrypt sensitive text (e.g. security questions) with authenticated encryption."""
    raw = plaintext.encode('utf-8')
    enc_key, mac_key = _encryption_keys()
    nonce = secrets.token_bytes(16)
    stream = _keystream(enc_key, nonce, len(raw))
    ciphertext = bytes(a ^ b for a, b in zip(raw, stream))
    tag = hmac.new(mac_key, nonce + ciphertext, hashlib.sha256).digest()
    return 'enc:v1:' + base64.urlsafe_b64encode(nonce + tag + ciphertext).decode('ascii')

def _decrypt_text(stored: str) -> str:
    """Decrypt enc:v1: text; returns plaintext as-is for legacy unencrypted rows."""
    if not stored.startswith('enc:v1:'):
        return stored
    try:
        blob = base64.urlsafe_b64decode(stored[7:].encode('ascii'))
        nonce, tag, ciphertext = blob[:16], blob[16:48], blob[48:]
        enc_key, mac_key = _encryption_keys()
        expected = hmac.new(mac_key, nonce + ciphertext, hashlib.sha256).digest()
        if not hmac.compare_digest(tag, expected):
            return ''
        stream = _keystream(enc_key, nonce, len(ciphertext))
        return bytes(a ^ b for a, b in zip(ciphertext, stream)).decode('utf-8')
    except Exception:
        return ''

def _as_utc(dt: Optional[datetime]) -> Optional[datetime]:
    if dt is None:
        return None
    return dt.replace(tzinfo=timezone.utc) if dt.tzinfo is None else dt

def hash_password(password: str) -> str:
    return bcrypt.hashpw(password.encode('utf-8'), bcrypt.gensalt()).decode('utf-8')

def verify_password(password: str, stored: str) -> bool:
    try:
        if stored.startswith('$2a$') or stored.startswith('$2b$') or stored.startswith('$2y$'):
            return bcrypt.checkpw(password.encode('utf-8'), stored.encode('utf-8'))
        # Backwards compatibility for existing PBKDF2-HMAC-SHA256 hashes
        raw = base64.b64decode(stored.encode()); salt, digest = raw[:16], raw[16:]
        return hmac.compare_digest(hashlib.pbkdf2_hmac('sha256', password.encode(), salt, 310000), digest)
    except Exception: return False

def seed_defaults():
    try:
        with SessionLocal() as db:
            existing_office_ids = set(db.scalars(select(Office.id)).all())
            for office_id, office_name in OFFICE_SEEDS:
                if office_id not in existing_office_ids:
                    db.add(Office(id=office_id, name=office_name, active=True))
            db.flush()
            existing_barangay_ids = set(db.scalars(select(Barangay.id)).all())
            for barangay_id, barangay_name in BARANGAY_SEEDS:
                if barangay_id not in existing_barangay_ids:
                    db.add(Barangay(id=barangay_id, name=barangay_name))
            db.flush()
            db.commit()

            default_users = [
                # ── 2 Administrators (Control All) ──────────────────────
                {'name': 'Admin One (System Lead)', 'username': 'admin1', 'email': 'admin1@admin.com', 'role': 'admin', 'office_id': None},
                {'name': 'Admin Two (City Administrator)', 'username': 'admin2', 'email': 'admin2@admin.com', 'role': 'admin', 'office_id': None},
                {'name': 'Admin CitizenSense', 'username': 'admin', 'email': 'admin@admin.com', 'role': 'admin', 'office_id': None},

                # ── Office 1: City Engineering Office (2 Staff) ─────────
                {'name': 'Engr. Carlos Mendoza', 'username': 'eng1', 'email': 'eng1@staff.com', 'role': 'staff', 'office_id': 1},
                {'name': 'Engr. Sarah Dizon', 'username': 'eng2', 'email': 'eng2@staff.com', 'role': 'staff', 'office_id': 1},

                # ── Office 2: City Health Office (2 Staff) ──────────────
                {'name': 'Dr. Pedro Reyes', 'username': 'health1', 'email': 'health1@staff.com', 'role': 'staff', 'office_id': 2},
                {'name': 'Nurse Joy Bautista', 'username': 'health2', 'email': 'health2@staff.com', 'role': 'staff', 'office_id': 2},

                # ── Office 3: City Environment & Natural Resources (2 Staff)
                {'name': 'CENRO Officer Mark Tan', 'username': 'cenro1', 'email': 'cenro1@staff.com', 'role': 'staff', 'office_id': 3},
                {'name': 'CENRO Inspector Leah Cruz', 'username': 'cenro2', 'email': 'cenro2@staff.com', 'role': 'staff', 'office_id': 3},

                # ── Office 4: City Social Welfare & Development (2 Staff)
                {'name': 'CSWDO Worker Grace Aquino', 'username': 'cswdo1', 'email': 'cswdo1@staff.com', 'role': 'staff', 'office_id': 4},
                {'name': 'CSWDO Worker Noel Flores', 'username': 'cswdo2', 'email': 'cswdo2@staff.com', 'role': 'staff', 'office_id': 4},

                # ── Office 5: City Disaster Risk Reduction (2 Staff) ────
                {'name': 'CDRRMO Officer Roberto Lim', 'username': 'drrmo1', 'email': 'drrmo1@staff.com', 'role': 'staff', 'office_id': 5},
                {'name': 'CDRRMO Dispatcher Karen V.', 'username': 'drrmo2', 'email': 'drrmo2@staff.com', 'role': 'staff', 'office_id': 5},

                # ── Office 6: City Public Safety Office (2 Staff) ────────
                {'name': 'PSO Officer Dennis Castro', 'username': 'safety1', 'email': 'safety1@staff.com', 'role': 'staff', 'office_id': 6},
                {'name': 'PSO Marshall Liza Ramos', 'username': 'safety2', 'email': 'safety2@staff.com', 'role': 'staff', 'office_id': 6},

                # ── Office 7: City Mayor\'s Office (2 Staff) ─────────────
                {'name': 'Mayors Aide Antonio Luna', 'username': 'mayor1', 'email': 'mayor1@staff.com', 'role': 'staff', 'office_id': 7},
                {'name': 'Mayors Officer Beatriz Gomez', 'username': 'mayor2', 'email': 'mayor2@staff.com', 'role': 'staff', 'office_id': 7},

                # ── Citizens ─────────────────────────────────────────────
                {'name': 'Juan Dela Cruz', 'username': 'juan', 'email': 'citizen@gmail.com', 'role': 'citizen', 'office_id': None},
            ]

            added = 0
            for u in default_users:
                exists = db.scalar(select(User).where(
                    (func.lower(User.email) == u['email'].lower()) |
                    (func.lower(User.username) == u['username'].lower())
                ))
                if not exists:
                    db.add(User(
                        name=u['name'],
                        username=u['username'],
                        email=u['email'],
                        password_hash=hash_password('password123'),
                        role=u['role'],
                        office_id=u['office_id'],
                        active=True,
                        email_verified=True,
                    ))
                    added += 1
            if added > 0:
                db.commit()
                print(f'Default accounts seeded successfully: {added} users added.')
            ann_count = db.scalar(select(func.count(Announcement.id)))
            if not ann_count:
                db.add_all([
                    Announcement(
                        title='Welcome to Cabadbaran CitizenSense 2.0',
                        content='Submit community concerns anytime—our upgraded AI classifier routes them directly to the right Cabadbaran City office.',
                        category='Announcement',
                        status='approved',
                        is_active=True,
                        created_by_id=1,
                        created_by_name='Admin One (System Lead)',
                        created_by_role='admin',
                        reviewed_by_name='Admin One (System Lead)',
                    ),
                    Announcement(
                        title='Cabadbaran City Clean & Green Drive',
                        content='Report uncollected waste or clogged drainage early so CENRO and CDRRMO can respond before heavy rains.',
                        category='Promotion',
                        status='approved',
                        is_active=True,
                        created_by_id=1,
                        created_by_name='Admin One (System Lead)',
                        created_by_role='admin',
                        reviewed_by_name='Admin One (System Lead)',
                    ),
                ])
                db.commit()
    except Exception as e:
        print(f'Seed check skipped: {e}')

seed_defaults()

def _hash_otp(code: str) -> str:
    return hashlib.sha256(code.encode()).hexdigest()

# ─── JWT ──────────────────────────────────────────────────────────────────────

def b64(data: bytes) -> str: return base64.urlsafe_b64encode(data).rstrip(b'=').decode()

def make_token(user: User) -> str:
    now = int(time.time())
    return jwt.encode({'sub': str(user.id), 'role': user.role, 'iat': now, 'exp': now + 60 * 60 * 8}, JWT_SECRET, algorithm='HS256')

def decode_token(token: str):
    try:
        data = jwt.decode(token, JWT_SECRET, algorithms=['HS256'])
        data['sub'] = int(data['sub'])
        return data
    except Exception:
        raise HTTPException(401, detail={'code': 'INVALID_TOKEN', 'message': 'Session expired or invalid.', 'details': {}})

# ─── Auth dependencies ────────────────────────────────────────────────────────

def current_user(authorization: Optional[str] = Header(default=None), db: Session = Depends(get_db)) -> User:
    if not authorization or not authorization.startswith('Bearer '):
        raise HTTPException(401, detail={'code': 'UNAUTHORIZED', 'message': 'Please log in.', 'details': {}})
    payload = decode_token(authorization[7:])
    user = db.get(User, int(payload['sub']))
    if not user or not user.active or not user.is_active:
        raise HTTPException(401, detail={'code': 'ACCOUNT_REVOKED', 'message': 'Your account access has been revoked. Please contact an administrator.', 'details': {}})
    now = datetime.now(timezone.utc)
    last_active = _as_utc(user.last_active_at)
    if last_active is not None and (now - last_active) > timedelta(minutes=IDLE_TIMEOUT_MINUTES):
        raise HTTPException(401, detail={'code': 'SESSION_IDLE_TIMEOUT', 'message': 'Your session expired after 15 minutes of inactivity. Please log in again.', 'details': {}})
    if last_active is None or (now - last_active) > timedelta(seconds=30):
        user.last_active_at = now
        db.commit()
    return user

def require_role(user: User, *roles):
    if user.role not in roles:
        raise HTTPException(403, detail={'code': 'FORBIDDEN', 'message': 'You are not authorized for this action.', 'details': {}})

# ─── Email (Brevo HTTPS API primary for Render; SMTP fallback for localhost) ─────

def _send_email_smtp(to: str, subject: str, body: str) -> bool:
    """Send email via SMTP when running locally with SMTP_USER/SMTP_PASS configured."""
    if not (SMTP_USER and SMTP_PASS):
        return False
    try:
        import smtplib
        from email.message import EmailMessage
        from email.utils import parseaddr

        _, sender_email = parseaddr(APP_EMAIL_FROM or SMTP_USER)
        msg = EmailMessage()
        msg['Subject'] = subject
        msg['From'] = APP_EMAIL_FROM or SMTP_USER
        msg['To'] = to
        msg.set_content(body)

        with smtplib.SMTP(SMTP_HOST, SMTP_PORT, timeout=15) as server:
            server.ehlo()
            server.starttls()
            server.ehlo()
            server.login(SMTP_USER, SMTP_PASS)
            server.send_message(msg, from_addr=sender_email or SMTP_USER, to_addrs=[to])
        print(f'[SMTP] Email sent to {to} via {SMTP_HOST}:{SMTP_PORT}')
        return True
    except Exception as e:
        print(f'\n[EMAIL ERROR] SMTP send failed to {to}: {e}')
        return False


def _send_email(to: str, subject: str, body: str):
    """Send a plain-text email via Brevo HTTPS API (Render/prod), falling back
    to SMTP on localhost if BREVO_API_KEY is not set or fails.
    """
    if BREVO_API_KEY:
        try:
            import urllib.request
            from email.utils import parseaddr
            sender_name, sender_email = parseaddr(APP_EMAIL_FROM or SMTP_USER or 'noreply@citizensense.ph')
            if not sender_email:
                sender_email = 'noreply@citizensense.ph'
            payload = json.dumps({
                'sender': {'name': sender_name or 'CBR CitizenSense', 'email': sender_email},
                'to': [{'email': to}],
                'subject': subject,
                'textContent': body,
            }).encode('utf-8')
            req = urllib.request.Request(
                'https://api.brevo.com/v3/smtp/email',
                data=payload,
                headers={
                    'accept': 'application/json',
                    'api-key': BREVO_API_KEY,
                    'content-type': 'application/json',
                },
                method='POST',
            )
            with urllib.request.urlopen(req, timeout=10) as resp:
                print(f'[BREVO API] Email sent to {to} (status {resp.status})')
                return
        except Exception as e:
            print(f'\n[EMAIL ERROR] Could not send email via Brevo HTTPS API to {to}: {e}')

    if _send_email_smtp(to, subject, body):
        return

    print(f'\n[EMAIL ERROR] No working email transport (BREVO_API_KEY or SMTP_USER/SMTP_PASS) for {to} (subject: {subject}).')

def _send_email_async(to: str, subject: str, body: str):
    """Send email in a background thread so API responses never block on SMTP/API I/O."""
    import threading
    threading.Thread(target=_send_email, args=(to, subject, body), daemon=True).start()

def _issue_otp(db: Session, email: str, purpose: str) -> str:
    """Generate a 6-digit OTP, store its hash, invalidate old ones, return the plain code."""
    old = db.scalars(select(OtpToken).where(
        OtpToken.email == email,
        OtpToken.purpose == purpose,
        OtpToken.used == False,
    )).all()
    for o in old:
        o.used = True

    code = f'{random.SystemRandom().randint(0, 999999):06d}'
    expires_at = datetime.now(timezone.utc) + timedelta(minutes=OTP_TTL_MINUTES)
    db.add(OtpToken(email=email, purpose=purpose, code_hash=_hash_otp(code), expires_at=expires_at))
    db.commit()
    return code

def _verify_otp(db: Session, email: str, purpose: str, code: str) -> bool:
    """Return True if the OTP is valid; mark it used."""
    row = db.scalar(select(OtpToken).where(
        OtpToken.email == email,
        OtpToken.purpose == purpose,
        OtpToken.used == False,
        OtpToken.expires_at > datetime.now(timezone.utc),
    ).order_by(OtpToken.created_at.desc()))
    if not row or not hmac.compare_digest(row.code_hash, _hash_otp(code)):
        return False
    row.used = True
    db.commit()
    return True

# ─── Serialisers ─────────────────────────────────────────────────────────────

def user_json(u):
    return {
        'id': u.id,
        'name': u.name,
        'username': u.username or '',
        'email': u.email,
        'role': u.role,
        'office_id': u.office_id,
        'active': bool(u.active and u.is_active),
        'is_active': bool(u.active and u.is_active),
        'avatar_url': u.avatar_url,
    }

def iso(dt):
    if dt is None:
        return datetime.now(timezone.utc).isoformat()
    if hasattr(dt, 'isoformat'):
        return dt.isoformat()
    return str(dt)

def complaint_json(c: ComplaintRow, db: Session, user_obj=None, mask_citizen: bool = False, users_cache: Optional[dict] = None):
    if mask_citizen:
        u = None
    elif user_obj is not None:
        u = user_obj
    elif users_cache is not None:
        u = users_cache.get(c.citizen_id)
    else:
        u = db.get(User, c.citizen_id)
    co_ids = [int(x) for x in (c.co_office_ids or '').split(',') if x.strip().isdigit()]
    return {
        'id': c.id,
        'title': c.title,
        'description': c.description,
        'category_id': c.category_id or 1,
        'office_id': c.office_id or 1,
        'co_office_ids': co_ids,
        'location_id': c.location_id or 1,
        'location_details': c.location_details or '',
        'purok': c.purok or '',
        'landmark': c.landmark or '',
        'status': c.status or 'submitted',
        'priority': c.priority or 'medium',
        'sentiment': c.sentiment or 'neutral',
        'created_at': iso(c.created_at),
        'citizen_name': 'Anonymous Citizen' if mask_citizen else (u.name if u else 'Citizen'),
        'citizen_email': '' if mask_citizen else (u.email if u else ''),
        'attachment_name': c.attachment_name,
        'attachment_url': f'/api/complaints/{c.id}/attachment' if c.attachment_name else None,
        'rating': c.rating,
        'feedback_comment': c.feedback_comment,
        'feedback_at': iso(c.feedback_at) if c.feedback_at else None,
        'flagged': bool(getattr(c, 'flagged', False)),
        'flag_reason': getattr(c, 'flag_reason', None),
        'needs_review': bool(getattr(c, 'needs_review', False)),
    }

# ─── Request schemas ──────────────────────────────────────────────────────────

class SecurityQuestionIn(BaseModel):
    question: str = Field(min_length=5, max_length=255)
    answer: str = Field(min_length=1, max_length=200)

class RegisterIn(BaseModel):
    name: str = Field(min_length=2, max_length=160)
    username: str = Field(min_length=3, max_length=50, pattern=r'^[a-zA-Z0-9_]+$')
    email: EmailStr
    password: str = Field(min_length=8, max_length=128)
    security_questions: list[SecurityQuestionIn] = Field(min_length=3, max_length=3)
    # office_id intentionally omitted — public registration is citizens-only.

class VerifyEmailIn(BaseModel):
    email: EmailStr
    code: str = Field(min_length=6, max_length=6)

class ResendVerifyIn(BaseModel):
    email: EmailStr

class LoginIn(BaseModel):
    account: Optional[str] = None
    email: Optional[str] = None
    password: str

class ForgotQuestionsIn(BaseModel):
    account: Optional[str] = None
    email: Optional[str] = None

class ForgotPasswordIn(BaseModel):
    account: Optional[str] = None
    email: Optional[str] = None
    question_id: int
    answer: str = Field(min_length=1, max_length=200)
    confirm_answer: str = Field(min_length=1, max_length=200)

class ResetPasswordIn(BaseModel):
    account: Optional[str] = None
    email: Optional[str] = None
    code: str = Field(min_length=6, max_length=6)
    new_password: str = Field(min_length=8, max_length=128)

class VerifyResetCodeIn(BaseModel):
    account: Optional[str] = None
    email: Optional[str] = None
    code: str = Field(min_length=6, max_length=6)

class ComplaintIn(BaseModel):
    title: str = Field(min_length=3, max_length=200)
    description: str = Field(min_length=10, max_length=10000)
    category_id: int = Field(ge=1)
    office_id: int = Field(ge=1)
    location_id: int = Field(ge=1, le=31)
    location_details: str = Field(default='', max_length=250)
    purok: Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=100)]
    landmark: Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=250)]

class ClassifyIn(BaseModel): category_id: Optional[int] = None; description: str = ''; location_id: Optional[int] = Field(default=None, ge=1, le=31)
class StatusIn(BaseModel): status: str; response_message: Optional[str] = None
class ChangePasswordIn(BaseModel): current_password: str; new_password: str = Field(min_length=8, max_length=128)
class MessageIn(BaseModel): message: str = Field(min_length=1, max_length=1000)
class FeedbackIn(BaseModel): rating: int = Field(ge=1, le=5); comment: Optional[str] = Field(default=None, max_length=500)

class CitizenDashboardDay(BaseModel):
    date: date
    pending: int
    in_progress: int

class CitizenDashboardStats(BaseModel):
    total_complaints: int
    pending: int
    in_progress: int
    solved: int
    pending_delta: int
    in_progress_delta: int
    solved_delta: int
    service_level_percent: float
    target: int
    feedback_average: Optional[float]
    feedback_count: int
    daily: list[CitizenDashboardDay]

class CitizenDashboardStatsEnvelope(BaseModel):
    data: CitizenDashboardStats
class SetActiveIn(BaseModel): active: bool

class UserAccessActionIn(BaseModel):
    reason: Optional[str] = Field(default=None, max_length=500)
class ProfileIn(BaseModel): name: str = Field(min_length=2, max_length=160)
class EmailChangeRequestIn(BaseModel): current_password: str; new_email: EmailStr
class EmailChangeConfirmIn(BaseModel): new_email: EmailStr; code: str = Field(min_length=6, max_length=6)

# Admin-only schema for creating staff / admin accounts
class AdminCreateUserIn(BaseModel):
    name: str = Field(min_length=2, max_length=160)
    username: Optional[str] = Field(default=None, max_length=50)
    email: EmailStr
    password: str = Field(min_length=8, max_length=128)
    role: str  # 'staff' or 'admin'
    office_id: Optional[int] = None  # required when role == 'staff'

class AdminUpdateUserIn(BaseModel):
    name: Optional[str] = Field(default=None, min_length=2, max_length=160)
    office_id: Optional[int] = None
    active: Optional[bool] = None
    password: Optional[str] = Field(default=None, min_length=8, max_length=128)

class AnnouncementIn(BaseModel):
    title: str = Field(min_length=3, max_length=200)
    content: str = Field(min_length=5, max_length=2000)
    category: str = Field(default='Announcement', max_length=40)

class AnnouncementUpdateIn(BaseModel):
    title: Optional[str] = Field(default=None, min_length=3, max_length=200)
    content: Optional[str] = Field(default=None, min_length=5, max_length=2000)
    category: Optional[str] = Field(default=None, max_length=40)
    status: Optional[str] = None  # 'approved' | 'rejected' | 'pending'
    is_active: Optional[bool] = None

# ─── Health ───────────────────────────────────────────────────────────────────

@app.get('/')
def home(): return {'message': 'CBR CitizenSense API is running', 'version': '2.1.0-dashboard-fix', 'docs': '/docs'}

@app.get('/health')
@app.get('/api/health')
@app.get('/api/health/db')
def health(db: Session = Depends(get_db)):
    db.execute(select(1))
    c_count = db.scalar(select(func.count(ComplaintRow.id)))
    u_count = db.scalar(select(func.count(User.id)))
    return {
        'database': 'connected',
        'dialect': engine.dialect.name,
        'status': 'ok',
        'complaints_count': c_count,
        'users_count': u_count,
    }

# ─── Auth: Register (citizens only) ──────────────────────────────────────────

def _validate_password_strength(password: str):
    """Enforce strong password: min 8 chars, lowercase, uppercase, digit, special char."""
    if (
        len(password) < 8
        or not re.search(r'[a-z]', password)
        or not re.search(r'[A-Z]', password)
        or not re.search(r'[0-9]', password)
        or not re.search(r'[^a-zA-Z0-9\s]', password)
    ):
        raise HTTPException(
            422,
            detail={
                'code': 'WEAK_PASSWORD',
                'message': 'Password must be at least 8 characters and include a capital letter, a small letter, a number, and a special character.',
                'details': {},
            },
        )

@app.post('/api/auth/register')
def register(data: RegisterIn, db: Session = Depends(get_db)):
    """
    Self-registration is restricted to the 'citizen' role.
    User specifies their full name, unique username, and legitimate email.
    A 6-digit OTP is sent to the supplied email; the account cannot log in
    until it is verified via POST /api/auth/verify-email.
    """
    _validate_password_strength(data.password)
    if len(data.security_questions) != 3:
        raise HTTPException(422, detail={'code': 'INVALID_SECURITY_QUESTIONS', 'message': 'Please select 3 different security questions and provide answers.', 'details': {}})
    distinct_qs = {q.question.strip().lower() for q in data.security_questions}
    if len(distinct_qs) != 3:
        raise HTTPException(422, detail={'code': 'DUPLICATE_SECURITY_QUESTIONS', 'message': 'Please choose 3 different security questions.', 'details': {}})
    if any(not _normalize_answer(q.answer) for q in data.security_questions):
        raise HTTPException(422, detail={'code': 'EMPTY_SECURITY_ANSWER', 'message': 'Please provide an answer for all 3 security questions.', 'details': {}})

    username = data.username.lower().strip()
    email = str(data.email).lower().strip()

    if db.scalar(select(User).where(func.lower(User.username) == username)):
        raise HTTPException(409, detail={'code': 'USERNAME_EXISTS', 'message': 'An account with this username already exists.', 'details': {}})

    if db.scalar(select(User).where(func.lower(User.email) == email)):
        raise HTTPException(409, detail={'code': 'EMAIL_EXISTS', 'message': 'An account with this email already exists.', 'details': {}})

    # Enforce least privilege: self-registration is always 'citizen'.
    user = User(
        name=data.name.strip(),
        username=username,
        email=email,
        password_hash=hash_password(data.password),
        role='citizen',
        office_id=None,
        active=True,
        email_verified=False,
    )
    db.add(user); db.commit(); db.refresh(user)

    for idx, sq in enumerate(data.security_questions, start=1):
        db.add(SecurityQuestion(
            user_id=user.id,
            question=_encrypt_text(sq.question.strip()),
            answer_hash=_hash_answer(sq.answer),
            position=idx,
        ))
    db.commit()

    # Also synchronize to users_tbl so it appears in pgAdmin
    try:
        from sqlalchemy import text
        parts = data.name.strip().split(' ', 1)
        first_name = parts[0]
        last_name = parts[1] if len(parts) > 1 else ''
        db.execute(text("""
            INSERT INTO users_tbl (first_name, last_name, email, passwords, created_at)
            VALUES (:fn, :ln, :em, :pwd, NOW())
            ON CONFLICT (email) DO NOTHING
        """), {'fn': first_name, 'ln': last_name, 'em': email, 'pwd': user.password_hash})
        db.commit()
    except Exception as e:
        db.rollback()
        print(f"Notice: users_tbl sync: {e}")

    code = _issue_otp(db, email, 'verify_email')
    _send_email_async(
        to=email,
        subject='CBR CitizenSense – Verify your email',
        body=(
            f'Hi {data.name.strip()},\n\n'
            f'Thank you for registering on Cabadbaran CitizenSense (@{username}).\n\n'
            f'Your verification code is: {code}\n\n'
            f'This code expires in {OTP_TTL_MINUTES} minutes.\n\n'
            'If you did not create this account, please ignore this email.\n\n'
            '— CBR CitizenSense Team'
        ),
    )
    return ok({'id': user.id, 'username': user.username, 'email': user.email, 'message': 'Registration successful. Check your email for the verification code.'})

# ─── Auth: Verify email ───────────────────────────────────────────────────────

@app.post('/api/auth/verify-email')
def verify_email(data: VerifyEmailIn, db: Session = Depends(get_db)):
    """Mark the account as verified after the citizen enters the OTP."""
    email = str(data.email).lower().strip()
    user = db.scalar(select(User).where(User.email == email))
    if not user:
        raise HTTPException(404, detail={'code': 'NOT_FOUND', 'message': 'No account found with this email.', 'details': {}})
    if user.email_verified:
        return ok({'message': 'Email already verified. You can log in.'})
    if not _verify_otp(db, email, 'verify_email', data.code.strip()):
        raise HTTPException(400, detail={'code': 'INVALID_CODE', 'message': 'The code is incorrect or has expired.', 'details': {}})
    user.email_verified = True
    db.commit()
    return ok({'message': 'Email verified. You can now log in.'})

# ─── Auth: Resend verification code ──────────────────────────────────────────

@app.post('/api/auth/resend-verification')
def resend_verification(data: ResendVerifyIn, db: Session = Depends(get_db)):
    email = str(data.email).lower().strip()
    user = db.scalar(select(User).where(User.email == email))
    if user and not user.email_verified:
        code = _issue_otp(db, email, 'verify_email')
        _send_email_async(
            to=email,
            subject='CBR CitizenSense – Verify your email (resent)',
            body=(
                f'Hi {user.name},\n\n'
                f'Your new verification code is: {code}\n\n'
                f'This code expires in {OTP_TTL_MINUTES} minutes.\n'
            ),
        )
    # Always return 200 to prevent email enumeration
    return ok({'message': 'If that email is registered and unverified, a new code has been sent.'})

# ─── Auth: Login ──────────────────────────────────────────────────────────────

@app.post('/api/auth/login')
def login(data: LoginIn, request: Request, db: Session = Depends(get_db)):
    now = datetime.now(timezone.utc)
    ip = _client_ip(request)
    ident = str(data.account or data.email or '').lower().strip()

    # 1. IP block check: 10+ failed attempts in 10 minutes across any account
    ip_cutoff = now - timedelta(minutes=IP_BLOCK_WINDOW_MINUTES)
    ip_failures = db.scalar(
        select(func.count(LoginAttempt.id)).where(
            LoginAttempt.ip_address == ip,
            LoginAttempt.success == False,
            LoginAttempt.created_at >= ip_cutoff,
        )
    ) or 0
    if ip_failures >= IP_BLOCK_THRESHOLD:
        raise HTTPException(429, detail={
            'code': 'IP_BLOCKED',
            'message': 'Too many failed login attempts from this IP address. Access is temporarily blocked for 10 minutes.',
            'details': {},
        })

    user = db.scalar(select(User).where(
        (func.lower(User.email) == ident) | (func.lower(User.username) == ident)
    ))

    # 2. Account lockout check
    if user and user.locked_until is not None:
        locked_until = _as_utc(user.locked_until)
        if locked_until and locked_until > now:
            remaining = max(1, int((locked_until - now).total_seconds()) + 1)
            raise HTTPException(429, detail={
                'code': 'ACCOUNT_LOCKED',
                'message': f'Account locked due to too many failed login attempts. Please wait {remaining} seconds before trying again.',
                'details': {'retry_after': remaining},
            })

    # 3. Verify credentials
    if not user or not verify_password(data.password, user.password_hash):
        db.add(LoginAttempt(ip_address=ip, account=ident, success=False, created_at=now))
        if user:
            user.failed_login_attempts = (user.failed_login_attempts or 0) + 1
            cnt = user.failed_login_attempts
            lock_secs = 0
            if cnt >= 9 and cnt % 3 == 0:
                lock_secs = 60
            elif cnt == 6:
                lock_secs = 30
            elif cnt == 3:
                lock_secs = 15
            if lock_secs > 0:
                user.locked_until = now + timedelta(seconds=lock_secs)
                db.commit()
                raise HTTPException(429, detail={
                    'code': 'ACCOUNT_LOCKED',
                    'message': f'Too many failed login attempts. Locked out for {lock_secs} seconds.',
                    'details': {'retry_after': lock_secs},
                })
        db.commit()
        raise HTTPException(401, detail={'code': 'INVALID_CREDENTIALS', 'message': 'Username/email or password is incorrect.', 'details': {}})

    if not user.active or not user.is_active:
        raise HTTPException(403, detail={'code': 'ACCOUNT_REVOKED', 'message': 'Your account access has been revoked by an administrator.', 'details': {}})

    if not user.email_verified:
        raise HTTPException(403, detail={'code': 'EMAIL_NOT_VERIFIED', 'message': 'Please verify your email before logging in. Check your inbox for the verification code.', 'details': {}})

    # Reset lockout counters & record active session timestamp
    user.failed_login_attempts = 0
    user.locked_until = None
    user.last_active_at = now
    db.add(LoginAttempt(ip_address=ip, account=ident, success=True, created_at=now))
    db.commit()
    _log_activity(db, user, 'login', f'{user.name} ({user.role}) logged in.', 'user', user.id)
    return ok({'user': user_json(user), 'token': make_token(user)})

# ─── Auth: Forgot password ───────────────────────────────────────────────────

def _mask_email(email: str) -> str:
    parts = email.split('@')
    if len(parts) == 2:
        n, d = parts[0], parts[1]
        masked_name = (n[0] + '***' + n[-1]) if len(n) > 2 else (n[0] + '***')
        return f'{masked_name}@{d}'
    return ''

@app.post('/api/auth/forgot-password/questions')
def forgot_password_questions(data: ForgotQuestionsIn, db: Session = Depends(get_db)):
    """Return the user's 3 registered security questions so they can pick 1 to answer twice."""
    ident = str(data.account or data.email or '').lower().strip()
    user = db.scalar(select(User).where(
        (func.lower(User.email) == ident) | (func.lower(User.username) == ident)
    ))
    if not user or not user.active:
        raise HTTPException(404, detail={'code': 'ACCOUNT_NOT_FOUND', 'message': 'No active account found with that username or email.', 'details': {}})
    qs = list(db.scalars(
        select(SecurityQuestion)
        .where(SecurityQuestion.user_id == user.id)
        .order_by(SecurityQuestion.position.asc(), SecurityQuestion.id.asc())
    ))
    if not qs:
        raise HTTPException(400, detail={'code': 'NO_SECURITY_QUESTIONS', 'message': 'This account has no security questions configured.', 'details': {}})
    return ok({
        'email': _mask_email(user.email),
        'questions': [{'id': q.id, 'question': _decrypt_text(q.question)} for q in qs],
    })

@app.post('/api/auth/forgot-password')
def forgot_password(data: ForgotPasswordIn, db: Session = Depends(get_db)):
    """Verify the selected security question (answered twice), then send an OTP to the registered email."""
    ident = str(data.account or data.email or '').lower().strip()
    user = db.scalar(select(User).where(
        (func.lower(User.email) == ident) | (func.lower(User.username) == ident)
    ))
    if not user or not user.active:
        raise HTTPException(404, detail={'code': 'ACCOUNT_NOT_FOUND', 'message': 'No active account found with that username or email.', 'details': {}})

    if _normalize_answer(data.answer) != _normalize_answer(data.confirm_answer):
        raise HTTPException(400, detail={'code': 'ANSWER_MISMATCH', 'message': 'Your two answers do not match. Please type the exact same answer twice.', 'details': {}})

    q = db.scalar(select(SecurityQuestion).where(
        SecurityQuestion.id == data.question_id,
        SecurityQuestion.user_id == user.id,
    ))
    if not q or not _verify_answer(data.answer, q.answer_hash):
        raise HTTPException(401, detail={'code': 'INVALID_SECURITY_ANSWER', 'message': 'Security question answer is incorrect.', 'details': {}})

    code = _issue_otp(db, user.email, 'reset_password')
    _send_email_async(
        to=user.email,
        subject='CBR CitizenSense – Account Recovery Code',
        body=(
            f'Hi {user.name},\n\n'
            f'You verified your security question for your CitizenSense account (@{user.username or user.name}).\n\n'
            f'Your recovery code is: {code}\n\n'
            f'This code expires in {OTP_TTL_MINUTES} minutes.\n\n'
            'If you did not request this, please ignore this email and your password will remain unchanged.\n\n'
            '— CBR CitizenSense Team'
        ),
    )
    return ok({'message': 'Security answer verified. A recovery code has been sent to your registered email.', 'email': _mask_email(user.email)})

@app.post('/api/auth/resend-reset-code')
def resend_reset_code(data: ForgotQuestionsIn, db: Session = Depends(get_db)):
    """Resend a password-reset OTP to the user's registered email without leaving the reset screen."""
    ident = str(data.account or data.email or '').lower().strip()
    user = db.scalar(select(User).where(
        (func.lower(User.email) == ident) | (func.lower(User.username) == ident)
    ))
    if not user or not user.active:
        raise HTTPException(404, detail={'code': 'ACCOUNT_NOT_FOUND', 'message': 'No active account found with that username or email.', 'details': {}})

    code = _issue_otp(db, user.email, 'reset_password')
    _send_email_async(
        to=user.email,
        subject='CBR CitizenSense – New Account Recovery Code',
        body=(
            f'Hi {user.name},\n\n'
            f'Here is your new recovery code for your CitizenSense account (@{user.username or user.name}):\n\n'
            f'Your recovery code is: {code}\n\n'
            f'This code expires in {OTP_TTL_MINUTES} minutes.\n\n'
            '— CBR CitizenSense Team'
        ),
    )
    return ok({'message': 'A new recovery code has been sent to your registered email.', 'email': _mask_email(user.email)})

# ─── Auth: Verify reset code (before typing new password) ────────────────────

@app.post('/api/auth/verify-reset-code')
def verify_reset_code(data: VerifyResetCodeIn, db: Session = Depends(get_db)):
    ident = str(data.account or data.email or '').lower().strip()
    user = db.scalar(select(User).where(
        (func.lower(User.email) == ident) | (func.lower(User.username) == ident)
    ))
    if not user or not user.active:
        raise HTTPException(400, detail={'code': 'INVALID_CODE', 'message': 'The code is incorrect or has expired.', 'details': {}})
    now = datetime.now(timezone.utc)
    tok = db.scalar(
        select(OtpToken)
        .where(OtpToken.email == user.email, OtpToken.purpose == 'reset_password', OtpToken.used == False)
        .order_by(OtpToken.created_at.desc())
    )
    if not tok:
        raise HTTPException(400, detail={'code': 'INVALID_CODE', 'message': 'The code is incorrect or has expired.', 'details': {}})
    exp = tok.expires_at
    if exp.tzinfo is None:
        exp = exp.replace(tzinfo=timezone.utc)
    if exp < now or not hmac.compare_digest(tok.code_hash, _hash_otp(data.code.strip())):
        raise HTTPException(400, detail={'code': 'INVALID_CODE', 'message': 'The code is incorrect or has expired.', 'details': {}})
    return ok({'valid': True, 'message': 'Code verified. You can now enter your new password.'})

# ─── Auth: Reset password ─────────────────────────────────────────────────────

@app.post('/api/auth/reset-password')
def reset_password(data: ResetPasswordIn, db: Session = Depends(get_db)):
    _validate_password_strength(data.new_password)
    ident = str(data.account or data.email or '').lower().strip()
    user = db.scalar(select(User).where(
        (func.lower(User.email) == ident) | (func.lower(User.username) == ident)
    ))
    if not user or not user.active:
        raise HTTPException(400, detail={'code': 'INVALID_CODE', 'message': 'The code is incorrect or has expired.', 'details': {}})
    if not _verify_otp(db, user.email, 'reset_password', data.code.strip()):
        raise HTTPException(400, detail={'code': 'INVALID_CODE', 'message': 'The code is incorrect or has expired.', 'details': {}})
    user.password_hash = hash_password(data.new_password)
    db.commit()
    return ok({'message': 'Password reset successfully. You can now log in.'})

# ─── Auth: Change password (authenticated) ────────────────────────────────────

@app.post('/api/auth/change-password')
def change_password(data: ChangePasswordIn, user: User = Depends(current_user), db: Session = Depends(get_db)):
    _validate_password_strength(data.new_password)
    if not verify_password(data.current_password, user.password_hash):
        raise HTTPException(400, detail={'code': 'PASSWORD_MISMATCH', 'message': 'Current password is incorrect.', 'details': {}})
    user.password_hash = hash_password(data.new_password); db.commit()
    _log_activity(db, user, 'change_password', f'{user.name} ({user.role}) changed their password.', 'user', user.id)
    return ok({'message': 'Password updated.'})

@app.get('/api/auth/me')
def get_me(user: User = Depends(current_user)):
    return ok({'user': user_json(user)})

@app.patch('/api/auth/profile')
def update_profile(data: ProfileIn, user: User = Depends(current_user), db: Session = Depends(get_db)):
    user.name = data.name.strip()
    db.commit()
    _log_activity(db, user, 'update_profile', f'{user.name} ({user.role}) updated their display name.', 'user', user.id)
    return ok({'user': user_json(user)})

@app.post('/api/auth/avatar')
async def upload_avatar(request: Request, user: User = Depends(current_user), db: Session = Depends(get_db)):
    form = await request.form()
    file_field = form.get('avatar')
    if not file_field or not hasattr(file_field, 'filename') or not file_field.filename:
        raise HTTPException(422, detail={'code': 'VALIDATION_ERROR', 'message': 'Please select an image file.'})
    ext = os.path.splitext(file_field.filename)[1].lower()
    if ext not in ('.jpg', '.jpeg', '.png', '.webp'):
        raise HTTPException(422, detail={'code': 'VALIDATION_ERROR', 'message': 'Only JPG, PNG, or WEBP images are allowed.'})
    content = await file_field.read()
    if len(content) > 3 * 1024 * 1024:
        raise HTTPException(422, detail={'code': 'VALIDATION_ERROR', 'message': 'Image must be under 3MB.'})
    avatar_dir = os.path.join(UPLOAD_DIR, 'avatars')
    os.makedirs(avatar_dir, exist_ok=True)
    fname = f'user_{user.id}_{int(time.time())}{ext}'
    with open(os.path.join(avatar_dir, fname), 'wb') as f:
        f.write(content)
    user.avatar_url = f'/api/auth/avatar/{user.id}?v={int(time.time())}'
    db.commit()
    _log_activity(db, user, 'update_avatar', f'{user.name} ({user.role}) updated their profile photo/logo.', 'user', user.id)
    return ok({'user': user_json(user)})

@app.get('/api/auth/avatar/{user_id}')
def get_avatar(user_id: int, db: Session = Depends(get_db)):
    avatar_dir = os.path.join(UPLOAD_DIR, 'avatars')
    if not os.path.exists(avatar_dir):
        raise HTTPException(404, detail={'code': 'NOT_FOUND', 'message': 'Avatar not found.'})
    matches = sorted([f for f in os.listdir(avatar_dir) if f.startswith(f'user_{user_id}_')], reverse=True)
    if not matches:
        raise HTTPException(404, detail={'code': 'NOT_FOUND', 'message': 'Avatar not found.'})
    path = os.path.join(avatar_dir, matches[0])
    mime, _ = mimetypes.guess_type(path)
    return FileResponse(
        path,
        media_type=mime or 'image/png',
        headers={'Cache-Control': 'no-store, max-age=0'},
    )

@app.post('/api/auth/email-change/request')
def request_email_change(data: EmailChangeRequestIn, user: User = Depends(current_user), db: Session = Depends(get_db)):
    if not verify_password(data.current_password, user.password_hash):
        raise HTTPException(400, detail={'code': 'PASSWORD_MISMATCH', 'message': 'Current password is incorrect.'})
    new_email = str(data.new_email).lower().strip()
    if new_email == user.email.lower():
        raise HTTPException(422, detail={'code': 'VALIDATION_ERROR', 'message': 'New email is the same as your current email.'})
    if db.scalar(select(User).where(User.email == new_email)):
        raise HTTPException(409, detail={'code': 'EMAIL_EXISTS', 'message': 'This email is already in use by another account.'})
    code = _issue_otp(db, new_email, 'change_email')
    _send_email_async(
        to=new_email,
        subject='CBR CitizenSense – Confirm your new email address',
        body=(
            f'Hi {user.name},\n\n'
            f'You requested to change your CitizenSense email address to {new_email}.\n\n'
            f'Your verification code is: {code}\n\n'
            f'This code expires in {OTP_TTL_MINUTES} minutes.\n'
        ),
    )
    return ok({'message': f'Verification code sent to {new_email}.'})

@app.post('/api/auth/email-change/confirm')
def confirm_email_change(data: EmailChangeConfirmIn, user: User = Depends(current_user), db: Session = Depends(get_db)):
    new_email = str(data.new_email).lower().strip()
    if db.scalar(select(User).where(User.email == new_email, User.id != user.id)):
        raise HTTPException(409, detail={'code': 'EMAIL_EXISTS', 'message': 'This email is already in use.'})
    if not _verify_otp(db, new_email, 'change_email', data.code.strip()):
        raise HTTPException(400, detail={'code': 'INVALID_CODE', 'message': 'The verification code is incorrect or has expired.'})
    old_email = user.email
    user.email = new_email
    db.commit()
    _log_activity(db, user, 'change_email', f'{user.name} ({user.role}) changed email from {old_email} to {new_email}.', 'user', user.id)
    return ok({'user': user_json(user), 'message': 'Email address updated successfully.'})

# ─── NLP Text Classifier ──────────────────────────────────────────────────────

# Category keyword dictionary (English + Filipino/Bisaya) for text-based classification.
# Each category maps to: (category_id, default_office_id, [keywords])
_NLP_CATEGORIES = {
    'Roads & Infrastructure': (1, 1, [
        # Cebuano
        'dalan', 'kalsada', 'guba nga dalan', 'lubak', 'libaong', 'lungag', 'liki',
        'tulay', 'taytayan', 'nahugno', 'natumpag', 'semento', 'aspalto', 'ali sa dalan',
        'giuba nga building', 'giuba ga building', 'giuba', 'building', 'edipisyo', 'giniba',
        'demolisyon', 'demolition', 'konstruksyon', 'bungkag', 'naguba nga edipisyo', 'pagguba',
        # Tagalog
        'kalsada', 'daan', 'lubak', 'butas sa daan', 'bitak', 'sira ang kalsada', 'tulay',
        'gumuho', 'semento', 'aspalto', 'poste', 'manhole', 'nakaharang', 'ginibang building',
        # English
        'road', 'pothole', 'damaged road', 'broken street', 'cracked pavement', 'bridge',
        'asphalt', 'concrete', 'collapsed', 'repair road', 'sidewalk', 'manhole cover',
        'excavation', 'infrastructure', 'street light pole', 'demolished building', 'building demolition'
    ]),
    'Streetlights & Electricity': (2, 1, [
        # Cebuano
        'suga sa dalan', 'walay suga', 'ngitngit', 'kuryente', 'brownout', 'blackout',
        'poste sa kuryente', 'natumba nga poste', 'alambre', 'putol nga wire', 'nagbitay nga kable',
        # Tagalog
        'ilaw sa kalsada', 'walang ilaw', 'madilim', 'kuryente', 'brownout', 'blackout',
        'poste ng kuryente', 'natumbang poste', 'nakabiting wire', 'putol na kawad',
        # English
        'streetlight', 'dark street', 'no street light', 'power outage', 'blackout',
        'brownout', 'electric post', 'fallen pole', 'exposed wire', 'dangling wire', 'transformer'
    ]),
    'Drainage & Flooding': (3, 5, [
        # Cebuano
        'baha', 'lunop', 'niawas ang kanal', 'barado nga kanal', 'clogged drainage',
        'tubig baha', 'sapa', 'suba', 'landslide', 'dahili sa yuta', 'evacuation', 'miawas ang sapa',
        # Tagalog
        'baha', 'umaapaw ang kanal', 'baradong drainage', 'baradong kanal', 'bumaha',
        'tubig baha', 'ilog', 'sapa', 'landslide', 'pagguho ng lupa', 'paglikas',
        # English
        'flood', 'flooding', 'flash flood', 'clogged drainage', 'blocked canal',
        'overflowing drain', 'storm drain', 'stagnant water', 'waterlogging', 'creek overflow', 'landslide'
    ]),
    'Garbage & Sanitation': (4, 3, [
        # Cebuano
        'basura', 'hugaw', 'baho', 'wala gihakot nga basura', 'tambak nga basura',
        'dumpsite', 'paglabay ug basura', 'piggery nga baho', 'hugaw sa baboy', 'baho sa manokan',
        'laina sa hangin', 'lainas hangin', 'laina ug hangin', 'abog', 'hugaw nga hangin',
        'abog kaayo', 'polusyon', 'aso', 'baho nga aso', 'hangin nga baho', 'pwerte ka abog',
        # Tagalog
        'basura', 'marumi', 'mabaho', 'hindi kinokolekta ang basura', 'tambak na basura',
        'tapon ng basura', 'amoy piggery', 'amoy babuyan', 'amoy manukan', 'dumpsite', 'kalat',
        'maruming hangin', 'mabahong hangin', 'polusyon sa hangin', 'alikabok', 'maalikabok',
        # English
        'garbage', 'trash', 'waste', 'uncollected garbage', 'garbage pile', 'dumpsite',
        'foul odor', 'stinking', 'piggery smell', 'poultry smell', 'illegal dumping', 'litter',
        'air pollution', 'foul air', 'dust pollution', 'heavy dust', 'smoke', 'toxic air', 'bad air quality'
    ]),
    'Health Concerns': (5, 2, [
        # Cebuano
        'sakit', 'hilanat', 'dengue', 'health center', 'tambalanan', 'tambal', 'doktor',
        'nars', 'bakuna', 'iro nga laag', 'napaakan ug iro', 'kagat sa iro', 'rabies',
        'kalibanga', 'pan-os nga pagkaon', 'hilo sa pagkaon',
        # Tagalog
        'sakit', 'lagnat', 'dengue', 'health center', 'ospital', 'gamot', 'doktor',
        'nars', 'bakuna', 'asong gala', 'nakagat ng aso', 'kagat ng aso', 'rabies',
        'pagtatae', 'food poisoning', 'sirang pagkain',
        # English
        'health', 'hospital', 'clinic', 'health center', 'medicine', 'dengue', 'fever',
        'disease', 'illness', 'rabies', 'dog bite', 'stray dog', 'food poisoning', 'contamination'
    ]),
    'Peace, Order & Public Safety': (6, 6, [
        # Cebuano
        'kawat', 'kawatan', 'tulis', 'holdap', 'away', 'kagubot', 'sinumbagay', 'dunggab',
        'pusil', 'buto sa pusil', 'droga', 'shabu', 'hubog nga nanggubot', 'estambay', 'hulga',
        # Tagalog
        'magnanakaw', 'holdap', 'nakawan', 'away', 'kaguluhan', 'suntukan', 'saksakan',
        'baril', 'putok ng baril', 'droga', 'shabu', 'lasing na nagwawala', 'estambay', 'banta',
        # English
        'theft', 'robbery', 'burglar', 'fight', 'violence', 'stabbing', 'gunshot',
        'shooting', 'illegal drugs', 'public intoxication', 'drunkard disturbance', 'threat'
    ]),
    'Traffic & Transport': (7, 6, [
        # Cebuano
        'trapiko', 'huot ang kalsada', 'aksidente sa motor', 'nabanggaan', 'disgrasya',
        'illegal parking', 'nagbabag sa dalan', 'tricycle nga paspas', 'counterflow',
        # Tagalog
        'trapik', 'traffic', 'aksidente sa motor', 'nabangga', 'disgrasya', 'illegal parking',
        'nakaharang sa daan', 'pasaway na driver', 'counterflow',
        # English
        'traffic', 'traffic congestion', 'vehicle accident', 'motorcycle crash', 'collision',
        'illegal parking', 'road obstruction', 'reckless driving'
    ]),
    'Social Welfare & Assistance': (8, 4, [
        # Cebuano
        'ayuda', 'tabang pinansyal', 'kabus', 'senior citizen', 'tiguwang', 'pwd',
        'bakol', 'solo parent', 'bata nga giabuso', 'giabandonar nga bata', '4ps', 'tabang sa lubong',
        # Tagalog
        'ayuda', 'tulong pinansyal', 'mahirap', 'senior citizen', 'matanda', 'pwd',
        'may kapansanan', 'solo parent', 'batang inabuso', '4ps', 'tulong sa libing',
        # English
        'financial assistance', 'ayuda', 'senior citizen', 'pwd', 'disability',
        'solo parent', 'child abuse', 'burial assistance', 'indigent assistance', 'social welfare'
    ]),
    'Noise & Public Nuisance': (9, 6, [
        # Cebuano
        'saba', 'pwerteng sabaha', 'videoke nga saba', 'karaoke sa gabii', 'saba sa silingan',
        'usig sa iro', 'disco sa karsada', 'kusog kaayong speaker',
        # Tagalog
        'ingay', 'sobrang ingay', 'videoke sa hatinggabi', 'karaoke na maingay', 'ingay ng kapitbahay',
        'tahol ng aso', 'napakalakas na speaker', 'videoke',
        # English
        'noise complaint', 'loud music', 'karaoke late at night', 'videoke disturbance',
        'barking dog', 'loud speaker', 'public nuisance'
    ]),
    'Other Concerns': (10, 7, [
        # Cebuano
        'mayor', 'reklamo sa barangay', 'opisyal', 'kapitan', 'pangutana', 'sugyot',
        # Tagalog
        'tanggapan ng mayor', 'reklamo sa barangay', 'kapitan', 'opisyal', 'suhestiyon',
        # English
        'mayor office', 'barangay official', 'general inquiry', 'city hall feedback', 'other concern'
    ]),
}

# Priority keywords with scoring
_PRIORITY_RULES = [
    ('critical', 10, [
        'life-threatening', 'trapped', 'collapsed', 'severe injury', 'fire spreading',
        'patay', 'dead', 'dying', 'emergency', 'rescue', 'nag-collapse',
    ]),
    ('high', 6, [
        'flood', 'baha', 'exposed wire', 'no electricity', 'accident', 'aksidente',
        'injury', 'dangerous', 'overflow', 'dengue', 'outbreak', 'shooting',
        'robbery', 'kawatan', 'fire', 'sunog', 'drug', 'stabbing',
    ]),
    ('medium', 3, [
        'broken', 'damaged', 'not working', 'garbage', 'noise', 'leak',
        'pothole', 'butas', 'clogged', 'stink', 'baho', 'dark', 'unsafe',
        'reckless', 'uncollected', 'stagnant',
    ]),
]

_OFFICE_NAMES = dict(OFFICE_SEEDS)
_BARANGAY_NAMES = dict(BARANGAY_SEEDS)

def _nlp_classify(description: str, category_id: Optional[int] = None,
                  location_provided: bool = False):
    """
    Hybrid TF-IDF + Multinomial Naive Bayes + Word-Boundary NLP classifier.
    """
    return ml_classifier.classify(description, category_id, location_provided)


@app.post('/api/complaints/classify')
def classify(data: ClassifyIn, user: User = Depends(current_user)):
    result = _nlp_classify(data.description, data.category_id, data.location_id is not None)
    return ok(result)

# ─── Complaints ───────────────────────────────────────────────────────────────

_MAX_RAW_UPLOAD_BYTES = 10 * 1024 * 1024  # 10 MB raw limit before compression
_MAX_DB_ATTACHMENT_BYTES = 2 * 1024 * 1024  # 2 MB stored limit (Neon free-plan friendly)
_ALLOWED_IMAGE_EXTS = {'.jpg', '.jpeg', '.png', '.webp', '.gif'}


def _process_uploaded_attachment(raw_bytes: bytes, filename: str) -> tuple[bytes, str, str]:
    """
    Validate and compress/resize uploaded complaint attachments before storing in PostgreSQL BYTEA.
    Returns (processed_bytes, content_type, safe_filename).
    """
    if not raw_bytes:
        raise HTTPException(422, detail={'code': 'VALIDATION_ERROR', 'message': 'Uploaded file is empty.'})
    if len(raw_bytes) > _MAX_RAW_UPLOAD_BYTES:
        raise HTTPException(422, detail={'code': 'VALIDATION_ERROR', 'message': 'Uploaded file is too large (max 10 MB).'})

    clean_name = os.path.basename(filename or 'attachment')
    ext = os.path.splitext(clean_name)[1].lower()
    if ext == '.pdf':
        if not raw_bytes.startswith(b'%PDF'):
            raise HTTPException(422, detail={'code': 'VALIDATION_ERROR', 'message': 'Invalid PDF file.'})
        if len(raw_bytes) > _MAX_DB_ATTACHMENT_BYTES:
            raise HTTPException(422, detail={'code': 'VALIDATION_ERROR', 'message': 'PDF exceeds 2 MB limit.'})
        return raw_bytes, 'application/pdf', clean_name

    if ext not in _ALLOWED_IMAGE_EXTS:
        raise HTTPException(422, detail={'code': 'VALIDATION_ERROR', 'message': 'Only JPG, PNG, WebP, GIF, or PDF attachments are allowed.'})

    try:
        from PIL import Image, ImageOps
        with Image.open(io.BytesIO(raw_bytes)) as img:
            img.verify()
        with Image.open(io.BytesIO(raw_bytes)) as img:
            img = ImageOps.exif_transpose(img)
            if img.mode not in ('RGB', 'L'):
                img = img.convert('RGB')
            elif img.mode == 'L':
                img = img.convert('RGB')
            img.thumbnail((1280, 1280))
            out_bytes = b''
            for quality in (82, 72, 60):
                buf = io.BytesIO()
                img.save(buf, format='JPEG', quality=quality, optimize=True)
                out_bytes = buf.getvalue()
                if len(out_bytes) <= _MAX_DB_ATTACHMENT_BYTES:
                    break
            if len(out_bytes) > _MAX_DB_ATTACHMENT_BYTES:
                raise HTTPException(422, detail={'code': 'VALIDATION_ERROR', 'message': 'Compressed image still exceeds 2 MB limit.'})
            stem = os.path.splitext(clean_name)[0] or 'image'
            return out_bytes, 'image/jpeg', f'{stem}.jpg'
    except HTTPException:
        raise
    except ImportError:
        if len(raw_bytes) > _MAX_DB_ATTACHMENT_BYTES:
            raise HTTPException(422, detail={'code': 'VALIDATION_ERROR', 'message': 'Image exceeds 2 MB limit.'})
        mime, _ = mimetypes.guess_type(clean_name)
        return raw_bytes, mime or 'image/jpeg', clean_name
    except Exception:
        raise HTTPException(422, detail={'code': 'VALIDATION_ERROR', 'message': 'Invalid or corrupted image file.'})


@app.post('/api/complaints')
async def create_complaint(request: Request, user: User = Depends(current_user), db: Session = Depends(get_db)):
    require_role(user, 'citizen')
    content_type = request.headers.get('content-type', '').lower()
    attachment_filename = None
    att_payload: Optional[tuple[bytes, str, str]] = None
    file_field = None

    if 'multipart/form-data' in content_type:
        form = await request.form()
        body = dict(form)
        body.setdefault('category_id', 1)
        body.setdefault('office_id', 1)
        body['location_details'] = str(form.get('location_details', '')).strip()[:250]
        file_field = form.get('attachment')
    else:
        try:
            body = await request.json()
        except ValueError:
            fail(400, 'BAD_REQUEST', 'Invalid JSON or multipart body.')

    try:
        data = ComplaintIn.model_validate(body)
    except ValidationError as exc:
        details = {'.'.join(map(str, error['loc'])): error['msg'] for error in exc.errors()}
        fail(422, 'VALIDATION_ERROR', 'Check the required complaint fields, including barangay, purok, and landmark.', details)

    title = data.title.strip()
    description = data.description.strip()
    category_id = data.category_id
    office_id = data.office_id
    location_id = data.location_id

    field_errors = {}
    if len(title) < 3:
        field_errors['title'] = 'Use at least 3 characters for the title.'
    if len(description) < 10:
        field_errors['description'] = 'Describe what happened in at least 10 characters.'
    if field_errors:
        fail(422, 'VALIDATION_ERROR', 'Check the required complaint fields.', field_errors)

    if file_field and hasattr(file_field, 'filename') and file_field.filename:
        raw_name = os.path.basename(file_field.filename)
        content = await file_field.read()
        try:
            att_bytes, att_mime, processed_name = _process_uploaded_attachment(content, raw_name)
        except HTTPException as exc:
            message = exc.detail['message']
            fail(exc.status_code, exc.detail['code'], message, {'attachment': message})
        safe_name = f"{int(time.time())}_{secrets.token_hex(4)}_{processed_name}"
        attachment_filename = safe_name
        att_payload = (att_bytes, att_mime, safe_name)

    nlp = _nlp_classify(description, category_id, location_provided=location_id is not None)
    triage_status = nlp.get('triage_status', nlp.get('status', 'ROUTED'))
    if triage_status == 'REJECTED':
        raise HTTPException(422, detail={
            'code': 'TRIAGE_REJECTED',
            'message': nlp.get('user_feedback_message') or 'Please describe a real city issue before submitting.',
            'details': {'triage_status': triage_status},
        })
    is_flagged = bool(nlp.get('flagged', False))
    needs_review = triage_status == 'NEEDS_REVIEW' or (bool(nlp.get('needs_review', False)) and not is_flagged)
    all_oids = [] if (is_flagged or needs_review) else list(nlp.get('assigned_offices') or [office_id])
    # The citizen may change the suggested primary office in the form. Honor
    # that choice while preserving any additional offices detected by triage.
    if not is_flagged and not needs_review and office_id in _OFFICE_NAMES and office_id not in all_oids:
        all_oids.insert(0, office_id)
    primary_oid = None if (is_flagged or needs_review) else (all_oids[0] if all_oids else office_id)
    co_ids_str = ",".join(str(o) for o in all_oids if o != primary_oid)
    risk_map = {'low': 1, 'medium': 2, 'high': 3, 'critical': 4}
    r_id = risk_map.get(nlp.get('priority', 'medium'), 2)
    initial_status = 'flagged' if is_flagged else ('needs_review' if needs_review else 'submitted')
    c = ComplaintRow(
        citizen_id=user.id,
        title=title,
        description=description,
        category_id=category_id,
        office_id=primary_oid,
        co_office_ids=co_ids_str,
        location_id=location_id,
        location_details=data.location_details.strip(),
        purok=data.purok,
        landmark=data.landmark,
        status=initial_status,
        status_id=1,
        risk_level_id=r_id,
        priority=nlp['priority'],
        sentiment=nlp['sentiment'],
        confidence=nlp['confidence'],
        attachment_name=attachment_filename,
        flagged=is_flagged,
        flag_reason=nlp.get('flag_reason') or None,
        needs_review=needs_review,
    )
    db.add(c); db.commit(); db.refresh(c)
    if att_payload is not None:
        att_bytes, att_mime, att_name = att_payload
        db.add(ComplaintAttachment(
            complaint_id=c.id,
            filename=att_name,
            content_type=att_mime,
            data=att_bytes,
            size_bytes=len(att_bytes),
        ))
        db.commit()
    if not is_flagged and not needs_review:
        sync_complaint_offices(db, ComplaintOffice, c.id, all_oids or [primary_oid], initial_status='pending')
        _notify_new_complaint(db, c, user)
    _log_activity(db, user, 'submit_complaint', f'{user.name} submitted complaint #{c.id}: "{c.title[:60]}" ({initial_status}).', 'complaint', c.id)
    return ok(complaint_json(c, db))

@app.get('/api/complaints/{complaint_id}/attachment')
def get_complaint_attachment(
    complaint_id: int,
    token: Optional[str] = None,
    authorization: Optional[str] = Header(default=None),
    db: Session = Depends(get_db)
):
    raw_token = None
    if authorization and authorization.startswith('Bearer '):
        raw_token = authorization[7:].strip()
    elif token:
        raw_token = token.strip()

    if not raw_token:
        raise HTTPException(401, detail={'code': 'UNAUTHORIZED', 'message': 'Authentication required to view attachment.'})

    try:
        payload = decode_token(raw_token)
        user = db.get(User, int(payload['sub']))
        if not user or not user.active:
            raise ValueError()
    except Exception:
        raise HTTPException(401, detail={'code': 'UNAUTHORIZED', 'message': 'Invalid or expired session.'})

    c = db.get(ComplaintRow, complaint_id)
    if not c or not c.attachment_name:
        raise HTTPException(404, detail={'code': 'NOT_FOUND', 'message': 'Attachment not found.'})

    # Permission check: Citizen owner, Admin, or Staff of the assigned/co-office
    co_ids = [int(x) for x in (c.co_office_ids or '').split(',') if x.strip().isdigit()]
    assigned_ids = {a['office_id'] for a in get_assigned_offices(db, ComplaintOffice, c.id)}
    if c.office_id:
        assigned_ids.add(c.office_id)
    assigned_ids.update(co_ids)
    if user.role == 'citizen' and c.citizen_id != user.id:
        raise HTTPException(403, detail={'code': 'FORBIDDEN', 'message': 'Not your complaint.'})
    if user.role == 'staff' and (not user.office_id or user.office_id not in assigned_ids):
        raise HTTPException(403, detail={'code': 'FORBIDDEN', 'message': 'Not assigned to your office.'})

    # Serve from PostgreSQL BYTEA storage first (persistent across Render restarts)
    att = db.scalar(select(ComplaintAttachment).where(ComplaintAttachment.complaint_id == c.id))
    if att is not None:
        return Response(
            content=att.data,
            media_type=att.content_type or 'application/octet-stream',
            headers={
                'Content-Disposition': f'inline; filename="{att.filename}"',
                'Cache-Control': 'private, max-age=86400',
            },
        )

    # Fallback: serve legacy file from disk if it still exists
    file_path = os.path.join(UPLOAD_DIR, c.attachment_name)
    if not os.path.isfile(file_path):
        raise HTTPException(404, detail={'code': 'NOT_FOUND', 'message': 'Attachment not found (legacy file may have been lost before database storage migration).'})

    mime, _ = mimetypes.guess_type(file_path)
    return FileResponse(file_path, media_type=mime or 'application/octet-stream', filename=c.attachment_name)

@app.get('/api/complaints')
def list_own(user: User = Depends(current_user), db: Session = Depends(get_db)):
    require_role(user, 'citizen')
    try:
        rows = list(db.scalars(select(ComplaintRow).where(ComplaintRow.citizen_id == user.id).order_by(ComplaintRow.created_at.desc()).limit(300)))
        return ok({'items': [complaint_json(c, db, user_obj=user) for c in rows]})
    except Exception as e:
        print(f'Error listing complaints: {e}')
        return ok({'items': []})

@app.get('/api/staff/complaints')
def list_staff(user: User = Depends(current_user), db: Session = Depends(get_db)):
    require_role(user, 'staff')
    user_oid = str(user.office_id)
    rows = list(db.scalars(
        select(ComplaintRow).where(
            ComplaintRow.flagged == False,
            (
                (ComplaintRow.office_id == user.office_id) |
                (ComplaintRow.co_office_ids.like(f'%{user_oid}%'))
            ),
        ).order_by(ComplaintRow.created_at.desc()).limit(300)
    ))
    return ok({'items': [complaint_json(c, db, mask_citizen=True) for c in rows]})

@app.get('/api/admin/complaints')
def list_all(user: User = Depends(current_user), db: Session = Depends(get_db)):
    require_role(user, 'admin')
    rows = list(db.scalars(select(ComplaintRow).order_by(ComplaintRow.created_at.desc()).limit(300)))
    users_cache = {u.id: u for u in db.scalars(select(User)).all()}
    return ok({'items': [complaint_json(c, db, users_cache=users_cache) for c in rows]})

@app.delete('/api/admin/complaints/{complaint_id}')
def delete_complaint(complaint_id: int, user: User = Depends(current_user), db: Session = Depends(get_db)):
    require_role(user, 'admin')
    complaint = db.get(ComplaintRow, complaint_id)
    if not complaint:
        raise HTTPException(404, detail={'code': 'NOT_FOUND', 'message': 'Complaint not found.'})

    title = (complaint.title or '').strip()[:60]
    db.delete(complaint)
    db.commit()
    _log_activity(db, user, 'delete_complaint', f'{user.name} deleted complaint #{complaint_id}: "{title}".', 'complaint', complaint_id)
    return ok({'message': f'Complaint #{complaint_id} deleted.'})

@app.get('/api/complaints/export-csv')
def export_my_complaints_csv(
    token: Optional[str] = None,
    authorization: Optional[str] = Header(default=None),
    db: Session = Depends(get_db),
):
    """Allow citizens to download a CSV of their own complaints (and staff for their office, admin for all)."""
    auth_header = authorization
    if not auth_header and token:
        auth_header = f'Bearer {token.strip()}'
    user = current_user(authorization=auth_header, db=db)

    import io, csv as csv_mod
    q = select(ComplaintRow)
    if user.role == 'citizen':
        q = q.where(ComplaintRow.citizen_id == user.id)
    elif user.role == 'staff':
        user_oid = str(user.office_id)
        q = q.where((ComplaintRow.office_id == user.office_id) | (ComplaintRow.co_office_ids.like(f'%{user_oid}%')))
    rows = list(db.scalars(q.order_by(ComplaintRow.created_at.desc())))

    output = io.StringIO()
    w = csv_mod.writer(output)
    w.writerow(['CABADBARAN CITIZENSENSE — MY COMPLAINTS EXPORT'])
    w.writerow(['Account:', f'{user.name} ({user.email})'])
    w.writerow(['Generated At:', datetime.now(timezone.utc).strftime('%Y-%m-%d %H:%M UTC')])
    w.writerow(['Total Complaints:', len(rows)])
    w.writerow([])
    w.writerow(['ID', 'Date Submitted', 'Complaint Type', 'Description', 'Assigned Office', 'Status', 'Priority', 'Sentiment', 'Date Resolved', 'Response Message', 'My Rating', 'My Comment'])
    for c in rows:
        w.writerow([
            c.id,
            c.created_at.strftime('%Y-%m-%d %H:%M') if c.created_at else '',
            c.title or '',
            (c.description or '').replace('\n', ' ')[:300],
            _OFFICE_NAMES.get(c.office_id, f'Office {c.office_id}'),
            (c.status or '').replace('_', ' ').title(),
            (c.priority or '').capitalize(),
            (c.sentiment or '').capitalize(),
            c.date_resolved.strftime('%Y-%m-%d %H:%M') if c.date_resolved else '',
            (c.response_message or '').replace('\n', ' ')[:300],
            c.rating if c.rating is not None else '',
            (c.feedback_comment or '').replace('\n', ' ')[:300],
        ])

    output.seek(0)
    _log_activity(db, user, 'export_csv', f'{user.name} ({user.role}) exported {len(rows)} complaints to CSV.', 'user', user.id)
    filename = f'My_Complaints_{datetime.now().strftime("%Y%m%d_%H%M")}.csv'
    from fastapi.responses import StreamingResponse
    return StreamingResponse(
        iter([output.getvalue()]),
        media_type='text/csv',
        headers={'Content-Disposition': f'attachment; filename="{filename}"'},
    )

@app.get('/api/complaints/{complaint_id}')
def complaint_detail(complaint_id: int, user: User = Depends(current_user), db: Session = Depends(get_db)):
    c = db.get(ComplaintRow, complaint_id)
    if not c: raise HTTPException(404, detail={'code': 'NOT_FOUND', 'message': 'Complaint not found.', 'details': {}})
    if user.role == 'citizen' and c.citizen_id != user.id: raise HTTPException(403, detail={'code': 'FORBIDDEN', 'message': 'Not your complaint.', 'details': {}})
    co_ids = [int(x) for x in (c.co_office_ids or '').split(',') if x.strip().isdigit()]
    if user.role == 'staff' and c.office_id != user.office_id and user.office_id not in co_ids:
        raise HTTPException(403, detail={'code': 'FORBIDDEN', 'message': 'Not assigned to your office.', 'details': {}})
    mask_citizen = (user.role == 'staff')
    cj = complaint_json(c, db, mask_citizen=mask_citizen)
    msgs = list(db.scalars(
        select(ComplaintMessage).where(ComplaintMessage.complaint_id == c.id).order_by(ComplaintMessage.created_at.asc())
    ))
    msg_list = [
        {
            'id': m.id,
            'sender_role': m.sender_role,
            'sender_name': 'Anonymous Citizen' if (mask_citizen and m.sender_role == 'citizen') else m.sender_name,
            'message': m.message,
            'created_at': iso(m.created_at),
        }
        for m in msgs
    ]
    office_resps = get_office_responses(db, ComplaintResponse, c.id, _OFFICE_NAMES)
    if not office_resps and c.response_message:
        office_resps = [{'message': c.response_message, 'staff_name': _OFFICE_NAMES.get(c.office_id, 'Assigned Office'), 'created_at': iso(c.date_resolved or c.created_at)}]
    return ok({
        **cj,
        'location': ', '.join(filter(None, [
            _BARANGAY_NAMES.get(c.location_id, f'Barangay {c.location_id}'),
            f'Purok: {c.purok}' if c.purok else '',
            f'Landmark: {c.landmark}' if c.landmark else '',
            c.location_details or '',
        ])),
        'confidence': c.confidence,
        'keywords': [],
        'assigned_offices': get_assigned_offices(db, ComplaintOffice, c.id),
        'responses': office_resps,
        'messages': msg_list,
        'history': [{'status': 'submitted', 'note': 'Complaint submitted.', 'by': cj['citizen_name'], 'at': iso(c.created_at)}],
    })

@app.get('/api/complaints/{complaint_id}/messages')
def list_complaint_messages(complaint_id: int, user: User = Depends(current_user), db: Session = Depends(get_db)):
    c = db.get(ComplaintRow, complaint_id)
    if not c: raise HTTPException(404, detail={'code': 'NOT_FOUND', 'message': 'Complaint not found.'})
    if user.role == 'citizen' and c.citizen_id != user.id:
        raise HTTPException(403, detail={'code': 'FORBIDDEN', 'message': 'Not your complaint.'})
    co_ids = [int(x) for x in (c.co_office_ids or '').split(',') if x.strip().isdigit()]
    if user.role == 'staff' and c.office_id != user.office_id and user.office_id not in co_ids:
        raise HTTPException(403, detail={'code': 'FORBIDDEN', 'message': 'Not assigned to your office.'})
    mask_citizen = (user.role == 'staff')
    msgs = list(db.scalars(
        select(ComplaintMessage).where(ComplaintMessage.complaint_id == c.id).order_by(ComplaintMessage.created_at.asc())
    ))
    return ok({'items': [
        {
            'id': m.id,
            'sender_role': m.sender_role,
            'sender_name': 'Anonymous Citizen' if (mask_citizen and m.sender_role == 'citizen') else m.sender_name,
            'message': m.message,
            'created_at': iso(m.created_at),
        }
        for m in msgs
    ]})

@app.post('/api/complaints/{complaint_id}/messages')
def post_complaint_message(complaint_id: int, data: MessageIn, user: User = Depends(current_user), db: Session = Depends(get_db)):
    c = db.get(ComplaintRow, complaint_id)
    if not c: raise HTTPException(404, detail={'code': 'NOT_FOUND', 'message': 'Complaint not found.'})
    if user.role == 'citizen' and c.citizen_id != user.id:
        raise HTTPException(403, detail={'code': 'FORBIDDEN', 'message': 'Not your complaint.'})
    co_ids = [int(x) for x in (c.co_office_ids or '').split(',') if x.strip().isdigit()]
    if user.role == 'staff' and c.office_id != user.office_id and user.office_id not in co_ids:
        raise HTTPException(403, detail={'code': 'FORBIDDEN', 'message': 'Not assigned to your office.'})
    text = data.message.strip()
    m = ComplaintMessage(
        complaint_id=c.id,
        sender_id=user.id,
        sender_role=user.role,
        sender_name=user.name,
        message=text,
    )
    db.add(m)
    db.commit()
    db.refresh(m)

    # Notify the other party
    if user.role in ('staff', 'admin'):
        _push_notification(db, c.citizen_id, c.id, 'status_update', f'Follow-up question on your complaint "{c.title[:60]}": "{text[:80]}"')
        db.commit()
    else:
        office_ids = {c.office_id} | set(co_ids)
        for s in db.scalars(select(User).where(User.role == 'staff', User.active == True, User.office_id.in_(office_ids))):
            _push_notification(db, s.id, c.id, 'new_complaint', f'Citizen replied on complaint #{c.id}: "{text[:80]}"')
        for a in db.scalars(select(User).where(User.role == 'admin', User.active == True)):
            _push_notification(db, a.id, c.id, 'new_complaint', f'Citizen replied on complaint #{c.id}: "{text[:80]}"')
        db.commit()

    _log_activity(db, user, 'complaint_message', f'{user.name} ({user.role}) posted a message on complaint #{c.id}.', 'complaint', c.id)
    return ok({
        'id': m.id,
        'sender_role': m.sender_role,
        'sender_name': 'Anonymous Citizen' if (user.role == 'staff' and m.sender_role == 'citizen') else m.sender_name,
        'message': m.message,
        'created_at': iso(m.created_at),
    })

@app.post('/api/complaints/{complaint_id}/feedback')
def submit_complaint_feedback(complaint_id: int, data: FeedbackIn, user: User = Depends(current_user), db: Session = Depends(get_db)):
    require_role(user, 'citizen')
    c = db.get(ComplaintRow, complaint_id)
    if not c: raise HTTPException(404, detail={'code': 'NOT_FOUND', 'message': 'Complaint not found.'})
    if c.citizen_id != user.id:
        raise HTTPException(403, detail={'code': 'FORBIDDEN', 'message': 'You can only rate your own complaint.'})
    if c.status not in ('resolved', 'closed') and not c.response_message:
        raise HTTPException(409, detail={'code': 'INVALID_STATE', 'message': 'You can rate once the office has responded or resolved your complaint.'})
    c.rating = data.rating
    c.feedback_comment = (data.comment or '').strip() or None
    c.feedback_at = datetime.now(timezone.utc)
    db.commit()

    co_ids = [int(x) for x in (c.co_office_ids or '').split(',') if x.strip().isdigit()]
    office_ids = {c.office_id} | set(co_ids)
    for s in db.scalars(select(User).where(User.role == 'staff', User.active == True, User.office_id.in_(office_ids))):
        _push_notification(db, s.id, c.id, 'status_update', f'Citizen rated complaint #{c.id} response: {data.rating}/5 stars.')
    for a in db.scalars(select(User).where(User.role == 'admin', User.active == True)):
        _push_notification(db, a.id, c.id, 'status_update', f'{user.name} rated complaint #{c.id}: {data.rating}/5 stars.')
    db.commit()

    _log_activity(db, user, 'feedback_rating', f'{user.name} rated complaint #{c.id} ({data.rating}/5 stars).', 'complaint', c.id)
    return ok({'message': 'Thank you for your feedback!', 'rating': c.rating, 'feedback_comment': c.feedback_comment})

@app.patch('/api/complaints/{complaint_id}/status')
def update_status(complaint_id: int, data: StatusIn, user: User = Depends(current_user), db: Session = Depends(get_db)):
    require_role(user, 'staff', 'admin')
    c = db.get(ComplaintRow, complaint_id)
    if not c: raise HTTPException(404, detail={'code': 'NOT_FOUND', 'message': 'Complaint not found.', 'details': {}})
    co_ids = [int(x) for x in (c.co_office_ids or '').split(',') if x.strip().isdigit()]
    if user.role == 'staff' and c.office_id != user.office_id and user.office_id not in co_ids:
        raise HTTPException(403, detail={'code': 'FORBIDDEN', 'message': 'Complaint belongs to another office.', 'details': {}})
    legal = {
        'submitted': ['received', 'reviewed', 'in_progress', 'resolved', 'closed'],
        'needs_review': ['received', 'reviewed', 'in_progress', 'resolved', 'closed'],
        'flagged': ['closed', 'submitted'],
        'received': ['reviewed', 'in_progress', 'resolved', 'closed'],
        'reviewed': ['in_progress', 'resolved', 'closed'],
        'in_progress': ['reviewed', 'resolved', 'closed'],
        'resolved': ['closed', 'in_progress'],
        'closed': [],
    }
    if data.status not in legal.get(c.status, []): raise HTTPException(409, detail={'code': 'INVALID_TRANSITION', 'message': 'This status change is not allowed.', 'details': {}})
    response_text = (data.response_message or '').strip()
    if data.response_message is not None and len(response_text) < 10:
        raise HTTPException(422, detail={
            'code': 'VALIDATION_ERROR',
            'message': 'Please provide a useful progress update of at least 10 characters.',
            'details': {'response_message': 'Describe what your office is doing or what happens next.'},
        })
    status_map = {'submitted': 1, 'received': 1, 'needs_review': 1, 'flagged': 1, 'reviewed': 2, 'in_progress': 2, 'resolved': 3, 'closed': 4}
    old_status = c.status
    target_oid = user.office_id if user.role == 'staff' and user.office_id else (c.office_id or 1)
    if data.status in ('resolved', 'reviewed'):
        record_office_response(
            db, ComplaintOffice, ComplaintResponse, c,
            office_id=target_oid, staff_id=user.id,
            message=response_text or f'Marked {data.status} by office.',
            mark_office_resolved=(data.status == 'resolved'),
            target_office_status=data.status,
        )
    else:
        c.status = data.status
        c.status_id = status_map.get(data.status, c.status_id)
        if data.status == 'closed':
            c.date_resolved = datetime.now(timezone.utc)
        if response_text:
            record_office_response(
                db, ComplaintOffice, ComplaintResponse, c,
                office_id=target_oid, staff_id=user.id,
                message=response_text,
                mark_office_resolved=False,
                preserve_overall_status=True,
            )
    db.commit()
    # ── Notify the citizen only when the overall status actually changed ──
    office_response_sent = data.status in ('reviewed', 'resolved') or bool(response_text)
    if c.status != old_status and c.status in ('received', 'reviewed', 'in_progress', 'resolved', 'closed'):
        _notify_status_change(db, c, c.status, user, target_oid if office_response_sent else None)
    elif office_response_sent:
        _notify_status_change(db, c, c.status, user, target_oid)
    _log_activity(db, user, 'update_status', f'{user.name} ({user.role}) requested {data.status} on complaint #{c.id} (overall: {old_status} -> {c.status}).', 'complaint', c.id)
    return ok({'message': 'Status updated.', 'status': c.status})

# ─── Dashboard ────────────────────────────────────────────────────────────────

@app.get(
    '/api/citizen/dashboard-stats',
    response_model=CitizenDashboardStatsEnvelope,
)
def citizen_dashboard_stats(
    days: int = 14,
    user: User = Depends(current_user),
    db: Session = Depends(get_db),
):
    require_role(user, 'citizen')
    if days not in (7, 14, 30):
        raise HTTPException(422, detail={
            'code': 'INVALID_DAYS',
            'message': 'Days must be 7, 14, or 30.',
            'details': {'days': 'Choose 7, 14, or 30.'},
        })

    manila = ZoneInfo('Asia/Manila')
    today = datetime.now(manila).date()
    chart_start = today - timedelta(days=days - 1)
    aggregate_start = today - timedelta(days=max(days, 14) - 1)
    utc_start = datetime.combine(aggregate_start, datetime.min.time()) - timedelta(hours=8)
    utc_end = datetime.combine(today + timedelta(days=1), datetime.min.time()) - timedelta(hours=8)
    # date_submitted is stored as a UTC naive timestamp. Shift to Manila before
    # truncating so both the range boundaries and chart buckets use local days.
    local_day = func.date(ComplaintRow.created_at + text("INTERVAL '8 hours'"))
    owner_filter = ComplaintRow.citizen_id == user.id
    solved_statuses = ('resolved', 'closed')
    pending_statuses = ('submitted', 'received')

    all_status_rows = db.execute(
        select(ComplaintRow.status, func.count(ComplaintRow.id))
        .where(owner_filter)
        .group_by(ComplaintRow.status)
    ).all()
    status_counts = {status: count for status, count in all_status_rows}
    total = sum(status_counts.values())

    grouped_days = db.execute(
        select(local_day, ComplaintRow.status, func.count(ComplaintRow.id))
        .where(
            owner_filter,
            ComplaintRow.created_at.is_not(None),
            ComplaintRow.created_at >= utc_start,
            ComplaintRow.created_at < utc_end,
        )
        .group_by(local_day, ComplaintRow.status)
    ).all()

    day_counts: dict[date, dict[str, int]] = {}
    for local_date, status, count in grouped_days:
        if local_date is None:
            continue
        if isinstance(local_date, datetime):
            local_date = local_date.date()
        day_counts.setdefault(local_date, {})[status] = count

    def count_statuses(start: date, end: date, statuses: tuple[str, ...]) -> int:
        return sum(
            count
            for day, counts in day_counts.items()
            if start <= day <= end
            for status, count in counts.items()
            if status in statuses
        )

    current_start = today - timedelta(days=6)
    previous_start = today - timedelta(days=13)
    previous_end = today - timedelta(days=7)
    stat_groups = (
        ('pending', pending_statuses),
        ('in_progress', ('in_progress',)),
        ('solved', solved_statuses),
    )

    def percent_change(current: int, previous: int) -> int:
        if previous == 0:
            return 0
        return round((current - previous) * 100 / previous)

    values = {
        name: (
            count_statuses(current_start, today, statuses),
            count_statuses(previous_start, previous_end, statuses),
        )
        for name, statuses in stat_groups
    }
    solved_all_time = sum(status_counts.get(status, 0) for status in solved_statuses)
    feedback_average, feedback_count = db.execute(
        select(func.avg(ComplaintRow.rating), func.count(ComplaintRow.rating))
        .where(
            owner_filter,
            ComplaintRow.status.in_(solved_statuses),
            ComplaintRow.rating.is_not(None),
            ComplaintRow.rating.between(1, 5),
        )
    ).one()

    return {'data': {
        'total_complaints': total,
        'pending': values['pending'][0],
        'in_progress': values['in_progress'][0],
        'solved': values['solved'][0],
        'pending_delta': percent_change(*values['pending']),
        'in_progress_delta': percent_change(*values['in_progress']),
        'solved_delta': percent_change(*values['solved']),
        'service_level_percent': round(solved_all_time * 100 / total, 1) if total else 0.0,
        'target': 75,
        'feedback_average': round(float(feedback_average), 1) if feedback_count else None,
        'feedback_count': feedback_count,
        'daily': [
            {
                'date': day.isoformat(),
                'pending': sum(day_counts.get(day, {}).get(status, 0) for status in pending_statuses),
                'in_progress': day_counts.get(day, {}).get('in_progress', 0),
            }
            for day in (chart_start + timedelta(days=i) for i in range(days))
        ],
    }}

@app.get('/api/dashboard/summary')
def dashboard(user: User = Depends(current_user), db: Session = Depends(get_db)):
    try:
        q = select(ComplaintRow)
        if user.role == 'citizen': q = q.where(ComplaintRow.citizen_id == user.id)
        elif user.role == 'staff': q = q.where(ComplaintRow.office_id == user.office_id)
        rows = list(db.scalars(q.order_by(ComplaintRow.created_at.desc())))
        pending = sum(c.status in ('submitted', 'received') for c in rows)
        progress = sum(c.status == 'in_progress' for c in rows)
        solved = sum(c.status in ('resolved', 'closed') for c in rows)
        total = len(rows)

        office_names = {
            1: "City Engineering",
            2: "City Health Office",
            3: "CENRO Environment",
            4: "Social Welfare (CSWDO)",
            5: "Disaster Risk (CDRRMO)",
            6: "Public Safety / Police",
            7: "Mayor's Office",
        }
        cats = {}
        for c in rows:
            name = 'Unassigned / Flagged' if c.office_id is None else office_names.get(c.office_id, f"Office {c.office_id}")
            cats[name] = cats.get(name, 0) + 1

        now = datetime.now(timezone.utc)
        day_dates = [(now - timedelta(days=i)).date() for i in range(13, -1, -1)]
        labels = [d.strftime('%b %d') for d in day_dates]

        pending_by_day = {d: 0 for d in day_dates}
        progress_by_day = {d: 0 for d in day_dates}
        for c in rows:
            if c.created_at is None:
                continue
            c_date = c.created_at.date() if hasattr(c.created_at, 'date') else None
            if c_date in pending_by_day:
                if c.status in ('submitted', 'received'):
                    pending_by_day[c_date] += 1
                elif c.status == 'in_progress':
                    progress_by_day[c_date] += 1

        pending_trend = [pending_by_day[d] for d in day_dates]
        progress_trend = [progress_by_day[d] for d in day_dates]

        # Real feedback rating from actual citizen ratings
        rated_values = [c.rating for c in rows if c.rating is not None]
        avg_rating = round(sum(rated_values) / len(rated_values), 1) if rated_values else 0.0

        # Real 7-day vs prior 7-day deltas
        cutoff_7 = (now - timedelta(days=7)).date()
        cutoff_14 = (now - timedelta(days=14)).date()
        def _delta(statuses):
            cur_cnt = sum(1 for c in rows if c.status in statuses and c.created_at and c.created_at.date() >= cutoff_7)
            prev_cnt = sum(1 for c in rows if c.status in statuses and c.created_at and cutoff_14 <= c.created_at.date() < cutoff_7)
            if prev_cnt == 0:
                return 0
            return round((cur_cnt - prev_cnt) * 100 / prev_cnt)

        mask_citizen = (user.role == 'staff')
        users_cache = {} if mask_citizen else {u.id: u for u in db.scalars(select(User)).all()}
        if user.role == 'citizen':
            # Citizen privacy: do not return complaint counts or status/category statistics
            return ok({
                'pending': 0,
                'in_progress': 0,
                'solved': 0,
                'pending_delta': 0,
                'in_progress_delta': 0,
                'solved_delta': 0,
                'service_level': 0.0,
                'service_target': 0,
                'feedback_rating': 0.0,
                'chart': {'labels': [], 'pending': [], 'in_progress': []},
                'recent': [complaint_json(c, db, users_cache=users_cache, mask_citizen=False) for c in rows[:5]],
                'categories': [],
            })
        return ok({
            'pending': pending,
            'in_progress': progress,
            'solved': solved,
            'pending_delta': _delta(('submitted', 'received')),
            'in_progress_delta': _delta(('in_progress',)),
            'solved_delta': _delta(('resolved', 'closed')),
            'service_level': round(solved * 100 / total, 1) if total else 0.0,
            'service_target': 75,
            'feedback_rating': avg_rating,
            'chart': {
                'labels': labels,
                'pending': pending_trend,
                'in_progress': progress_trend
            },
            'recent': [complaint_json(c, db, users_cache=users_cache, mask_citizen=mask_citizen) for c in rows[:5]],
            'categories': [{'name': k, 'percent': round(v * 100 / total) if total else 0} for k, v in sorted(cats.items(), key=lambda x: -x[1])[:4]]
        })
    except Exception as e:
        print(f'Dashboard summary error: {e}')
        return ok({'pending': 0, 'in_progress': 0, 'solved': 0, 'pending_delta': 0, 'in_progress_delta': 0, 'solved_delta': 0, 'service_level': 0, 'service_target': 75, 'feedback_rating': 0, 'chart': {'labels': [], 'pending': [], 'in_progress': []}, 'recent': [], 'categories': []})

# ─── Reports ──────────────────────────────────────────────────────────────────

@app.get('/api/reports')
def reports(days: int = 30, office_id: Optional[int] = None, category_id: Optional[int] = None, user: User = Depends(current_user), db: Session = Depends(get_db)):
    require_role(user, 'admin')
    q = select(ComplaintRow)
    if days > 0:
        q = q.where(ComplaintRow.created_at >= datetime.now(timezone.utc) - timedelta(days=days))
    if office_id is not None:
        q = q.where(ComplaintRow.office_id == office_id)
    if category_id is not None:
        q = q.where(ComplaintRow.category_id == category_id)
    rows = list(db.scalars(q.order_by(ComplaintRow.created_at.desc())))

    # Office names mapping (matches offices_tbl IDs in this deployment)
    _office_names = {
        1: 'City Engineering Office',
        2: 'City Health Office',
        3: 'City Environment & Natural Resources (CENRO)',
        4: 'City Social Welfare & Development (CSWDO)',
        5: 'City Disaster Risk Reduction (CDRRMO)',
        6: 'City Public Safety Office / Police',
        7: "City Mayor's Office (General Concerns)",
    }
    # Complaint type to category name mapping (using title of each row)
    def _office_label(oid):
        return _office_names.get(oid, f'Office {oid}')

    def _category_label(c):
        # Use the complaint's title as a category grouping fallback
        return c.title.split(' / ')[0].strip() if c.title else f'Category {c.category_id}'

    def tally(fn):
        d = {}
        for c in rows:
            label = fn(c)
            d[label] = d.get(label, 0) + 1
        return [{'label': k, 'count': v} for k, v in sorted(d.items(), key=lambda x: -x[1])]

    closed = sum(c.status in ('resolved', 'closed') for c in rows)
    users_cache = {u.id: u for u in db.scalars(select(User)).all()}
    return ok({
        'total': len(rows),
        'open': len(rows) - closed,
        'resolved': closed,
        'by_category': tally(_category_label),
        'by_office': tally(lambda c: _office_label(c.office_id)),
        'by_priority': tally(lambda c: (c.priority or 'medium').capitalize()),
        'by_status': tally(lambda c: (c.status or 'submitted').replace('_', ' ').title()),
        'rows': [complaint_json(c, db, users_cache=users_cache) for c in rows[:200]],
    })


@app.get('/api/reports/export-xlsx')
def export_report_xlsx(
    days: int = 30,
    month: Optional[str] = None,
    office_id: Optional[int] = None,
    category_id: Optional[int] = None,
    token: Optional[str] = None,
    authorization: Optional[str] = Header(default=None),
    db: Session = Depends(get_db)
):
    """
    Returns a formatted Excel workbook with overview and complaint data sheets.
    """
    auth_header = authorization
    if not auth_header and token:
        auth_header = f'Bearer {token.strip()}'
    user = current_user(authorization=auth_header, db=db)
    require_role(user, 'admin')
    import io
    import xlsxwriter

    q = select(ComplaintRow)
    if month and len(month) == 7 and '-' in month:
        try:
            yr, mo = map(int, month.split('-'))
            start_dt = datetime(yr, mo, 1, tzinfo=timezone.utc)
            end_dt = datetime(yr + (1 if mo == 12 else 0), 1 if mo == 12 else mo + 1, 1, tzinfo=timezone.utc)
            q = q.where(ComplaintRow.created_at >= start_dt, ComplaintRow.created_at < end_dt)
        except Exception:
            pass
    elif days > 0:
        q = q.where(ComplaintRow.created_at >= datetime.now(timezone.utc) - timedelta(days=days))
    if office_id is not None:
        q = q.where(ComplaintRow.office_id == office_id)
    if category_id is not None:
        q = q.where(ComplaintRow.category_id == category_id)
    rows = list(db.scalars(q.order_by(ComplaintRow.created_at.desc())))

    _office_names = {
        1: 'City Engineering Office',
        2: 'City Health Office',
        3: 'City Environment & Natural Resources (CENRO)',
        4: 'City Social Welfare & Development (CSWDO)',
        5: 'City Disaster Risk Reduction (CDRRMO)',
        6: 'City Public Safety Office / Police',
        7: "City Mayor's Office (General Concerns)",
    }
    def _office_label(oid):
        return _office_names.get(oid, f'Office {oid}')

    total = len(rows)
    resolved = sum(c.status in ('resolved', 'closed') for c in rows)
    pending = sum(c.status in ('submitted', 'received') for c in rows)
    in_progress = sum(c.status == 'in_progress' for c in rows)
    service_level = round(resolved * 100 / total, 1) if total else 0

    period_label = f'Monthly Report ({month})' if month else ('All Time' if days == 0 else f'Last {days} days')
    generated_at = datetime.now(timezone.utc).strftime('%Y-%m-%d %H:%M UTC')
    _log_activity(db, user, 'export_report_xlsx', f'{user.name} exported admin Excel report ({period_label}).', 'report', office_id)

    # Office breakdown
    office_counts = {}
    for c in rows:
        label = _office_label(c.office_id)
        office_counts[label] = office_counts.get(label, 0) + 1

    # Status breakdown
    status_counts = {}
    for c in rows:
        label = (c.status or 'submitted').replace('_', ' ').title()
        status_counts[label] = status_counts.get(label, 0) + 1

    output = io.BytesIO()
    workbook = xlsxwriter.Workbook(output, {'in_memory': True})
    overview = workbook.add_worksheet('Report Overview')
    detail = workbook.add_worksheet('Complaint Data')
    navy, blue, pale_blue, gray, white = '#123B7A', '#1D4ED8', '#EAF1FB', '#64748B', '#FFFFFF'
    title_fmt = workbook.add_format({'bold': True, 'font_size': 20, 'font_color': white, 'bg_color': navy, 'valign': 'vcenter'})
    subtitle_fmt = workbook.add_format({'font_size': 10, 'font_color': gray})
    section_fmt = workbook.add_format({'bold': True, 'font_size': 12, 'font_color': white, 'bg_color': blue, 'valign': 'vcenter'})
    header_fmt = workbook.add_format({'bold': True, 'font_color': white, 'bg_color': navy, 'text_wrap': True, 'valign': 'vcenter'})
    label_fmt = workbook.add_format({'bold': True, 'font_color': '#334155', 'bg_color': pale_blue})
    value_fmt = workbook.add_format({'font_color': '#0F172A'})
    number_fmt = workbook.add_format({'font_color': '#0F172A', 'num_format': '#,##0'})
    percent_fmt = workbook.add_format({'font_color': '#0F172A', 'num_format': '0.0%'})
    cell_fmt = workbook.add_format({'valign': 'top'})
    wrap_fmt = workbook.add_format({'valign': 'top', 'text_wrap': True})
    date_fmt = workbook.add_format({'num_format': 'yyyy-mm-dd hh:mm', 'valign': 'top'})

    overview.hide_gridlines(2)
    overview.set_tab_color(navy)
    overview.set_column('A:A', 34)
    overview.set_column('B:B', 24)
    overview.set_column('C:C', 18)
    overview.set_column('D:D', 3)
    overview.set_column('E:E', 42)
    overview.set_column('F:F', 14)
    overview.set_column('G:G', 18)
    overview.merge_range('A1:G1', 'CABADBARAN CITIZENSENSE | COMPLAINT REPORT', title_fmt)
    overview.set_row(0, 36)
    overview.merge_range('A2:G2', 'Barangay Cabadbaran City, Agusan del Norte, Philippines', subtitle_fmt)
    overview.write('A4', 'Report period', label_fmt)
    overview.merge_range('B4:C4', period_label, value_fmt)
    overview.write('A5', 'Generated at (UTC)', label_fmt)
    overview.merge_range('B5:C5', generated_at, value_fmt)
    overview.write('A6', 'Generated by', label_fmt)
    overview.merge_range('B6:C6', f'{user.name} ({user.email})', value_fmt)
    if office_id:
        overview.write('A7', 'Office filter', label_fmt)
        overview.merge_range('B7:C7', _office_label(office_id), value_fmt)
    overview.merge_range('A9:C9', 'AT A GLANCE', section_fmt)
    for row, (label, value) in enumerate([
        ('Total complaints', total), ('Pending', pending), ('In progress', in_progress),
        ('Resolved / closed', resolved), ('Service level', service_level / 100),
    ], start=9):
        overview.write(row, 0, label, label_fmt)
        overview.write_number(row, 1, value, percent_fmt if label == 'Service level' else number_fmt)
    overview.merge_range('E9:G9', 'COMPLAINTS BY OFFICE', section_fmt)
    for col, heading in enumerate(('Office', 'Count', '% of total'), start=4):
        overview.write(9, col, heading, header_fmt)
    for row, (name, count) in enumerate(sorted(office_counts.items(), key=lambda x: -x[1]), start=10):
        overview.write(row, 4, name, cell_fmt)
        overview.write_number(row, 5, count, number_fmt)
        overview.write_number(row, 6, count / total if total else 0, percent_fmt)
    status_start = max(17, 11 + len(office_counts))
    overview.merge_range(status_start, 0, status_start, 2, 'COMPLAINTS BY STATUS', section_fmt)
    for col, heading in enumerate(('Status', 'Count', '% of total')):
        overview.write(status_start + 1, col, heading, header_fmt)
    for row, (label, count) in enumerate(sorted(status_counts.items(), key=lambda x: -x[1]), start=status_start + 2):
        overview.write(row, 0, label, cell_fmt)
        overview.write_number(row, 1, count, number_fmt)
        overview.write_number(row, 2, count / total if total else 0, percent_fmt)
    overview.freeze_panes(3, 0)

    detail.freeze_panes(1, 0)
    detail.hide_gridlines(2)
    detail.set_tab_color(blue)
    detail.set_landscape()
    detail.fit_to_pages(1, 0)
    detail.repeat_rows(0)
    for col, width in enumerate((10, 20, 30, 54, 42, 16, 16, 16, 20, 54)):
        detail.set_column(col, col, width)
    headings = ['ID', 'Date Submitted', 'Complaint Type', 'Description', 'Assigned Office', 'Status', 'Priority', 'Sentiment', 'Date Resolved', 'Response Message']
    for col, heading in enumerate(headings):
        detail.write(0, col, heading, header_fmt)
    detail.set_row(0, 32)
    for row_idx, c in enumerate(rows, start=1):
        detail.write_number(row_idx, 0, c.id, number_fmt)
        for col, dt in ((1, c.created_at), (8, c.date_resolved)):
            if dt:
                detail.write_datetime(row_idx, col, dt.replace(tzinfo=None), date_fmt)
            else:
                detail.write_blank(row_idx, col, None, cell_fmt)
        values = [
            (2, c.title or '', cell_fmt),
            (3, (c.description or '').split('\n')[0][:500], wrap_fmt),
            (4, _office_label(c.office_id), cell_fmt),
            (5, (c.status or '').replace('_', ' ').title(), cell_fmt),
            (6, (c.priority or '').capitalize(), cell_fmt),
            (7, (c.sentiment or '').capitalize(), cell_fmt),
            (9, (c.response_message or '').replace('\n', ' ')[:500], wrap_fmt),
        ]
        for col, value, fmt in values:
            detail.write(row_idx, col, value, fmt)
    if rows:
        detail.add_table(0, 0, len(rows), len(headings) - 1, {
            'name': 'ComplaintRecords', 'style': 'Table Style Medium 2',
            'columns': [{'header': h} for h in headings],
        })
    overview.activate()
    workbook.close()
    output.seek(0)
    filename = f'CitizenSense_Report_{datetime.now().strftime("%Y%m%d_%H%M")}.xlsx'
    from fastapi.responses import StreamingResponse
    return StreamingResponse(
        iter([output.getvalue()]),
        media_type='application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
        headers={'Content-Disposition': f'attachment; filename="{filename}"'},
    )
@app.get('/api/admin/users')
def admin_users(user: User = Depends(current_user), db: Session = Depends(get_db)):
    require_role(user, 'admin')
    return ok({'items': [user_json(u) for u in db.scalars(select(User).order_by(User.name))]})

@app.post('/api/admin/users')
def admin_create_user(data: AdminCreateUserIn, user: User = Depends(current_user), db: Session = Depends(get_db)):
    """
    Admin-only: creates staff or admin accounts.
    - 'citizen' role is blocked here (citizens self-register via /api/auth/register).
    - Admin-created accounts skip email verification and are immediately active.
    - Least-privilege: an admin cannot create a role above 'admin'.
    """
    require_role(user, 'admin')
    if data.role not in ('staff', 'admin'):
        raise HTTPException(422, detail={'code': 'INVALID_ROLE', 'message': "Role must be 'staff' or 'admin'. Citizens self-register via the public form.", 'details': {}})
    if data.role == 'staff' and not data.office_id:
        raise HTTPException(422, detail={'code': 'VALIDATION_ERROR', 'message': 'office_id is required for staff accounts.', 'details': {}})
    _validate_password_strength(data.password)
    email = str(data.email).lower().strip()
    if db.scalar(select(User).where(User.email == email)):
        raise HTTPException(409, detail={'code': 'EMAIL_EXISTS', 'message': 'An account with this email already exists.', 'details': {}})
    username = (data.username or email.split('@')[0]).lower().strip()
    if db.scalar(select(User).where(func.lower(User.username) == username)):
        if data.username:
            raise HTTPException(409, detail={'code': 'USERNAME_EXISTS', 'message': 'An account with this username already exists.', 'details': {}})
        username = f"{username}_{random.randint(100, 999)}"
    new_user = User(
        name=data.name.strip(),
        username=username,
        email=email,
        password_hash=hash_password(data.password),
        role=data.role,
        office_id=data.office_id if data.role == 'staff' else None,
        active=True,
        email_verified=True,  # Admin-created accounts are pre-verified
    )
    db.add(new_user); db.commit(); db.refresh(new_user)
    return ok({'id': new_user.id, 'message': f'{data.role.capitalize()} account created successfully.'})

@app.patch('/api/admin/users/{user_id}')
def set_active(
    user_id: int,
    data: Optional[AdminUpdateUserIn] = None,
    active: Optional[bool] = None,
    user: User = Depends(current_user),
    db: Session = Depends(get_db),
):
    require_role(user, 'admin')
    target = db.get(User, user_id)
    if not target:
        raise HTTPException(404, detail={'code': 'NOT_FOUND', 'message': 'User not found.', 'details': {}})

    new_active = data.active if (data is not None and data.active is not None) else active
    if new_active is not None:
        if target.id == user.id and not new_active:
            raise HTTPException(409, detail={'code': 'CONFLICT', 'message': 'You cannot deactivate your own account.', 'details': {}})
        target.active = new_active

    if data is not None:
        if data.name is not None:
            target.name = data.name.strip()
        if data.office_id is not None and target.role == 'staff':
            target.office_id = data.office_id
        if data.password is not None:
            _validate_password_strength(data.password)
            target.password_hash = hash_password(data.password)

    if new_active is None and (data is None or (data.name is None and data.office_id is None and data.password is None)):
        raise HTTPException(422, detail={'code': 'VALIDATION_ERROR', 'message': 'No update fields provided.'})

    db.commit()
    db.refresh(target)
    _log_activity(db, user, 'update_user', f'{user.name} updated account for {target.name} ({target.role}).', 'user', target.id)
    return ok({'user': user_json(target), 'message': 'User updated successfully.'})

def _set_citizen_access(user_id: int, grant: bool, reason: Optional[str], admin_user: User, db: Session):
    require_role(admin_user, 'admin')
    target = db.get(User, user_id)
    if not target:
        raise HTTPException(404, detail={'code': 'NOT_FOUND', 'message': 'User not found.', 'details': {}})
    if target.role != 'citizen':
        raise HTTPException(400, detail={'code': 'CITIZEN_ONLY', 'message': 'Grant and revoke access applies to citizen accounts only.', 'details': {}})

    target.is_active = grant
    target.active = grant
    clean_reason = (reason or '').strip() or None
    db.add(UserAccessLog(
        target_user_id=target.id,
        changed_by_id=admin_user.id,
        action='grant' if grant else 'revoke',
        reason=clean_reason,
    ))
    db.commit()
    db.refresh(target)
    verb = 'granted' if grant else 'revoked'
    _log_activity(db, admin_user, f'{verb}_citizen_access', f'{admin_user.name} {verb} access for citizen {target.name}.', 'user', target.id)
    return ok({
        'user': user_json(target),
        'message': f'Access {verb} for {target.name}.',
    })

@app.post('/api/admin/users/{user_id}/revoke')
def revoke_citizen_access(
    user_id: int,
    data: Optional[UserAccessActionIn] = None,
    user: User = Depends(current_user),
    db: Session = Depends(get_db),
):
    return _set_citizen_access(user_id, False, data.reason if data else None, user, db)

@app.post('/api/admin/users/{user_id}/grant')
def grant_citizen_access(
    user_id: int,
    data: Optional[UserAccessActionIn] = None,
    user: User = Depends(current_user),
    db: Session = Depends(get_db),
):
    return _set_citizen_access(user_id, True, data.reason if data else None, user, db)

@app.delete('/api/admin/users/{user_id}')
def delete_staff_user(user_id: int, user: User = Depends(current_user), db: Session = Depends(get_db)):
    require_role(user, 'admin')
    target = db.get(User, user_id)
    if not target:
        raise HTTPException(404, detail={'code': 'NOT_FOUND', 'message': 'User not found.'})
    if target.id == user.id:
        raise HTTPException(409, detail={'code': 'CONFLICT', 'message': 'You cannot delete your own account.'})
    if target.role != 'staff':
        raise HTTPException(403, detail={'code': 'FORBIDDEN', 'message': 'Only staff accounts can be deleted here.'})
    name = target.name
    # Retain complaint, response, and audit history. FKs intentionally protect
    # these records, so staff removal is a soft deactivation.
    target.active = False
    target.is_active = False
    db.commit()
    _log_activity(db, user, 'delete_staff', f'{user.name} deactivated staff account {name}.', 'user', user_id)
    return ok({'message': f'Staff account "{name}" was deactivated.'})

@app.get('/api/admin/activity-logs')
def get_activity_logs(
    role: Optional[str] = None,
    actor_id: Optional[int] = None,
    search: Optional[str] = None,
    limit: int = 200,
    user: User = Depends(current_user),
    db: Session = Depends(get_db),
):
    """Admin-only activity log showing what citizens, staff, and admins are doing."""
    require_role(user, 'admin')
    q = select(ActivityLog)
    if role and role in ('citizen', 'staff', 'admin', 'system'):
        q = q.where(ActivityLog.actor_role == role)
    if actor_id is not None:
        q = q.where(ActivityLog.actor_id == actor_id)
    if search and search.strip():
        pat = f'%{search.strip()}%'
        q = q.where((ActivityLog.actor_name.ilike(pat)) | (ActivityLog.summary.ilike(pat)))
    rows = list(db.scalars(q.order_by(ActivityLog.created_at.desc()).limit(min(limit, 500))))
    return ok({'items': [
        {
            'id': r.id,
            'actor_id': r.actor_id,
            'actor_name': r.actor_name,
            'actor_role': r.actor_role,
            'action': r.action,
            'summary': r.summary,
            'target_type': r.target_type,
            'target_id': r.target_id,
            'created_at': iso(r.created_at),
        }
        for r in rows
    ]})

# ─── Admin: Offices ───────────────────────────────────────────────────────────

@app.get('/api/admin/offices')
def admin_offices(user: User = Depends(current_user), db: Session = Depends(get_db)):
    require_role(user, 'admin')
    names = {1: 'City Engineering Office', 2: 'City Health Office', 3: 'City Environment and Natural Resources Office', 4: 'City Social Welfare and Development Office', 5: 'City Disaster Risk Reduction and Management Office', 6: 'City Public Safety Office', 7: "City Mayor's Office (General Concerns)"}
    items = []
    for oid, name in names.items():
        total = db.scalar(select(func.count()).select_from(ComplaintRow).where(ComplaintRow.office_id == oid)) or 0
        opened = db.scalar(select(func.count()).select_from(ComplaintRow).where(ComplaintRow.office_id == oid, ComplaintRow.status.notin_(['resolved', 'closed']))) or 0
        staff = db.scalar(select(func.count()).select_from(User).where(User.office_id == oid, User.role == 'staff')) or 0
        items.append({'id': oid, 'name': name, 'staff_count': staff, 'open_count': opened, 'total_count': total})
    return ok({'items': items})

# ─── Notifications ────────────────────────────────────────────────────────────

def _sanitize_citizen_notification_text(text: str) -> str:
    """Remove any complaint reference numbers (e.g. #17, Complaint 17, Ref 17, CS-0017) for citizens."""
    if not text:
        return text
    cleaned = re.sub(r'(?i)\b(?:complaint|ref(?:erence)?|no\.?|id)\s*(?:#|:)?\s*\d+\b', 'your complaint', text)
    cleaned = re.sub(r'\bCS-\d+\b', 'your complaint', cleaned, flags=re.IGNORECASE)
    cleaned = re.sub(r'\s*#\d+\b', '', cleaned)
    return re.sub(r'\s{2,}', ' ', cleaned).strip()

@app.get('/api/notifications')
def notifications(user: User = Depends(current_user), db: Session = Depends(get_db)):
    """Return persistent notifications for the current user, newest first."""
    rows = list(db.scalars(
        select(Notification)
        .where(Notification.user_id == user.id)
        .order_by(Notification.created_at.desc())
        .limit(100)
    ))
    is_citizen = (user.role == 'citizen')
    items = [
        {
            'id': n.id,
            'text': _sanitize_citizen_notification_text(n.text) if is_citizen else n.text,
            'type': n.type,
            'complaint_id': n.complaint_id,
            'at': iso(n.created_at),
            'is_read': n.is_read,
        }
        for n in rows
    ]
    return ok({'items': items})

@app.patch('/api/notifications/read')
def mark_notifications_read(user: User = Depends(current_user), db: Session = Depends(get_db)):
    """Mark all of this user's notifications as read."""
    unread = list(db.scalars(
        select(Notification).where(Notification.user_id == user.id, Notification.is_read == False)
    ))
    for n in unread:
        n.is_read = True
    db.commit()
    return ok({'message': f'{len(unread)} notifications marked as read.'})

app.include_router(
    build_review_router(
        get_db=get_db,
        current_user=current_user,
        require_role=require_role,
        ComplaintRow=ComplaintRow,
        ComplaintOffice=ComplaintOffice,
        ComplaintResponse=ComplaintResponse,
        ClassificationCorrection=ClassificationCorrection,
        complaint_json=complaint_json,
        ml_classifier=ml_classifier,
        log_activity=_log_activity,
        notify_new_complaint=_notify_new_complaint,
        notify_status_change=_notify_status_change,
        office_names=_OFFICE_NAMES,
    )
)

# ─── Announcements & Promotions ───────────────────────────────────────────────

def _announcement_json(a: Announcement) -> dict:
    return {
        'id': a.id,
        'title': a.title,
        'content': a.content,
        'category': a.category,
        'status': a.status,
        'is_active': a.is_active,
        'created_by_id': a.created_by_id,
        'created_by_name': a.created_by_name,
        'created_by_role': a.created_by_role,
        'reviewed_by_name': a.reviewed_by_name,
        'created_at': iso(a.created_at),
    }

@app.get('/api/announcements/public')
def public_announcements(db: Session = Depends(get_db)):
    """Public endpoint for Login page slideshow & citizen login popup."""
    rows = list(db.scalars(
        select(Announcement)
        .where(Announcement.status == 'approved', Announcement.is_active == True)
        .order_by(Announcement.created_at.desc())
    ))
    return ok({'items': [_announcement_json(a) for a in rows]})

@app.get('/api/announcements')
def list_announcements(user: User = Depends(current_user), db: Session = Depends(get_db)):
    require_role(user, 'admin', 'staff')
    q = select(Announcement)
    if user.role == 'staff':
        q = q.where((Announcement.created_by_id == user.id) | (Announcement.status == 'approved'))
    rows = list(db.scalars(q.order_by(Announcement.created_at.desc())))
    return ok({'items': [_announcement_json(a) for a in rows]})

@app.post('/api/announcements')
def create_announcement(data: AnnouncementIn, user: User = Depends(current_user), db: Session = Depends(get_db)):
    require_role(user, 'admin', 'staff')
    is_admin = user.role == 'admin'
    ann = Announcement(
        title=data.title.strip(),
        content=data.content.strip(),
        category=data.category.strip() or 'Announcement',
        status='approved' if is_admin else 'pending',
        is_active=True,
        created_by_id=user.id,
        created_by_name=user.name,
        created_by_role=user.role,
        reviewed_by_name=user.name if is_admin else None,
    )
    db.add(ann)
    db.commit()
    db.refresh(ann)

    if not is_admin:
        admins = list(db.scalars(select(User).where(User.role == 'admin', User.active == True)))
        for adm in admins:
            _push_notification(
                db, adm.id, None, 'announcement_request',
                f'Staff {user.name} requested an announcement: "{ann.title[:60]}"'
            )
        db.commit()
        _log_activity(db, user, 'request_announcement', f'{user.name} requested announcement "{ann.title}".', 'announcement', ann.id)
    else:
        _log_activity(db, user, 'create_announcement', f'{user.name} published announcement "{ann.title}".', 'announcement', ann.id)

    return ok({'item': _announcement_json(ann), 'message': 'Published!' if is_admin else 'Request sent to Admin for approval.'})

@app.patch('/api/announcements/{ann_id}')
def update_announcement(ann_id: int, data: AnnouncementUpdateIn, user: User = Depends(current_user), db: Session = Depends(get_db)):
    require_role(user, 'admin')
    ann = db.get(Announcement, ann_id)
    if not ann:
        raise HTTPException(404, detail={'code': 'NOT_FOUND', 'message': 'Announcement not found.'})

    old_status = ann.status
    if data.title is not None: ann.title = data.title.strip()
    if data.content is not None: ann.content = data.content.strip()
    if data.category is not None: ann.category = data.category.strip()
    if data.is_active is not None: ann.is_active = data.is_active
    if data.status is not None and data.status in ('approved', 'rejected', 'pending'):
        ann.status = data.status
        ann.reviewed_by_name = user.name

    db.commit()
    db.refresh(ann)

    if data.status and data.status != old_status and ann.created_by_role == 'staff':
        _push_notification(
            db, ann.created_by_id, None, 'announcement_review',
            f'Your announcement request "{ann.title[:50]}" was {ann.status} by {user.name}.'
        )
        db.commit()

    _log_activity(db, user, 'update_announcement', f'{user.name} updated announcement #{ann.id} ({ann.status}).', 'announcement', ann.id)
    return ok({'item': _announcement_json(ann)})

@app.delete('/api/announcements/{ann_id}')
def delete_announcement(ann_id: int, user: User = Depends(current_user), db: Session = Depends(get_db)):
    require_role(user, 'admin', 'staff')
    ann = db.get(Announcement, ann_id)
    if not ann:
        raise HTTPException(404, detail={'code': 'NOT_FOUND', 'message': 'Announcement not found.'})
    if user.role == 'staff' and (ann.created_by_id != user.id or ann.status != 'pending'):
        raise HTTPException(403, detail={'code': 'FORBIDDEN', 'message': 'You can only delete your own pending requests.'})
    db.delete(ann)
    db.commit()
    _log_activity(db, user, 'delete_announcement', f'{user.name} deleted announcement #{ann_id}.', 'announcement', ann_id)
    return ok({'message': 'Announcement deleted.'})

