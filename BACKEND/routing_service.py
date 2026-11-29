"""
Service and repository helpers for multi-office routing, per-office responses,
flagged complaint review, and supervised classification corrections.
"""

from __future__ import annotations

from datetime import datetime, timezone
from typing import Dict, List, Optional

from sqlalchemy import DateTime, Integer, String, Text, UniqueConstraint, select
from sqlalchemy.orm import Mapped, Session, mapped_column


def create_routing_models(Base):
    """Register multi-office & feedback-loop tables on the existing SQLAlchemy Base."""

    class ComplaintOffice(Base):
        __tablename__ = 'complaint_offices_tbl'
        __table_args__ = (UniqueConstraint('complaint_id', 'office_id', name='uq_complaint_offices_pair'),)
        id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
        complaint_id: Mapped[int] = mapped_column(Integer, index=True)
        office_id: Mapped[int] = mapped_column(Integer, index=True)
        status: Mapped[str] = mapped_column(String(30), default='pending')
        updated_at: Mapped[datetime] = mapped_column(
            DateTime(timezone=True), default=lambda: datetime.now(timezone.utc)
        )

    class ComplaintResponse(Base):
        __tablename__ = 'complaint_responses_tbl'
        id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
        complaint_id: Mapped[int] = mapped_column(Integer, index=True)
        office_id: Mapped[int] = mapped_column(Integer, index=True)
        staff_id: Mapped[Optional[int]] = mapped_column(Integer, nullable=True)
        message: Mapped[str] = mapped_column(Text)
        created_at: Mapped[datetime] = mapped_column(
            DateTime(timezone=True), default=lambda: datetime.now(timezone.utc)
        )

    class ClassificationCorrection(Base):
        __tablename__ = 'classification_corrections_tbl'
        id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
        complaint_id: Mapped[int] = mapped_column(Integer, index=True)
        corrected_by_id: Mapped[int] = mapped_column(Integer)
        old_category_id: Mapped[Optional[int]] = mapped_column(Integer, nullable=True)
        new_category_id: Mapped[Optional[int]] = mapped_column(Integer, nullable=True)
        old_office_id: Mapped[Optional[int]] = mapped_column(Integer, nullable=True)
        new_office_id: Mapped[Optional[int]] = mapped_column(Integer, nullable=True)
        description: Mapped[str] = mapped_column(Text)
        created_at: Mapped[datetime] = mapped_column(
            DateTime(timezone=True), default=lambda: datetime.now(timezone.utc)
        )

    return ComplaintOffice, ComplaintResponse, ClassificationCorrection


def sync_complaint_offices(
    db: Session,
    ComplaintOffice,
    complaint_id: int,
    office_ids: List[int],
    initial_status: str = 'pending',
) -> List[int]:
    """Ensure complaint_offices_tbl has one row per assigned office_id."""
    unique_ids: List[int] = []
    for oid in office_ids:
        if oid and oid not in unique_ids:
            unique_ids.append(oid)

    existing = {
        row.office_id: row
        for row in db.scalars(
            select(ComplaintOffice).where(ComplaintOffice.complaint_id == complaint_id)
        )
    }
    for oid, row in existing.items():
        if oid not in unique_ids:
            db.delete(row)
    for oid in unique_ids:
        if oid not in existing:
            db.add(ComplaintOffice(
                complaint_id=complaint_id,
                office_id=oid,
                status=initial_status,
            ))
    db.commit()
    return unique_ids


def get_assigned_offices(db: Session, ComplaintOffice, complaint_id: int) -> List[dict]:
    rows = list(db.scalars(
        select(ComplaintOffice)
        .where(ComplaintOffice.complaint_id == complaint_id)
        .order_by(ComplaintOffice.id.asc())
    ))
    return [
        {
            'office_id': r.office_id,
            'status': r.status,
            'updated_at': r.updated_at.isoformat() if r.updated_at else None,
        }
        for r in rows
    ]


def get_office_responses(
    db: Session,
    ComplaintResponse,
    complaint_id: int,
    office_names: Dict[int, str],
) -> List[dict]:
    rows = list(db.scalars(
        select(ComplaintResponse)
        .where(ComplaintResponse.complaint_id == complaint_id)
        .order_by(ComplaintResponse.created_at.asc())
    ))
    return [
        {
            'id': r.id,
            'office_id': r.office_id,
            'staff_id': r.staff_id,
            'staff_name': office_names.get(r.office_id, f'Office {r.office_id}'),
            'message': r.message,
            'created_at': r.created_at.isoformat() if r.created_at else None,
        }
        for r in rows
    ]


def record_office_response(
    db: Session,
    ComplaintOffice,
    ComplaintResponse,
    complaint,
    office_id: int,
    staff_id: Optional[int],
    message: str,
    mark_office_resolved: bool = True,
) -> tuple[bool, int, int]:
    """
    Record an office's response and update complaint_offices_tbl.
    Complaint becomes 'resolved' ONLY when all assigned offices have responded.
    Returns (all_resolved, resolved_count, total_offices).
    """
    clean_msg = (message or '').strip()
    if clean_msg:
        db.add(ComplaintResponse(
            complaint_id=complaint.id,
            office_id=office_id,
            staff_id=staff_id,
            message=clean_msg,
        ))
        complaint.response_message = clean_msg

    office_rows = list(db.scalars(
        select(ComplaintOffice).where(ComplaintOffice.complaint_id == complaint.id)
    ))
    if not office_rows:
        # Ensure legacy complaint has junction rows before evaluating completion
        co_ids = [int(x) for x in (complaint.co_office_ids or '').split(',') if x.strip().isdigit()]
        all_ids = [complaint.office_id or 1] + [oid for oid in co_ids if oid != complaint.office_id]
        if office_id not in all_ids:
            all_ids.append(office_id)
        for oid in all_ids:
            row = ComplaintOffice(complaint_id=complaint.id, office_id=oid, status='pending')
            db.add(row)
            office_rows.append(row)

    now = datetime.now(timezone.utc)
    for row in office_rows:
        if row.office_id == office_id:
            row.status = 'resolved' if mark_office_resolved else 'in_progress'
            row.updated_at = now

    resolved_count = sum(1 for r in office_rows if r.status in ('resolved', 'closed'))
    total_offices = len(office_rows)
    all_resolved = total_offices > 0 and resolved_count == total_offices

    if all_resolved:
        complaint.status = 'resolved'
        complaint.status_id = 3
        complaint.date_resolved = now
    else:
        complaint.status = 'in_progress'
        complaint.status_id = 2

    db.commit()
    return all_resolved, resolved_count, total_offices
