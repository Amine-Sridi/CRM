# 4. Implémentation

## Choix techniques

| Décision | Alternative écartée | Raison |
|---|---|---|
| Deux images depuis un même code, version fixée à la construction | Deux copies du code | Une seule base à maintenir ; l'image reste immuable |
| Appels HTTP à l'API Dapr | SDK Dapr | Une dépendance de moins, et l'échange avec le sidecar reste lisible |
| `JdbcClient` et SQL | JPA / Hibernate | Une table, trois requêtes |
| Relance depuis la table `orders` | Outbox avec Debezium | Même garantie pour ce besoin, sans composant supplémentaire |
| Manifestes et Kustomize | Charts Helm pour nos services | Fichiers directement lisibles ; Helm est réservé à Dapr |
| `istioctl` et `IstioOperator` | Trois charts Helm | Une installation décrite dans un seul fichier |
| Prometheus en manifestes | kube-prometheus-stack | Une vingtaine d'objets au lieu de plus d'une centaine |
| Placement et Scheduler Dapr désactivés | Installation par défaut | Ils servent aux acteurs, workflows et jobs, absents ici |
| HPA sur le conteneur applicatif | HPA sur le Pod | Le CPU des sidecars fausserait la mesure |

## Configurations essentielles

**Canari** ([istio/virtualservice.yaml](../istio/virtualservice.yaml)) :

```yaml
route:
  - destination: {host: order-service.commerce.svc.cluster.local, subset: v1}
    weight: 90
  - destination: {host: order-service.commerce.svc.cluster.local, subset: v2}
    weight: 10
retries:
  attempts: 2
  retryOn: connect-failure,refused-stream
```

`retryOn` se limite aux cas où la requête n'a pas atteint le service. Réessayer sur un code 503 pourrait créer deux fois la même commande.

**Type de l'événement.** Dapr enveloppe la charge utile dans un CloudEvent de type générique. Order Service fixe `order.created` avec le paramètre `metadata.cloudevent.type`, et l'abonnement filtre sur ce type.

**Autorisations** ([istio/authorizationpolicy.yaml](../istio/authorizationpolicy.yaml)). Une politique vide refuse tout, puis deux politiques autorisent des identités, des méthodes et des chemins précis.

**Secrets.** [scripts/secrets.sh](../scripts/secrets.sh) génère les mots de passe dans le cluster. Aucun n'est écrit sur le disque ni dans Git, et le composant Redis de Dapr les lit par `secretKeyRef`.

**Conteneurs.** Les services tournent sans privilège, sans capacité Linux, sur un système de fichiers en lecture seule.

**Sondes.** La vivacité ne dépend d'aucun composant externe : redémarrer un Pod sain parce que la base est arrêtée aggraverait la panne. La disponibilité vérifie la base, pour sortir le Pod de la répartition.

## Problèmes rencontrés

### Le compteur `orders_created_total` n'existait pas

**Constat :** le compteur Micrometer `orders.created` apparaissait dans Prometheus sous le nom `orders_total`.
**Cause :** le format OpenMetrics réserve le suffixe `_created` à l'horodatage de création d'une série ; la bibliothèque le retire.
**Solution :** compteur renommé `orders.placed`, exposé en `orders_placed_total`. Les noms du tableau de bord ont été relevés dans Prometheus et non supposés.

### La passerelle Istio n'était pas collectée

**Constat :** aucune série avec `reporter="source"`, donc aucun panneau sur le trafic entrant.
**Cause :** une règle de filtrage écartait le conteneur `istio-proxy` pour éviter les doublons. Or la passerelle ne contient que celui-ci.
**Solution :** règle supprimée ; Prometheus déduplique lui-même les cibles identiques.

### Kafka et les variables d'environnement de Kubernetes

**Risque :** pour un Service nommé `kafka`, Kubernetes injecte des variables comme `KAFKA_PORT` et `KAFKA_SERVICE_HOST`. L'image Kafka convertit toute variable `KAFKA_*` en réglage du broker.
**Solution :** `enableServiceLinks: false`. Les données sont aussi placées dans un sous-dossier du volume, car Kafka refuse un répertoire étranger tel que `lost+found`.

### Un test qui arrêtait Kafka

**Constat :** en relançant le test 1, le broker s'est arrêté avec le code 137 (mémoire dépassée).
**Cause :** le test lit le topic avec un outil lancé dans le conteneur du broker. Cet outil est une seconde machine virtuelle Java, et il héritait de `KAFKA_HEAP_OPTS`, donc de la mémoire prévue pour le broker.
**Solution :** l'outil est limité à 128 Mo et le conteneur passe à 1,5 Go au maximum. Pendant l'incident, Kubernetes a redémarré Kafka et la relance a publié les événements en attente.

### Tester le réseau derrière un sidecar

**Constat :** depuis un Pod du maillage, une connexion TCP vers une destination interdite réussit.
**Cause :** c'est Envoy, dans le même Pod, qui accepte la connexion avant de joindre la destination.
**Solution :** les tests partent d'un Pod sans sidecar, ou attendent une réponse du serveur (un `PING` Redis) et non la simple ouverture de la connexion.

### Distinguer les refus

**Constat :** un appel refusé ne dit pas quelle couche l'a refusé. Avec les NetworkPolicies actives, un test du mTLS passerait même si le mTLS était désactivé.
**Solution :** le test 3 ouvre volontairement le réseau, puis passe en mode `PERMISSIVE` pour vérifier que le comportement change.

## Commandes utiles

```bash
# Conteneurs d'un Pod, sidecars natifs compris
kubectl -n commerce describe pod -l app=order-service,version=v1

# Règles réellement reçues par un proxy
istioctl proxy-config routes deploy/istio-ingressgateway -n istio-ingress
istioctl proxy-config secret deploy/order-service-v1 -n commerce

# Erreurs de configuration Istio
istioctl analyze -n commerce

# Messages du topic
kubectl -n data exec kafka-0 -- env KAFKA_HEAP_OPTS=-Xmx128m /opt/kafka/bin/kafka-console-consumer.sh \
  --bootstrap-server localhost:9092 --topic order-events --from-beginning --max-messages 5

# Commandes en attente de publication
kubectl -n data exec postgresql-0 -- psql -U postgres -d orders \
  -c "SELECT id, created_at FROM orders WHERE event_published_at IS NULL"
```
