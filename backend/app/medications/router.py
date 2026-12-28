from typing import Annotated
from uuid import UUID

from fastapi import APIRouter, Depends, Query, status
from sqlalchemy.ext.asyncio import AsyncSession

from app.common.auth import get_current_user
from app.db import get_db_session
from app.medications.models import MemberMedication
from app.medications.schemas import (
    ManualMedicationCreate,
    ManualMedicationUpdate,
    MedicineSearchItem,
    MemberMedicationResponse,
    RunningLowItem,
    StockCount,
)
from app.medications.service import (
    create_manual_medication,
    end_medication,
    get_medication,
    list_for_member,
    pause_medication,
    resume_medication,
    search_medicines,
    update_medication,
)
from app.medications.stock import count_stock, forget_stock, running_low, stock_of
from app.users.models import User

router = APIRouter(tags=["medications"])
DbSession = Annotated[AsyncSession, Depends(get_db_session)]
CurrentUser = Annotated[User, Depends(get_current_user)]


async def _responses(
    session: AsyncSession, medications: list[MemberMedication]
) -> list[MemberMedicationResponse]:
    stock = await stock_of(session, medications)
    responses = [MemberMedicationResponse.model_validate(item) for item in medications]
    for response in responses:
        response.stock = stock.get(response.id)
    return responses


async def _response(
    session: AsyncSession, medication: MemberMedication
) -> MemberMedicationResponse:
    return (await _responses(session, [medication]))[0]


@router.get("/medicines/search", response_model=list[MedicineSearchItem])
async def search_medicine_list(
    session: DbSession,
    current_user: CurrentUser,
    q: Annotated[str, Query(min_length=2, max_length=80)],
    limit: Annotated[int, Query(ge=1, le=20)] = 10,
) -> list[MedicineSearchItem]:
    medicines = await search_medicines(session, q, limit)
    return [MedicineSearchItem.model_validate(item, from_attributes=True) for item in medicines]


@router.get(
    "/family-members/{member_id}/medications",
    response_model=list[MemberMedicationResponse],
)
async def list_medications(
    member_id: UUID,
    session: DbSession,
    current_user: CurrentUser,
) -> list[MemberMedicationResponse]:
    medications = await list_for_member(session, current_user.id, member_id)
    return await _responses(session, medications)


@router.post(
    "/family-members/{member_id}/medications",
    response_model=MemberMedicationResponse,
    status_code=status.HTTP_201_CREATED,
)
async def create_medication(
    member_id: UUID,
    payload: ManualMedicationCreate,
    session: DbSession,
    current_user: CurrentUser,
) -> MemberMedicationResponse:
    medication = await create_manual_medication(
        session,
        current_user.id,
        member_id,
        payload,
    )
    return await _response(session, medication)


@router.get(
    "/member-medications/{medication_id}",
    response_model=MemberMedicationResponse,
)
async def get_member_medication(
    medication_id: UUID,
    session: DbSession,
    current_user: CurrentUser,
) -> MemberMedicationResponse:
    medication = await get_medication(session, current_user.id, medication_id)
    return await _response(session, medication)


@router.patch(
    "/member-medications/{medication_id}",
    response_model=MemberMedicationResponse,
)
async def patch_member_medication(
    medication_id: UUID,
    payload: ManualMedicationUpdate,
    session: DbSession,
    current_user: CurrentUser,
) -> MemberMedicationResponse:
    medication = await update_medication(
        session,
        current_user.id,
        medication_id,
        payload,
    )
    return await _response(session, medication)


@router.post(
    "/member-medications/{medication_id}/pause",
    response_model=MemberMedicationResponse,
)
async def pause_member_medication(
    medication_id: UUID,
    session: DbSession,
    current_user: CurrentUser,
) -> MemberMedicationResponse:
    medication = await pause_medication(session, current_user.id, medication_id)
    return await _response(session, medication)


@router.post(
    "/member-medications/{medication_id}/resume",
    response_model=MemberMedicationResponse,
)
async def resume_member_medication(
    medication_id: UUID,
    session: DbSession,
    current_user: CurrentUser,
) -> MemberMedicationResponse:
    medication = await resume_medication(session, current_user.id, medication_id)
    return await _response(session, medication)


@router.post(
    "/member-medications/{medication_id}/end",
    response_model=MemberMedicationResponse,
)
async def end_member_medication(
    medication_id: UUID,
    session: DbSession,
    current_user: CurrentUser,
) -> MemberMedicationResponse:
    medication = await end_medication(session, current_user.id, medication_id)
    return await _response(session, medication)


@router.put(
    "/member-medications/{medication_id}/stock",
    response_model=MemberMedicationResponse,
)
async def put_stock(
    medication_id: UUID,
    payload: StockCount,
    session: DbSession,
    current_user: CurrentUser,
) -> MemberMedicationResponse:
    medication = await count_stock(
        session, current_user.id, medication_id, payload.quantity, payload.unit
    )
    return await _response(session, medication)


@router.delete(
    "/member-medications/{medication_id}/stock",
    response_model=MemberMedicationResponse,
)
async def delete_stock(
    medication_id: UUID,
    session: DbSession,
    current_user: CurrentUser,
) -> MemberMedicationResponse:
    medication = await forget_stock(session, current_user.id, medication_id)
    return await _response(session, medication)


@router.get("/running-low", response_model=list[RunningLowItem])
async def list_running_low(
    session: DbSession,
    current_user: CurrentUser,
) -> list[RunningLowItem]:
    return await running_low(session, current_user.id)
