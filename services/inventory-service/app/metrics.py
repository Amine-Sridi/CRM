from prometheus_client import Counter, Histogram

EVENTS_CONSUMED = Counter(
    "inventory_events_consumed", "Evenements order.created recus de Dapr, relivraisons comprises"
)
ORDERS_PROCESSED = Counter(
    "inventory_orders_processed", "Commandes traitees, comptees une seule fois", ["status"]
)
PROCESSING_ERRORS = Counter("inventory_processing_errors", "Traitements en echec", ["reason"])
PROCESSING_DURATION = Histogram(
    "inventory_processing_duration_seconds",
    "Duree de traitement d'un evenement",
    buckets=(0.001, 0.0025, 0.005, 0.01, 0.025, 0.05, 0.1, 0.25, 0.5, 1, 2.5),
)
UNITS_RESERVED = Counter("inventory_units_reserved", "Unites reservees", ["sku"])

# Séries exposées dès le démarrage : sans cela, un panneau reste vide jusqu'à la première erreur.
for _status in ("RESERVED", "REJECTED"):
    ORDERS_PROCESSED.labels(_status)
for _reason in ("invalid_event", "database", "state_store"):
    PROCESSING_ERRORS.labels(_reason)
