# Architecture Cloud Native avec Dapr et Istio

Conception et déploiement d'une architecture Cloud Native basée sur Dapr et Istio pour la gestion du trafic et l'observabilité des microservices.

*Design and Implementation of a Dapr and Istio-Based Cloud-Native Architecture for Microservices Traffic Management and Observability.*

Deux microservices, volontairement simples, servent de support à la démonstration : l'un crée des commandes, l'autre réserve le stock. L'intérêt du projet est autour d'eux : routage canari, mTLS, segmentation réseau et mesure de chaque communication.

![Tableau de bord Grafana pendant une panne simulée](docs/images/grafana-vue-ensemble.png)

## Architecture en bref

```mermaid
flowchart LR
    U([Utilisateur]) -->|HTTP| G[Passerelle Istio]
    G -->|90 %| O1[Order Service v1]
    G -->|10 %| O2[Order Service v2]
    O1 & O2 -->|order.created<br/>via Dapr| K[(Kafka)]
    K -->|via Dapr| I[Inventory Service]
    O1 & O2 --> PO[(PostgreSQL<br/>orders)]
    I --> PI[(PostgreSQL<br/>inventory)]
    I -->|State Store<br/>via Dapr| R[(Redis)]
    O1 & O2 -.->|HTTP mTLS| I
```

| Responsabilité | Outil |
|---|---|
| Routage, canari, mTLS, autorisations, métriques réseau | **Istio** |
| Publication et consommation d'événements, gestion d'état, nouvelles tentatives | **Dapr** |
| Filtrage des connexions entre Pods | **NetworkPolicies** |
| Métriques et alertes, visualisation | **Prometheus**, **Grafana** |

## Démarrage

**Prérequis :** Docker, `make`, `curl`, `openssl`, Python 3 et environ 8 Go de mémoire pour Docker. Sous Windows, utiliser WSL 2 avec Docker Desktop, et cloner le dépôt dans le système de fichiers Linux (`~/`), pas sous `/mnt/c`.

```bash
make tools     # télécharge kind, kubectl, helm et istioctl dans .tools/bin
make up        # cluster, Istio, Dapr, images, déploiement
make status    # état de tous les composants
```

Première commande :

```bash
curl -X POST http://localhost:8080/api/orders \
  -H 'Content-Type: application/json' \
  -d '{"customer":"Amine","sku":"LAPTOP-01","quantity":2}'
```

```json
{"id":"a96b9871-…","sku":"LAPTOP-01","quantity":2,"status":"CREATED","serviceVersion":"v1"}
```

Environ une réponse sur dix vient de la v2 et contient en plus `estimatedDelivery`.

Grafana et Prometheus : `make port-forward`, puis <http://localhost:3000> et <http://localhost:9090>.

## Commandes

| Commande | Effet |
|---|---|
| `make tools` | Télécharge les outils aux versions validées, sans rien installer sur le système |
| `make cluster` | Crée le cluster Kind |
| `make platform` | Installe metrics-server, Istio et Dapr |
| `make build` | Construit les trois images |
| `make deploy` | Déploie données, supervision, règles et services ; relançable |
| `make up` | Les quatre étapes précédentes, dans l'ordre |
| `make test-unit` | Tests unitaires Java et Python dans Docker |
| `make test` | Les six expérimentations ; preuves dans `results/` (environ 15 minutes) |
| `make status` | Pods, conteneurs, poids du canari, autoscaling |
| `make canary WEIGHT=25` | Change la part de trafic vers la v2 |
| `make port-forward` | Ouvre Grafana et Prometheus |
| `make clean` | Supprime le cluster et les images |

Pour développer sans Kubernetes : `docker compose up --build` (Dapr, Kafka, Redis et PostgreSQL, mais pas Istio).

## API

| Requête | Réponse |
|---|---|
| `POST /api/orders` | 201 et la commande ; 400 si la saisie est invalide |
| `GET /api/orders/{id}` | La commande et `inventoryStatus` : `PENDING`, `RESERVED`, `REJECTED` ou `UNAVAILABLE` |
| `GET /api/inventory` | Le stock |
| `GET /api/inventory/orders/{id}` | Le résultat du traitement ; `X-Data-Source` indique s'il vient de Redis ou de PostgreSQL |
| `GET /actuator/health` | L'état d'Order Service |

Articles disponibles : `LAPTOP-01`, `PHONE-01`, `KEYBOARD-01`, et `RARE-01`, toujours en rupture.

## Résultats mesurés

| Test | Résultat |
|---|---|
| Canari 90/10 | 306 requêtes sur 3 000 vers la v2, soit **10,2 %** ; même décompte dans Prometheus |
| mTLS STRICT | Client sans certificat : connexion coupée ; identité non autorisée : 403 |
| NetworkPolicies | Pod étranger bloqué vers les quatre destinations testées ; il passe si on retire les politiques |
| Fautes injectées à 30 % | 28,2 % mesurés par Prometheus, alerte déclenchée puis refermée |
| Perte d'un Pod sous charge | 219 échecs sur 700 avec un réplica, **0 sur 700 avec deux** (1 lors d'une seconde exécution) |
| Panne de Kafka | Commandes toujours acceptées, aucune perdue |
| Cohérence finale | 11 617 commandes créées, 11 617 traitées |

> **À savoir :** ces mesures viennent d'un cluster k3s et non de Kind, avec un broker compatible Kafka à la place de l'image officielle. `make up` sur Kind reste à exécuter une première fois.

Détail et interprétation : [docs/experiments.md](docs/experiments.md). Ce qui a été vérifié, où et avec quelles limites : [docs/bilan.md](docs/bilan.md).

## Organisation du dépôt

```text
services/           code source, tests unitaires et Dockerfiles
kubernetes/         cluster Kind, namespaces, services, Kafka, Redis, PostgreSQL
dapr/               composants, abonnement, résilience (local/ : pour docker-compose)
istio/              installation, passerelle, canari, mTLS, autorisations
network-policies/   segmentation réseau
monitoring/         Prometheus, alertes, kube-state-metrics, Grafana
tests/              les six expérimentations
scripts/            installation, déploiement, canari, nettoyage
docs/               documentation, preuves et support de soutenance
```

## Documentation

1. [Présentation générale](docs/presentation.md) : contexte, problématique, objectifs, méthode
2. [État de l'art](docs/etat-de-l-art.md)
3. [Conception](docs/architecture.md) : diagrammes, réseau, sécurité, versions
4. [Implémentation](docs/implementation.md) : choix, configurations, problèmes résolus
5. [Déploiement](docs/deployment.md) : installation pas à pas et dépannage
6. [Expérimentations](docs/experiments.md) : protocoles, résultats, interprétations
7. [Conclusion et perspectives](docs/conclusion.md)
8. [Bilan](docs/bilan.md) : critères d'acceptation, un par un
9. [Support de soutenance](docs/soutenance.pptx)

## Licence

[MIT](LICENSE)
