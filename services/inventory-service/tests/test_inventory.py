"""Tests sans infrastructure : base et State Store sont remplacés par des doublures en mémoire."""

from datetime import UTC, datetime
from uuid import uuid4

import httpx
import psycopg
import pytest
from fastapi.testclient import TestClient

from app.config import Settings
from app.main import app
from app.schemas import OrderCreated, ProcessingResult, StockItem
from app.state import StateStore


class FakeRepository:
    def __init__(self) -> None:
        self.stock = {"LAPTOP-01": 5}
        self.results: dict = {}
        self.down = False

    def _check(self) -> None:
        if self.down:
            raise psycopg.OperationalError("connexion refusée")

    def ping(self) -> None:
        self._check()

    def list_stock(self) -> list[StockItem]:
        self._check()
        return [StockItem(sku=s, name=s, available=n) for s, n in self.stock.items()]

    def find_result(self, order_id):
        return self.results.get(order_id)

    def process(self, event: OrderCreated):
        self._check()
        if event.orderId in self.results:
            return self.results[event.orderId], False
        ok = self.stock.get(event.sku, 0) >= event.quantity
        if ok:
            self.stock[event.sku] -= event.quantity
        result = ProcessingResult(
            orderId=event.orderId,
            sku=event.sku,
            quantity=event.quantity,
            status="RESERVED" if ok else "REJECTED",
            processedAt=datetime.now(UTC),
        )
        self.results[event.orderId] = result
        return result, True


class DaprStub:
    """Imite l'API State de Dapr au niveau HTTP."""

    def __init__(self) -> None:
        self.data: dict[str, object] = {}
        self.down = False

    def __call__(self, request: httpx.Request) -> httpx.Response:
        if self.down:
            raise httpx.ConnectError("sidecar arrêté", request=request)
        if request.method == "POST":
            import json

            for item in json.loads(request.content):
                self.data[item["key"]] = item["value"]
            return httpx.Response(204)
        value = self.data.get(request.url.path.rsplit("/", 1)[-1])
        return httpx.Response(204) if value is None else httpx.Response(200, json=value)


@pytest.fixture
def env():
    repository, dapr = FakeRepository(), DaprStub()
    app.state.repository = repository
    app.state.store = StateStore(Settings(), transport=httpx.MockTransport(dapr))
    # Sans gestionnaire de contexte, `lifespan` ne s'exécute pas : aucune base réelle n'est ouverte.
    yield TestClient(app, raise_server_exceptions=False), repository, dapr


def order_event(order_id, sku="LAPTOP-01", quantity=2):
    return {
        "id": "evt-1",
        "type": "order.created",
        "data": {"orderId": str(order_id), "sku": sku, "quantity": quantity},
    }


def test_evenement_reserve_le_stock_et_alimente_le_state_store(env):
    client, repository, dapr = env
    order_id = uuid4()

    assert client.post("/events/orders", json=order_event(order_id)).json() == {"status": "SUCCESS"}

    assert repository.stock["LAPTOP-01"] == 3
    assert f"order-{order_id}" in dapr.data
    response = client.get(f"/api/inventory/orders/{order_id}")
    assert response.json()["status"] == "RESERVED"
    assert response.headers["X-Data-Source"] == "state-store"


def test_une_relivraison_ne_decompte_pas_deux_fois(env):
    client, repository, _ = env
    event = order_event(uuid4())

    client.post("/events/orders", json=event)
    client.post("/events/orders", json=event)

    assert repository.stock["LAPTOP-01"] == 3


def test_stock_insuffisant_rejete_la_commande(env):
    client, _, _ = env
    order_id = uuid4()

    client.post("/events/orders", json=order_event(order_id, quantity=50))

    assert client.get(f"/api/inventory/orders/{order_id}").json()["status"] == "REJECTED"


@pytest.mark.parametrize("data", [None, {}, {"orderId": "x", "sku": "A", "quantity": 1}])
def test_evenement_invalide_est_ecarte(env, data):
    client, _, _ = env

    response = client.post("/events/orders", json={"id": "evt", "data": data})

    assert response.status_code == 200
    assert response.json() == {"status": "DROP"}


def test_panne_de_base_demande_une_nouvelle_tentative(env):
    client, repository, _ = env
    repository.down = True

    assert client.post("/events/orders", json=order_event(uuid4())).status_code == 503
    assert client.get("/health").status_code == 503
    assert client.get("/health/live").status_code == 200


def test_lecture_en_base_si_le_state_store_est_en_panne(env):
    client, _, dapr = env
    order_id = uuid4()
    dapr.down = True
    client.post("/events/orders", json=order_event(order_id))

    response = client.get(f"/api/inventory/orders/{order_id}")

    assert response.status_code == 200
    assert response.headers["X-Data-Source"] == "database"


def test_commande_inconnue(env):
    client, _, _ = env
    assert client.get(f"/api/inventory/orders/{uuid4()}").status_code == 404


def test_metriques_exposees(env):
    client, _, _ = env
    body = client.get("/metrics").text
    for name in (
        "inventory_events_consumed_total",
        "inventory_orders_processed_total",
        "inventory_processing_errors_total",
        "inventory_processing_duration_seconds_bucket",
    ):
        assert name in body
