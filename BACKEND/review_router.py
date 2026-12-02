"""
FastAPI APIRouter for multi-office responses, flagged/needs-review complaint
moderation, and supervised classification corrections.
"""

from __future__ import annotations

from typing import List, Literal, Optional

from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel, Field
from sqlalchemy import select
from sqlalchemy.orm import Session

from routing_service import (
    get_assigned_offices,
    get_office_responses,
    record_office_response,
    sync_complaint_offices,
)


class FlagReviewIn(BaseModel):
    action: Literal['approve', 'reject']
    category_id: Optional[int] = Field(default=None, ge=1)
    office_ids: Optional[List[int]] = None
    note: Optional[str] = Field(default=None, max_length=500)


class FlagReviewOut(BaseModel):
    complaint_id: int
    flagged: bool
    needs_review: bool
    status: str
    assigned_offices: List[int]
    flag_reason: Optional[str] = None


class OfficeResponseIn(BaseModel):
    message: str = Field(min_length=2, max_length=2000)
    office_id: Optional[int] = Field(default=None, ge=1)
    resolved: bool = True


class OfficeResponseOut(BaseModel):
    complaint_id: int
    office_id: int
    complaint_status: str
    all_offices_resolved: bool
    resolved_count: int
    total_offices: int


class CorrectionIn(BaseModel):
    category_id: int = Field(ge=1)
    office_id: int = Field(ge=1)
    co_office_ids: Optional[List[int]] = None


class CorrectionOut(BaseModel):
    complaint_id: int
    category_id: int
    office_id: int
    assigned_offices: List[int]
    needs_review: bool


