import logging
from collections.abc import AsyncIterator
from contextlib import asynccontextmanager
from typing import Any
from uuid import UUID

import psycopg
from fastapi import FastAPI, HTTPException, Request, Response
from fastapi.responses import JSONResponse
from prometheus_client import CONTENT_TYPE_LATEST, generate_latest
from psycopg_pool import PoolTimeout
from pydantic import ValidationError

from . import logs
from .config import settings
from .metrics import (
    EVENTS_CONSUMED,
    ORDERS_PROCESSED,
    PROCESSING_DURATION,
    PROCESSING_ERRORS,
    UNITS_RESERVED,
)
from .repository import InventoryRepository
from .schemas import OrderCreated, ProcessingResult, StockItem
from .state import StateStore

log = logging.getLogger("inventory")

# Réponses attendues par Dapr : SUCCESS acquitte le message, DROP l'écarte vers la file d'erreurs.
SUCCESS = {"status": "SUCCESS"}
DROP = {"status": "DROP"}


@asynccontextmanager
async def lifespan(app: FastAPI) -> AsyncIterator[None]:
    logs.configure(settings.log_level)
    app.state.repository = InventoryRepository(settings)
    app.state.store = StateStore(settings)
    app.state.repository.start()
    yield
    app.state.store.close()
    app.state.repository.stop()


app = FastAPI(title="Inventory Service", version="1.0.0", lifespan=lifespan)


@app.exception_handler(psycopg.Error)
@app.exception_handler(PoolTimeout)
def database_unavailable(_: Request, error: Exception) -> JSONResponse:
    log.error("Base de données indisponible", extra={"cause": str(error)})
    return JSONResponse(status_code=503, content={"detail": "Base de données indisponible"})


@app.post("/events/orders", include_in_schema=False)
def on_order_created(event: dict[str, Any], request: Request) -> dict[str, str]:
    """Point d'entrée de l'abonnement Dapr `inventory-subscription`."""
    EVENTS_CONSUMED.inc()
    with PROCESSING_DURATION.time():
        try:
            order = OrderCreated.model_validate(event.get("data"))
        except ValidationError as error:
            # Réessayer un message invalide ne servirait à rien.
            PROCESSING_ERRORS.labels("invalid_event").inc()
            log.warning(
                "Événement invalide écarté",
                extra={"eventId": event.get("id"), "errors": error.error_count()},
            )
            return DROP
        try:
            result, is_new = request.app.state.repository.process(order)
        except (psycopg.Error, PoolTimeout):
            # La réponse 503 fait appliquer par Dapr la politique de nouvelles tentatives.
            PROCESSING_ERRORS.labels("database").inc()
            raise
        request.app.state.store.save(result)

    if is_new:
        ORDERS_PROCESSED.labels(result.status).inc()
        if result.status == "RESERVED":
            UNITS_RESERVED.labels(result.sku).inc(result.quantity)
    log.info(
        "Commande traitée" if is_new else "Relivraison ignorée",
        extra={"orderId": result.orderId, "status": result.status, "reason": result.reason},
    )
    return SUCCESS


@app.get("/api/inventory")
def list_inventory(request: Request) -> list[StockItem]:
    return request.app.state.repository.list_stock()


@app.get("/api/inventory/orders/{order_id}")
def get_processing(order_id: UUID, request: Request, response: Response) -> ProcessingResult:
    result = request.app.state.store.get(order_id)
    source = "state-store"
    if result is None:
        result = request.app.state.repository.find_result(order_id)
        source = "database"
        if result is None:
            raise HTTPException(status_code=404, detail="Commande non traitée")
        request.app.state.store.save(result)
    response.headers["X-Data-Source"] = source
    return result


@app.get("/health")
def health(request: Request) -> dict[str, str]:
    """Disponibilité : vérifie la base, sans laquelle le service ne peut rien traiter."""
    request.app.state.repository.ping()
    return {"status": "UP"}


@app.get("/health/live", include_in_schema=False)
def live() -> dict[str, str]:
    """Vivacité : ne dépend d'aucun composant externe, pour ne pas redémarrer un Pod sain."""
    return {"status": "UP"}


@app.get("/metrics", include_in_schema=False)
def metrics() -> Response:
    return Response(generate_latest(), media_type=CONTENT_TYPE_LATEST)
