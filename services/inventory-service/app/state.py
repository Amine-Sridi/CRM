"""Cache des résultats de traitement dans le State Store Dapr (Redis).

Le service ne connaît que l'API HTTP de Dapr : remplacer Redis se fait dans le composant YAML.
PostgreSQL reste la source de vérité ; une panne du State Store ralentit la lecture sans la bloquer.
"""

import logging
from uuid import UUID

import httpx

from .config import Settings
from .metrics import PROCESSING_ERRORS
from .schemas import ProcessingResult

log = logging.getLogger(__name__)


class StateStore:
    def __init__(self, settings: Settings, transport: httpx.BaseTransport | None = None) -> None:
        self._path = f"/v1.0/state/{settings.state_store}"
        self._ttl = str(settings.state_ttl_seconds)
        self._client = httpx.Client(base_url=settings.dapr_url, timeout=1.0, transport=transport)

    @staticmethod
    def _key(order_id: UUID) -> str:
        return f"order-{order_id}"

    def save(self, result: ProcessingResult) -> None:
        item = {
            "key": self._key(result.orderId),
            "value": result.model_dump(mode="json"),
            "metadata": {"ttlInSeconds": self._ttl},
        }
        try:
            self._client.post(self._path, json=[item]).raise_for_status()
        except httpx.HTTPError as error:
            self._report("sauvegarde", result.orderId, error)

    def get(self, order_id: UUID) -> ProcessingResult | None:
        try:
            response = self._client.get(f"{self._path}/{self._key(order_id)}")
            response.raise_for_status()
        except httpx.HTTPError as error:
            self._report("lecture", order_id, error)
            return None
        # Dapr répond 204 sans corps quand la clé n'existe pas.
        if response.status_code == httpx.codes.NO_CONTENT or not response.content:
            return None
        return ProcessingResult.model_validate_json(response.content)

    def close(self) -> None:
        self._client.close()

    @staticmethod
    def _report(action: str, order_id: UUID, error: httpx.HTTPError) -> None:
        PROCESSING_ERRORS.labels("state_store").inc()
        log.warning(
            "State Store indisponible", extra={"action": action, "orderId": order_id, "cause": str(error)}
        )
