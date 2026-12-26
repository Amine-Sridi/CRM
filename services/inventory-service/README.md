# Inventory Service

Consomme `order.created`, réserve le stock et conserve le résultat. Python 3.13, FastAPI.

| Endpoint | Rôle |
|---|---|
| `GET /api/inventory` | Stock par article |
| `GET /api/inventory/orders/{id}` | Résultat du traitement d'une commande |
| `GET /health` | Disponibilité, base comprise ; `/health/live` sert à la sonde de vivacité |
| `GET /metrics` | Métriques |
| `POST /events/orders` | Réservé à Dapr (abonnement `inventory-subscription`) |

## Traitement d'un événement

| Situation | Réponse à Dapr | Effet |
|---|---|---|
| Traité, ou déjà traité | `SUCCESS` | Message acquitté |
| Événement invalide | `DROP` | Message envoyé vers `order-events-dlq` |
| Base indisponible | HTTP 503 | Nouvelles tentatives selon `dapr/resiliency.yaml` |

La réservation du stock et l'enregistrement du résultat forment une seule transaction. La clé primaire sur `order_id` rend le traitement idempotent.

Le résultat est aussi copié dans le State Store Dapr (Redis) pendant une heure. PostgreSQL reste la source de vérité : si Redis tombe, la lecture passe par la base.

## Variables d'environnement

| Variable | Défaut | Rôle |
|---|---|---|
| `DB_HOST`, `DB_PORT`, `DB_NAME`, `DB_USER` | `localhost`, `5432`, `inventory`, `inventory` | Base PostgreSQL |
| `DB_PASSWORD` | vide | Mot de passe, fourni par un Secret |
| `DAPR_HTTP_PORT` | `3500` | Port du sidecar, défini par Dapr |
| `STATE_STORE_NAME` | `inventory-statestore` | Composant d'état |
| `STATE_TTL_SECONDS` | `3600` | Durée de vie des copies |
| `LOG_LEVEL` | `INFO` | Niveau de journalisation |

## Tests

`pip install -r requirements-dev.txt && python -m pytest`, ou `make test-unit` à la racine.
