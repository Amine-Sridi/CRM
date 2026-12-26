# 3. Conception

## Architecture globale

```mermaid
flowchart TB
    U([Utilisateur])
    subgraph ING["namespace istio-ingress"]
        GW["Passerelle Istio<br/>(Envoy)"]
    end
    subgraph COM["namespace commerce : maillage Istio, mTLS STRICT"]
        O1["Order Service v1<br/>+ daprd + Envoy"]
        O2["Order Service v2<br/>+ daprd + Envoy"]
        INV["Inventory Service<br/>+ daprd + Envoy"]
    end
    subgraph DATA["namespace data : hors maillage"]
        K[("Kafka<br/>order-events")]
        PG[("PostgreSQL<br/>orders | inventory")]
        R[("Redis")]
    end
    subgraph CTRL["Plans de contrôle"]
        ISTIOD["istiod"]
        DAPR["dapr-operator, dapr-sentry,<br/>dapr-sidecar-injector"]
    end
    subgraph MON["namespace monitoring"]
        P["Prometheus"] --> G["Grafana"]
        KSM["kube-state-metrics"]
    end
    U --> GW
    GW -->|"90 %"| O1
    GW -->|"10 %"| O2
    O1 & O2 --> K --> INV
    O1 & O2 --> PG
    INV --> PG
    INV --> R
    O1 & O2 -.-> INV
    ISTIOD -.-> COM
    DAPR -.-> COM
    P -.-> COM
```

## Qui fait quoi

La règle de conception : **une seule couche responsable de chaque fonction**. Istio et Dapr savent tous deux chiffrer, réessayer et mesurer ; les activer partout rendrait les pannes incompréhensibles.

| Fonction | Responsable | Raison |
|---|---|---|
| Routage canari | Istio | Dapr ne répartit pas le trafic entre versions |
| mTLS entre services | Istio | Protège tout le trafic HTTP, sans code |
| Autorisation par identité | Istio | S'appuie sur les certificats du mTLS |
| Nouvelles tentatives HTTP | Istio | Limitées aux requêtes non parvenues au service |
| Publication et consommation d'événements | Dapr | Le code ignore Kafka |
| Nouvelles tentatives d'événements, file d'erreurs | Dapr | Istio ne comprend pas les messages Kafka |
| Gestion d'état | Dapr | Le code ignore Redis |
| Filtrage des connexions | NetworkPolicies | Valable même pour un Pod hors du maillage |

Dapr utilise son propre mTLS entre ses sidecars et son plan de contrôle. Il n'y a pas de double chiffrement des échanges entre services : l'appel d'Order Service vers Inventory Service passe par Istio et non par l'invocation Dapr.

## Déploiement Kubernetes

```mermaid
flowchart LR
    subgraph POD["Pod order-service-v1 (3 conteneurs)"]
        direction TB
        E["istio-proxy (Envoy)<br/>15006 entrée, 15001 sortie<br/>15020 métriques"]
        A["order-service<br/>8080"]
        D["daprd<br/>3500 API locale<br/>9090 métriques"]
        A <-->|localhost| D
        E <--> A
        E <--> D
    end
    SVC["Service order-service<br/>ClusterIP 80 vers 8080"] --> E
    HPA["HorizontalPodAutoscaler<br/>1 à 3 réplicas"] -.-> POD
    CM["ConfigMap"] -.-> A
    SEC["Secret order-db"] -.-> A
```

| Namespace | Contenu | Dans le maillage |
|---|---|---|
| `commerce` | Order Service v1 et v2, Inventory Service | Oui |
| `istio-ingress` | Passerelle | Oui, en tant que proxy |
| `data` | Kafka, PostgreSQL (StatefulSets avec volume), Redis | Non |
| `monitoring` | Prometheus, Grafana, kube-state-metrics | Non |
| `istio-system`, `dapr-system` | Plans de contrôle | Non |

