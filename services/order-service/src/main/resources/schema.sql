-- Le verrou évite que v1 et v2, démarrées en même temps, créent la table simultanément.
SELECT pg_advisory_lock(20261226);

CREATE TABLE IF NOT EXISTS orders (
    id                 UUID PRIMARY KEY,
    customer           VARCHAR(100) NOT NULL,
    sku                VARCHAR(50)  NOT NULL,
    quantity           INTEGER      NOT NULL CHECK (quantity > 0),
    status             VARCHAR(20)  NOT NULL,
    created_at         TIMESTAMPTZ  NOT NULL,
    event_published_at TIMESTAMPTZ
);

CREATE INDEX IF NOT EXISTS orders_unpublished_idx ON orders (created_at) WHERE event_published_at IS NULL;

SELECT pg_advisory_unlock(20261226);
