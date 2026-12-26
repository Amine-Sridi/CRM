from datetime import datetime
from typing import Literal
from uuid import UUID

from pydantic import BaseModel, Field


class OrderCreated(BaseModel):
    """Charge utile de l'événement `order.created` (champ `data` du CloudEvent)."""

    orderId: UUID
    sku: str = Field(min_length=1, max_length=50)
    quantity: int = Field(ge=1, le=1000)


class StockItem(BaseModel):
    sku: str
    name: str
    available: int


class ProcessingResult(BaseModel):
    orderId: UUID
    sku: str
    quantity: int
    status: Literal["RESERVED", "REJECTED"]
    reason: str | None = None
    processedAt: datetime