Istio injecte Envoy comme **sidecar natif** : un `initContainer` dont `restartPolicy` vaut `Always`. Le proxy démarre donc avant l'application et daprd, et s'arrête après eux. `kubectl get pods` affiche `3/3`, mais Envoy apparaît parmi les `initContainers` dans la description du Pod.

## Communications entre services

```mermaid
sequenceDiagram
    autonumber
    actor U as Utilisateur
    participant G as Passerelle Istio
    participant O as Order Service
    participant P as PostgreSQL
    participant D as Dapr
    participant K as Kafka
    participant I as Inventory Service
    participant R as Redis
    U->>G: POST /api/orders
    G->>O: choix v1 ou v2, mTLS
    O->>P: INSERT (base orders)
    O->>D: publish order.created
    D->>K: message CloudEvent
    K-->>D: accusé
    D-->>O: 204
    O-->>U: 201 CREATED
    K->>D: livraison (sidecar d'Inventory)
    D->>I: POST /events/orders
    I->>P: réservation et résultat (base inventory)
    I->>D: save state
    D->>R: SET
    I-->>D: SUCCESS
    U->>G: GET /api/orders/{id}
    G->>O: mTLS
    O->>I: GET /api/inventory/orders/{id}, mTLS
    I-->>O: RESERVED
    O-->>U: commande et inventoryStatus
```

## Flux événementiel

```mermaid
flowchart LR
    O["Order Service"] -->|"1. publish"| D1["daprd"]
    D1 -->|"2. order.created"| T[["order-events<br/>3 partitions"]]
    T -->|"3. groupe inventory-service"| D2["daprd"]
    D2 -->|"4. POST /events/orders"| I["Inventory Service"]
    I -->|SUCCESS| OK(["acquitté"])
    I -->|"503 : base indisponible"| RT["nouvelles tentatives<br/>12 au plus, délai croissant"] --> D2
    I -->|"DROP : invalide"| DLQ[["order-events-dlq"]]
    RT -->|épuisées| DLQ
    O -.->|"publication refusée"| PEND["event_published_at vide<br/>relance toutes les 10 s"] -.-> D1
```

Garanties obtenues :

- **Pas de commande perdue.** La commande est écrite avant la publication, et la relance couvre une panne de Kafka ou de Dapr.
- **Pas de double réservation.** La clé primaire sur `order_id` neutralise les relivraisons.
- **Pas de message bloquant.** Un événement invalide est écarté vers la file d'erreurs.

L'identifiant de la commande sert de clé de partition. L'événement ne contient ni le nom du client ni aucune donnée dont Inventory Service n'a pas besoin.

## Routage canari

```mermaid
flowchart LR
    C([Requêtes HTTP]) --> GW["Gateway<br/>commerce-gateway"]
    GW --> VS{"VirtualService<br/>poids 90 / 10"}
    VS -->|90| S1["DestinationRule<br/>subset v1<br/>version=v1"]
    VS -->|10| S2["DestinationRule<br/>subset v2<br/>version=v2"]
    S1 --> P1["Pods v1"]
    S2 --> P2["Pods v2"]
```

- La décision est prise **requête par requête**, par tirage pondéré. Elle est donc probabiliste : sur 20 requêtes, observer 0 % ou 25 % vers la v2 n'a rien d'anormal.
- La proportion ne dépend pas du nombre de Pods. L'autoscaler peut tripler la v1 sans changer le canari.
- Seul le **trafic HTTP entrant** est concerné. Les deux versions publient dans le même topic, et la répartition des messages Kafka suit les partitions, jamais les poids d'Istio.
- La v2 ajoute un champ sans modifier les autres : les deux versions partagent la base sans conflit.

## Sécurité réseau

```mermaid
flowchart TB
    X["Pod étranger"] -->|"1. NetworkPolicy : connexion refusée"| N1["✗"]
    X2["Pod autorisé par le réseau,<br/>sans certificat"] -->|"2. mTLS STRICT : connexion coupée"| N2["✗"]
    X3["Pod du maillage,<br/>identité non autorisée"] -->|"3. AuthorizationPolicy : HTTP 403"| N3["✗"]
    OK["Order Service"] -->|"les trois contrôles passent"| Y["Inventory Service ✓"]
```

