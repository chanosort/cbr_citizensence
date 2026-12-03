"""
Service and repository helpers for multi-office routing, per-office responses,
flagged complaint review, and supervised classification corrections.
"""

from __future__ import annotations

from datetime import datetime, timezone
from typing import Dict, List, Optional

from sqlalchemy import DateTime, ForeignKey, Integer, String, Text, UniqueConstraint, select
from sqlalchemy.orm import Mapped, Session, mapped_column


def create_routing_models(Base):
    """Register multi-office & feedback-loop tables on the existing SQLAlchemy Base."""

    class ComplaintOffice(Base):
        __tablename__ = 'complaint_offices_tbl'
        __table_args__ = (UniqueConstraint('complaint_id', 'office_id', name='uq_complaint_offices_pair'),)
        id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
        complaint_id: Mapped[int] = mapped_column(
            Integer, ForeignKey('complaints_tbl.complaint_id', ondelete='CASCADE'), index=True
        )
        office_id: Mapped[int] = mapped_column(
            Integer, ForeignKey('citizensense_offices_tbl.id', ondelete='RESTRICT'), index=True
        )
        status: Mapped[str] = mapped_column(String(30), default='pending')
        updated_at: Mapped[datetime] = mapped_column(
            DateTime(timezone=True), default=lambda: datetime.now(timezone.utc)
        )

    class ComplaintResponse(Base):
        __tablename__ = 'complaint_responses_tbl'
        id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
        complaint_id: Mapped[int] = mapped_column(
            Integer, ForeignKey('complaints_tbl.complaint_id', ondelete='CASCADE'), index=True
        )
        office_id: Mapped[int] = mapped_column(
            Integer, ForeignKey('citizensense_offices_tbl.id', ondelete='RESTRICT'), index=True
        )
        staff_id: Mapped[Optional[int]] = mapped_column(
            ForeignKey('citizensense_users_tbl.id', ondelete='SET NULL'), nullable=True
        )
        message: Mapped[str] = mapped_column(Text)
        created_at: Mapped[datetime] = mapped_column(
            DateTime(timezone=True), default=lambda: datetime.now(timezone.utc)
        )

    class ClassificationCorrection(Base):
        __tablename__ = 'classification_corrections_tbl'
        id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
        complaint_id: Mapped[int] = mapped_column(
            Integer, ForeignKey('complaints_tbl.complaint_id', ondelete='CASCADE'), index=True
        )
        corrected_by_id: Mapped[Optional[int]] = mapped_column(
            ForeignKey('citizensense_users_tbl.id', ondelete='SET NULL'), nullable=True
        )
        old_category_id: Mapped[Optional[int]] = mapped_column(
            Integer, ForeignKey('categories_tbl.category_id', ondelete='SET NULL'), nullable=True
        )
        new_category_id: Mapped[Optional[int]] = mapped_column(
            Integer, ForeignKey('categories_tbl.category_id', ondelete='SET NULL'), nullable=True
        )
        old_office_id: Mapped[Optional[int]] = mapped_column(
            Integer, ForeignKey('citizensense_offices_tbl.id', ondelete='SET NULL'), nullable=True
        )
        new_office_id: Mapped[Optional[int]] = mapped_column(
            Integer, ForeignKey('citizensense_offices_tbl.id', ondelete='SET NULL'), nullable=True
        )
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
    target_office_status: Optional[str] = None,
    preserve_overall_status: bool = False,
) -> tuple[bool, int, int]:
    """
    Record an office's response and update complaint_offices_tbl.
    For multi-office complaints (including legacy rows using only office_id /
    co_office_ids), the overall complaint status transitions to 'reviewed' or
    'resolved' ONLY when ALL assigned offices have reached that state.
    Until then, the previous overall complaint.status is preserved.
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
        # Ensure legacy complaint (office_id + co_office_ids) has junction rows before evaluating completion
        co_ids = [int(x) for x in (complaint.co_office_ids or '').split(',') if x.strip().isdigit()]
        all_ids = list(dict.fromkeys([complaint.office_id or 1] + co_ids))
        if office_id not in all_ids:
            all_ids.append(office_id)
        for oid in all_ids:
            row = ComplaintOffice(complaint_id=complaint.id, office_id=oid, status='pending')
            db.add(row)
            office_rows.append(row)

    new_office_status = target_office_status or ('resolved' if mark_office_resolved else 'in_progress')
    now = datetime.now(timezone.utc)
    for row in office_rows:
        if row.office_id == office_id:
            row.status = new_office_status
            row.updated_at = now

    resolved_count = sum(1 for r in office_rows if r.status in ('resolved', 'closed'))
    reviewed_count = sum(1 for r in office_rows if r.status in ('reviewed', 'resolved', 'closed'))
    active_count = sum(1 for r in office_rows if r.status in ('in_progress', 'reviewed', 'resolved', 'closed'))
    total_offices = len(office_rows)
    all_resolved = total_offices > 0 and resolved_count == total_offices
    all_reviewed = total_offices > 0 and reviewed_count == total_offices

    if not preserve_overall_status:
        if all_resolved:
            complaint.status = 'resolved'
            complaint.status_id = 3
            complaint.date_resolved = now
        elif new_office_status == 'reviewed' and all_reviewed:
            complaint.status = 'reviewed'
            complaint.status_id = 2
        elif active_count > 0 and complaint.status != 'closed':
            complaint.status = 'in_progress'
            complaint.status_id = 2

    db.commit()
    return all_resolved, resolved_count, total_offices
