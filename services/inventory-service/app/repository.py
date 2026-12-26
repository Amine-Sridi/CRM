"""Accès à la base `inventory`, propriété exclusive de ce service."""

from uuid import UUID

from psycopg.rows import dict_row
from psycopg_pool import ConnectionPool

from .config import Settings
from .schemas import OrderCreated, ProcessingResult, StockItem

# Le verrou protège le cas où plusieurs réplicas démarrent en même temps.
SCHEMA = """
SELECT pg_advisory_xact_lock(20261226);

CREATE TABLE IF NOT EXISTS stock (
    sku       VARCHAR(50) PRIMARY KEY,
    name      VARCHAR(100) NOT NULL,
    available INTEGER NOT NULL CHECK (available >= 0)
);

CREATE TABLE IF NOT EXISTS order_processing (
    order_id     UUID PRIMARY KEY,
    sku          VARCHAR(50) NOT NULL,
    quantity     INTEGER NOT NULL,
    status       VARCHAR(20) NOT NULL,
    reason       VARCHAR(100),
    processed_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

INSERT INTO stock (sku, name, available) VALUES
    ('LAPTOP-01',   'Ordinateur portable', 100000),
    ('PHONE-01',    'Téléphone',           100000),
    ('KEYBOARD-01', 'Clavier',             100000),
    ('RARE-01',     'Article en rupture',  0)
ON CONFLICT (sku) DO NOTHING;
"""

_RESULT_COLUMNS = (
    'order_id AS "orderId", sku, quantity, status, reason, processed_at AS "processedAt"'
)


class InventoryRepository:
    def __init__(self, settings: Settings) -> None:
        self.pool = ConnectionPool(
            kwargs={
                "host": settings.db_host,
                "port": settings.db_port,
                "dbname": settings.db_name,
                "user": settings.db_user,
                "password": settings.db_password,
                "connect_timeout": 3,
                "row_factory": dict_row,
            },
            min_size=1,
            max_size=10,
            timeout=3,
            check=ConnectionPool.check_connection,
            open=False,
        )

    def start(self) -> None:
        self.pool.open(wait=True, timeout=30)
        with self.pool.connection() as conn:
            conn.execute(SCHEMA)

    def stop(self) -> None:
        self.pool.close()

    def ping(self) -> None:
        with self.pool.connection() as conn:
            conn.execute("SELECT 1")

    def list_stock(self) -> list[StockItem]:
        with self.pool.connection() as conn:
            rows = conn.execute("SELECT sku, name, available FROM stock ORDER BY sku").fetchall()
        return [StockItem(**row) for row in rows]

    def find_result(self, order_id: UUID) -> ProcessingResult | None:
        with self.pool.connection() as conn:
            row = conn.execute(
                f"SELECT {_RESULT_COLUMNS} FROM order_processing WHERE order_id = %s", (order_id,)
            ).fetchone()
        return ProcessingResult(**row) if row else None

    def process(self, event: OrderCreated) -> tuple[ProcessingResult, bool]:
        """Réserve le stock et enregistre le résultat dans une seule transaction.

        Kafka livre « au moins une fois » : la clé primaire sur `order_id` garantit qu'une relivraison
        ne décompte pas le stock deux fois. Le booléen indique si la commande vient d'être traitée.
        """
        with self.pool.connection() as conn:
            inserted = conn.execute(
                "INSERT INTO order_processing (order_id, sku, quantity, status)"
                " VALUES (%s, %s, %s, 'RESERVED') ON CONFLICT (order_id) DO NOTHING",
                (event.orderId, event.sku, event.quantity),
            ).rowcount
            if inserted:
                reserved = conn.execute(
                    "UPDATE stock SET available = available - %s WHERE sku = %s AND available >= %s",
                    (event.quantity, event.sku, event.quantity),
                ).rowcount
                if not reserved:
                    known = conn.execute(
                        "SELECT 1 FROM stock WHERE sku = %s", (event.sku,)
                    ).fetchone()
                    conn.execute(
                        "UPDATE order_processing SET status = 'REJECTED', reason = %s"
                        " WHERE order_id = %s",
                        ("stock insuffisant" if known else "article inconnu", event.orderId),
                    )
            row = conn.execute(
                f"SELECT {_RESULT_COLUMNS} FROM order_processing WHERE order_id = %s",
                (event.orderId,),
            ).fetchone()
        return ProcessingResult(**row), bool(inserted)