Flux autorisés par les NetworkPolicies ; tout le reste est refusé dans `commerce` et `data`, en entrée comme en sortie :

| Source | Destination | Port du Pod | Motif |
|---|---|---|---|
| Passerelle | Order Service | 8080 | API |
| Passerelle, Order Service | Inventory Service | 8000 | API |
| Order et Inventory Service | PostgreSQL | 5432 | Chacun sa base, son rôle, son mot de passe |
| Sidecars Dapr d'Order et Inventory | Kafka | 9092 | Pub/Sub |
| Sidecar Dapr d'Inventory | Redis | 6379 | State Store |
| Tous les Pods de `commerce` | istiod | 15012 | Configuration et certificats d'Envoy |
| Tous les Pods de `commerce` | Dapr | 50001, 6500 | Identité et composants de daprd |
| Tous les Pods de `commerce` | DNS | 53 | Résolution de noms |
| Prometheus | `commerce` | 15020, 9090 | Métriques d'Envoy et de Dapr |

Une NetworkPolicy s'applique à un Pod entier : elle ne peut pas distinguer l'application de son sidecar. Le port indiqué est celui du Pod après traduction par le Service. `dapr-sentry`, par exemple, est appelé sur 443 mais écoute sur 50001.

`outboundTrafficPolicy: REGISTRY_ONLY` complète ce filtrage : Envoy refuse les destinations inconnues de Kubernetes.

### Limite assumée

PostgreSQL, Redis et Kafka sont hors du maillage, donc les échanges avec eux ne sont **pas chiffrés**. Ils sont protégés par les NetworkPolicies et, pour PostgreSQL et Redis, par un mot de passe. Le mTLS STRICT couvre les échanges HTTP du namespace `commerce`. Voir les [perspectives](conclusion.md).

## Observabilité

```mermaid
flowchart LR
    A["Application<br/>/metrics"] --> E["Envoy : port 15020<br/>métriques fusionnées"]
    E --> P["Prometheus"]
    D["daprd : port 9090"] --> P
    K["kubelet : CPU, mémoire"] --> P
    S["kube-state-metrics"] --> P
    P --> G["Grafana"]
    P --> AL["5 règles d'alerte"]
```

Prometheus n'a pas de certificat du maillage. Istio lui ouvre le port 15020, où l'agent fusionne les métriques d'Envoy et celles de l'application. Le port 9090 de daprd est exclu de l'interception par Envoy, et une NetworkPolicy le réserve à Prometheus.

## Compatibilité des versions

| Composant | Version | Critère de choix |
|---|---|---|
| Kubernetes | 1.36 | Dans la plage 1.33 à 1.37 prise en charge par Istio 1.32 |
| Kind | 0.33.0 | Fournit une image de nœud 1.36.4, référencée par son empreinte |
| Istio | 1.32.2 | Dernière branche maintenue ; premier correctif sans faille connue |
| Dapr | 1.19.3 | Version courante |
| Kafka | 3.9.1 | Protocole déclaré dans le composant Dapr (`version: 3.9.0`) ; mode KRaft, sans ZooKeeper |
| Redis | 8.10 | State Store Dapr |
| PostgreSQL | 17.12 | Branche maintenue |
| Spring Boot, Java | 4.1.3, 21 | Branche maintenue, Java LTS |
| Python, FastAPI | 3.13, 0.168.5 | |
| Prometheus | 3.17.0 | |
| Grafana | 13.4.1 | |

Sources : [Istio](https://istio.io/latest/docs/releases/supported-releases/), [Dapr](https://docs.dapr.io/operations/support/support-release-policy/) et [Kind](https://github.com/kubernetes-sigs/kind/releases), consultées en décembre 2026. Les versions des outils sont fixées dans [scripts/versions.env](../scripts/versions.env).
