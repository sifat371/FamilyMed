from typing import Annotated
from uuid import UUID

from fastapi import APIRouter, Depends, File, Form, Response, UploadFile, status
from sqlalchemy.ext.asyncio import AsyncSession

from app.common.auth import get_current_user
from app.db import get_db_session
from app.medications.schemas import MemberMedicationResponse
from app.prescriptions import service
from app.prescriptions.cloud import CloudExtractor, get_cloud_extractor
from app.prescriptions.schemas import (
    CapabilitiesResponse,
    ConfirmExtractionRequest,
    ConfirmExtractionResponse,
    ExtractionResponse,
    ExtractRequest,
    PrescriptionDetailResponse,
    PrescriptionResponse,
    SelectCandidateRequest,
    WaitingPrescription,
)
from app.users.models import User

router = APIRouter(tags=["prescriptions"])
DbSession = Annotated[AsyncSession, Depends(get_db_session)]
CurrentUser = Annotated[User, Depends(get_current_user)]
Extractor = Annotated[CloudExtractor | None, Depends(get_cloud_extractor)]


def _prescription_response(prescription, medicine_count: int) -> PrescriptionResponse:
    return PrescriptionResponse(
        id=prescription.id,
        family_member_id=prescription.family_member_id,
        status=prescription.status,
        prescription_date=prescription.prescription_date,
        doctor_name=prescription.doctor_name,
        facility_name=prescription.facility_name,
        engine=prescription.engine,
        created_at=prescription.created_at,
        medicine_count=medicine_count,
    )


def _detail_response(detail: dict) -> PrescriptionDetailResponse:
    base = _prescription_response(detail["prescription"], detail["count"])
    return PrescriptionDetailResponse(
        **base.model_dump(),
        ahead=detail["ahead"],
        extractions=[
            ExtractionResponse.model_validate(item, from_attributes=True)
            for item in detail["extractions"]
        ],
    )


def _extraction_response(extraction) -> ExtractionResponse:
    return ExtractionResponse.model_validate(extraction, from_attributes=True)


@router.get("/capabilities", response_model=CapabilitiesResponse)
async def capabilities(_current_user: CurrentUser) -> CapabilitiesResponse:
    return CapabilitiesResponse(cloud_extraction=get_cloud_extractor() is not None)


@router.post(
    "/family-members/{member_id}/prescriptions",
    response_model=PrescriptionResponse,
    status_code=status.HTTP_201_CREATED,
)
async def upload_prescription(
    member_id: UUID,
    session: DbSession,
    current_user: CurrentUser,
    creation_id: Annotated[UUID, Form()],
    image: Annotated[UploadFile, File()],
) -> PrescriptionResponse:
    prescription = await service.upload_prescription(
        session, current_user.id, member_id, creation_id, image
    )
    return _prescription_response(prescription, 0)


@router.get(
    "/family-members/{member_id}/prescriptions",
    response_model=list[PrescriptionResponse],
)
async def list_prescriptions(
    member_id: UUID,
    session: DbSession,
    current_user: CurrentUser,
) -> list[PrescriptionResponse]:
    prescriptions, counts = await service.list_prescriptions(session, current_user.id, member_id)
    return [_prescription_response(item, counts.get(item.id, 0)) for item in prescriptions]


# Before the route below, which would take "waiting" for an id.
@router.get("/prescriptions/waiting", response_model=list[WaitingPrescription])
async def waiting_prescriptions(
    session: DbSession, current_user: CurrentUser
) -> list[WaitingPrescription]:
    return [
        WaitingPrescription(
            id=item.id,
            family_member_id=item.family_member_id,
            family_member_name=name,
            status=item.status,
        )
        for item, name in await service.list_waiting(session, current_user.id)
    ]


@router.get("/prescriptions/{prescription_id}", response_model=PrescriptionDetailResponse)
async def get_prescription(
    prescription_id: UUID,
    session: DbSession,
    current_user: CurrentUser,
) -> PrescriptionDetailResponse:
    detail = await service.get_prescription_detail(session, current_user.id, prescription_id)
    return _detail_response(detail)


@router.get(
    "/prescriptions/{prescription_id}/image",
    response_class=Response,
    responses={200: {"content": {"image/jpeg": {}}}},
)
async def get_prescription_image(
    prescription_id: UUID,
    session: DbSession,
    current_user: CurrentUser,
) -> Response:
    content = await service.get_prescription_image(session, current_user.id, prescription_id)
    return Response(
        content=content,
        media_type="image/jpeg",
        headers={"Cache-Control": "private, no-store"},
    )


@router.delete("/prescriptions/{prescription_id}", status_code=status.HTTP_204_NO_CONTENT)
async def delete_prescription(
    prescription_id: UUID,
    session: DbSession,
    current_user: CurrentUser,
) -> Response:
    await service.delete_prescription(session, current_user.id, prescription_id)
    return Response(status_code=status.HTTP_204_NO_CONTENT)


@router.post(
    "/prescriptions/{prescription_id}/extract",
    response_model=PrescriptionDetailResponse,
)
async def extract_prescription(
    prescription_id: UUID,
    payload: ExtractRequest,
    session: DbSession,
    current_user: CurrentUser,
    extractor: Extractor,
) -> PrescriptionDetailResponse:
    detail = await service.extract_prescription(
        session,
        current_user.id,
        prescription_id,
        payload,
        extractor=extractor,
    )
    return _detail_response(detail)


@router.post("/extractions/{extraction_id}/select", response_model=ExtractionResponse)
async def select_extraction_candidate(
    extraction_id: UUID,
    payload: SelectCandidateRequest,
    session: DbSession,
    current_user: CurrentUser,
) -> ExtractionResponse:
    extraction = await service.select_candidate(
        session, current_user.id, extraction_id, payload.candidate_id
    )
    return _extraction_response(extraction)


@router.post("/extractions/{extraction_id}/confirm", response_model=ConfirmExtractionResponse)
async def confirm_extraction(
    extraction_id: UUID,
    payload: ConfirmExtractionRequest,
    session: DbSession,
    current_user: CurrentUser,
) -> ConfirmExtractionResponse:
    extraction, medication = await service.confirm_extraction(
        session, current_user.id, extraction_id, payload
    )
    return ConfirmExtractionResponse(
        extraction=_extraction_response(extraction),
        medication=MemberMedicationResponse.model_validate(medication, from_attributes=True),
    )


@router.post("/extractions/{extraction_id}/reject", response_model=ExtractionResponse)
async def reject_extraction(
    extraction_id: UUID,
    session: DbSession,
    current_user: CurrentUser,
) -> ExtractionResponse:
    extraction = await service.reject_extraction(session, current_user.id, extraction_id)
    return _extraction_response(extraction)
