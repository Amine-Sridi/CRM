# 2. État de l'art

## Architecture microservices

Une application est découpée en services autonomes, chacun responsable d'un domaine, déployé séparément et propriétaire de ses données. Le découplage permet de livrer et de dimensionner un service sans toucher aux autres. En contrepartie, une opération qui tenait dans une transaction traverse désormais le réseau et plusieurs bases.

Deux conséquences guident ce projet : une base par service, et des échanges qui tolèrent les pannes partielles.

## Cloud Native

L'approche Cloud Native s'appuie sur des conteneurs, une infrastructure décrite par des fichiers déclaratifs et une automatisation du déploiement. L'état souhaité est écrit dans Git ; la plateforme se charge de l'atteindre et de le maintenir.

## Conteneurisation

Un conteneur isole les processus, le réseau et les fichiers d'une application tout en partageant le noyau de l'hôte. Une image est immuable : la même image donne le même comportement sur un poste de développement et dans un cluster. C'est ce qui permet ici de faire coexister `order-service:1.0.0` et `order-service:2.0.0`.

## Réseau Kubernetes

- Chaque **Pod** a sa propre adresse IP, et tous les Pods peuvent se joindre par défaut.
- Un **Service** fournit un nom et une adresse stables devant des Pods éphémères. Il répartit les connexions, sans connaître HTTP.
- Le **CNI** est le greffon qui réalise ce réseau.
- Une **NetworkPolicy** restreint les connexions entre Pods. Elle n'a d'effet que si le CNI l'applique : avec un CNI qui l'ignore, elle est acceptée par l'API et ne bloque rien. D'où l'intérêt de tester.

## Service Mesh

Un service mesh place un proxy à côté de chaque instance. Les proxys prennent en charge le routage, le chiffrement, les nouvelles tentatives et les mesures, sans modifier le code. On distingue le **plan de données** (les proxys) et le **plan de contrôle**, qui les configure.

## Istio

Istio est un service mesh dont le plan de données repose sur Envoy. Son plan de contrôle, istiod, distribue les règles et les certificats.

| Ressource | Rôle |
|---|---|
| `Gateway` | Ports et hôtes ouverts sur l'extérieur |
| `VirtualService` | Règles de routage, dont les poids du canari |
| `DestinationRule` | Sous-ensembles (versions) et options de connexion |
| `PeerAuthentication` | Mode mTLS |
| `AuthorizationPolicy` | Qui peut appeler quoi |

Istio propose aussi un mode *ambient*, sans sidecar. Ce projet utilise le mode sidecar : le proxy est visible dans chaque Pod, ce qui rend la démonstration plus explicite.

## Dapr

Dapr (*Distributed Application Runtime*) est un environnement d'exécution pour applications distribuées. Il tourne aussi dans un sidecar, mais l'application l'appelle volontairement, par une API HTTP ou gRPC locale. Il offre des briques telles que Pub/Sub ou State Management, et le produit réel (Kafka, Redis…) est choisi dans un fichier YAML.

### Dapr et Istio : concurrents ou complémentaires ?

Leurs fonctions se recouvrent en partie (mTLS, métriques, nouvelles tentatives), mais ils ne travaillent pas au même niveau. La documentation de Dapr précise qu'il n'est pas un service mesh, qu'il ne répartit pas le trafic entre versions, et recommande de confier le mTLS à un seul des deux outils.

| | Istio | Dapr |
|---|---|---|
| S'adresse à | L'exploitant de la plateforme | Le développeur |
| Agit sur | Le trafic réseau, de façon transparente | Des appels explicites de l'application |
| Comprend | Connexions, requêtes HTTP, identités | Événements, états, composants |
| Dans ce projet | Canari, mTLS, autorisations, métriques réseau | Pub/Sub, State Store, nouvelles tentatives des événements |

## Pub/Sub

L'émetteur publie un événement sans connaître ses consommateurs. Les services sont découplés dans le temps : le consommateur peut être arrêté au moment de la publication. Kafka conserve les messages dans des topics partitionnés et garantit l'ordre au sein d'une partition.

Dapr livre les messages **au moins une fois**. Un doublon est donc possible, et le consommateur doit être idempotent. Les événements suivent le format CloudEvents, qui normalise les métadonnées comme le type et la source.

## mTLS

Avec TLS, le client vérifie l'identité du serveur. Avec le TLS mutuel, chacun vérifie l'autre. Dans Istio, l'identité provient du compte de service Kubernetes et suit le format SPIFFE : `spiffe://cluster.local/ns/commerce/sa/order-service`. Les certificats sont délivrés et renouvelés automatiquement, avec une validité de 24 heures par défaut.

Le mode `PERMISSIVE` accepte aussi le trafic en clair, ce qui aide pendant une migration. Le mode `STRICT` le refuse.

## Observabilité distribuée

L'observabilité repose sur trois signaux : métriques, journaux et traces. La **surveillance** (*monitoring*) collecte et affiche ; la **supervision** détecte, décide et agit.

Ce projet couvre les métriques et les journaux structurés. Côté action, Kubernetes redémarre les Pods défaillants et l'autoscaler ajuste le nombre de réplicas. Les traces distribuées figurent dans les [perspectives](conclusion.md).

## Stratégies de déploiement

| Stratégie | Principe | Limite |
|---|---|---|
| Rolling update | Remplacer les Pods un par un | Impossible de choisir précisément la part de trafic |
| Blue-Green | Basculer d'un environnement complet à l'autre | Double les ressources |
| **Canari** | Exposer la nouvelle version à une petite part du trafic | Exige un suivi rigoureux et des versions compatibles |

Avec Kubernetes seul, un canari à 10 % demanderait neuf Pods v1 pour un Pod v2. Avec Istio, la proportion est indépendante du nombre de Pods.

## Références

- Istio : [gestion du trafic](https://istio.io/latest/docs/concepts/traffic-management/), [sécurité](https://istio.io/latest/docs/concepts/security/), [métriques standard](https://istio.io/latest/docs/reference/config/metrics/), [versions prises en charge](https://istio.io/latest/docs/releases/supported-releases/)
- Dapr : [Dapr et les service meshes](https://docs.dapr.io/concepts/service-mesh/), [Pub/Sub](https://docs.dapr.io/developing-applications/building-blocks/pubsub/), [State Management](https://docs.dapr.io/developing-applications/building-blocks/state-management/), [versions prises en charge](https://docs.dapr.io/operations/support/support-release-policy/)
- Kubernetes : [NetworkPolicies](https://kubernetes.io/docs/concepts/services-networking/network-policies/), [HorizontalPodAutoscaler](https://kubernetes.io/docs/tasks/run-application/horizontal-pod-autoscale/), [sidecars natifs](https://kubernetes.io/docs/concepts/workloads/pods/sidecar-containers/)
- Kind : [configuration](https://kind.sigs.k8s.io/docs/user/configuration/)
- M. Escheikh, supports du cours *Administration des réseaux et des services*, ENIT : « Dapr vs Istio », « Types de déploiements modernes », « Administration et supervision de la conteneurisation », « Supervision vs Monitoring »