def build_review_router(
    *,
    get_db,
    current_user,
    require_role,
    ComplaintRow,
    ComplaintOffice,
    ComplaintResponse,
    ClassificationCorrection,
    complaint_json,
    ml_classifier,
    log_activity,
    notify_new_complaint,
    notify_status_change,
    office_names: dict,
) -> APIRouter:
    router = APIRouter(prefix='/api', tags=['routing-review'])

    @router.get('/admin/flagged-complaints')
    def list_flagged_complaints(user=Depends(current_user), db: Session = Depends(get_db)):
        require_role(user, 'admin')
        rows = list(db.scalars(
            select(ComplaintRow)
            .where((ComplaintRow.flagged == True) | (ComplaintRow.needs_review == True))
            .order_by(ComplaintRow.created_at.desc())
        ))
        items = []
        for c in rows:
            cj = complaint_json(c, db)
            cj['flagged'] = bool(c.flagged)
            cj['flag_reason'] = c.flag_reason
            cj['needs_review'] = bool(c.needs_review)
            cj['assigned_offices'] = get_assigned_offices(db, ComplaintOffice, c.id)
            items.append(cj)
        return {'data': {'items': items}}

    @router.post('/admin/flagged-complaints/{complaint_id}/review')
    def review_flagged_complaint(
        complaint_id: int,
        data: FlagReviewIn,
        user=Depends(current_user),
        db: Session = Depends(get_db),
    ):
        require_role(user, 'admin')
        c = db.get(ComplaintRow, complaint_id)
        if not c:
            raise HTTPException(404, detail={'code': 'NOT_FOUND', 'message': 'Complaint not found.', 'details': {}})

        if data.action == 'approve':
            c.flagged = True
            c.needs_review = False
            c.status = 'closed'
            c.status_id = 4
            if data.note and data.note.strip():
                c.flag_reason = data.note.strip()
            db.commit()
            log_activity(db, user, 'approve_flag', f'{user.name} confirmed flag on complaint #{c.id}.', 'complaint', c.id)
            out = FlagReviewOut(
                complaint_id=c.id,
                flagged=True,
                needs_review=False,
                status=c.status,
                assigned_offices=[],
                flag_reason=c.flag_reason,
            )
            return {'data': out.model_dump()}

        # Reject flag -> valid complaint; route normally
        c.flagged = False
        c.needs_review = False
        c.flag_reason = None
        if data.category_id:
            c.category_id = data.category_id
        nlp = ml_classifier.classify(c.description, c.category_id)
        target_offices = [oid for oid in (data.office_ids or nlp.get('assigned_offices') or [c.office_id or 7]) if oid]
        if not target_offices:
            target_offices = [c.office_id or 7]
        c.office_id = target_offices[0]
        c.co_office_ids = ','.join(str(o) for o in target_offices[1:])
        c.status = 'submitted'
        c.status_id = 1
        db.commit()
        sync_complaint_offices(db, ComplaintOffice, c.id, target_offices, initial_status='pending')
        notify_status_change(db, c, 'received', user)
        log_activity(db, user, 'reject_flag', f'{user.name} cleared flag on complaint #{c.id} and routed to offices {target_offices}.', 'complaint', c.id)

        out = FlagReviewOut(
            complaint_id=c.id,
            flagged=False,
            needs_review=False,
            status=c.status,
            assigned_offices=target_offices,
            flag_reason=None,
        )
        return {'data': out.model_dump()}

    @router.post('/complaints/{complaint_id}/respond')
    def respond_as_office(
        complaint_id: int,
        data: OfficeResponseIn,
        user=Depends(current_user),
        db: Session = Depends(get_db),
    ):
        require_role(user, 'staff', 'admin')
        c = db.get(ComplaintRow, complaint_id)
        if not c:
            raise HTTPException(404, detail={'code': 'NOT_FOUND', 'message': 'Complaint not found.', 'details': {}})

        assigned = get_assigned_offices(db, ComplaintOffice, c.id)
        assigned_ids = {a['office_id'] for a in assigned}
        if not assigned_ids:
            co_ids = [int(x) for x in (c.co_office_ids or '').split(',') if x.strip().isdigit()]
            assigned_ids = {c.office_id or 1} | set(co_ids)

        if user.role == 'staff':
            if not user.office_id or user.office_id not in assigned_ids:
                raise HTTPException(403, detail={'code': 'FORBIDDEN', 'message': 'Complaint is not assigned to your office.', 'details': {}})
            target_office = user.office_id
        else:
            target_office = data.office_id or (c.office_id or next(iter(assigned_ids), 1))
            if target_office not in assigned_ids:
                raise HTTPException(422, detail={
                    'code': 'VALIDATION_ERROR',
                    'message': 'Select an office assigned to this complaint.',
                    'details': {'office_id': 'Office is not assigned to this complaint.'},
                })

        message = data.message.strip()
        if len(message) < 10:
            raise HTTPException(422, detail={
                'code': 'VALIDATION_ERROR',
                'message': 'Please provide a useful progress update of at least 10 characters.',
                'details': {'message': 'Describe what your office is doing or what happens next.'},
            })

        all_resolved, resolved_cnt, total_cnt = record_office_response(
            db,
            ComplaintOffice,
            ComplaintResponse,
            c,
            office_id=target_office,
            staff_id=user.id,
            message=message,
            mark_office_resolved=data.resolved,
        )
        # Every office's update matters even when another office already moved
        # the overall complaint to In Progress.
        notify_status_change(db, c, c.status, user, target_office)
        log_activity(
            db,
            user,
            'office_response',
            f'{user.name} responded for {office_names.get(target_office, f"Office {target_office}")} on complaint #{c.id} ({resolved_cnt}/{total_cnt} offices resolved).',
            'complaint',
            c.id,
        )
        out = OfficeResponseOut(
            complaint_id=c.id,
            office_id=target_office,
            complaint_status=c.status or old_status or 'submitted',
            all_offices_resolved=all_resolved,
            resolved_count=resolved_cnt,
            total_offices=total_cnt,
        )
        return {'data': out.model_dump()}

    @router.patch('/complaints/{complaint_id}/reclassify')
    def reclassify_complaint(
        complaint_id: int,
        data: CorrectionIn,
        user=Depends(current_user),
        db: Session = Depends(get_db),
    ):
        require_role(user, 'staff', 'admin')
        c = db.get(ComplaintRow, complaint_id)
        if not c:
            raise HTTPException(404, detail={'code': 'NOT_FOUND', 'message': 'Complaint not found.', 'details': {}})

        old_cat = c.category_id
        old_off = c.office_id
        all_offices = [data.office_id] + [o for o in (data.co_office_ids or []) if o != data.office_id]

        c.category_id = data.category_id
        c.office_id = data.office_id
        c.co_office_ids = ','.join(str(o) for o in all_offices[1:])
        c.needs_review = False
        if c.status == 'needs_review':
            c.status = 'submitted'
            c.status_id = 1

        db.add(ClassificationCorrection(
            complaint_id=c.id,
            corrected_by_id=user.id,
            old_category_id=old_cat,
            new_category_id=data.category_id,
            old_office_id=old_off,
            new_office_id=data.office_id,
            description=c.description,
        ))
        db.commit()
        sync_complaint_offices(db, ComplaintOffice, c.id, all_offices, initial_status='pending')
        log_activity(
            db,
            user,
            'reclassify_complaint',
            f'{user.name} corrected complaint #{c.id} category ({old_cat}->{data.category_id}) and office ({old_off}->{data.office_id}).',
            'complaint',
            c.id,
        )
        out = CorrectionOut(
            complaint_id=c.id,
            category_id=c.category_id,
            office_id=c.office_id,
            assigned_offices=all_offices,
            needs_review=False,
        )
        return {'data': out.model_dump()}

    return router
