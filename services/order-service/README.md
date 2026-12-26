# Order Service

Crée et restitue les commandes. Java 21, Spring Boot 4.1.

| Endpoint | Rôle |
|---|---|
| `POST /api/orders` | Crée une commande |
| `GET /api/orders/{id}` | Commande et état de traitement lu chez Inventory Service |
| `GET /actuator/health` | État ; `/liveness` et `/readiness` servent aux sondes Kubernetes |
| `GET /actuator/prometheus` | Métriques |

## v1 et v2

Les deux images viennent du même code. L'argument de construction `APP_VERSION` fixe la version, renvoyée dans `serviceVersion`. La v2 ajoute `estimatedDelivery` ; ses autres champs ne changent pas, donc les clients de la v1 restent compatibles et les deux versions partagent la même base.

```bash
docker build --build-arg APP_VERSION=v2 -t order-service:2.0.0 .
```

## Variables d'environnement

| Variable | Défaut | Rôle |
|---|---|---|
| `DB_HOST`, `DB_PORT`, `DB_NAME`, `DB_USER` | `localhost`, `5432`, `orders`, `orders` | Base PostgreSQL |
| `DB_PASSWORD` | vide | Mot de passe, fourni par un Secret |
| `INVENTORY_URL` | `http://localhost:8000` | Adresse d'Inventory Service |
| `DAPR_HTTP_PORT` | `3500` | Port du sidecar, défini par Dapr |
| `PUBSUB_NAME`, `ORDER_TOPIC` | `order-pubsub`, `order-events` | Composant et topic |
| `APP_VERSION` | `v1` | Fixée dans l'image |

## Fiabilité de la publication

La commande est enregistrée avant la publication de l'événement. Si Dapr ou Kafka refuse l'événement, la colonne `event_published_at` reste vide et `PendingEventRelay` réessaie toutes les dix secondes. Un événement peut donc être livré deux fois, jamais perdu : Inventory Service ignore les doublons.

## Tests

`mvn test`, ou `make test-unit` à la racine.
