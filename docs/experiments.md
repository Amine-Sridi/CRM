# 6. Expérimentations

Six scripts, 63 vérifications, 0 échec. Toutes les valeurs de cette page proviennent d'une même exécution de `make test`, le 26 décembre 2026, sur une plateforme installée depuis zéro. Les journaux complets sont dans [evidence](evidence/).

La suite a ensuite été rejouée sur le même cluster, pour vérifier que les résultats se répètent ([journaux](evidence/seconde-execution/)). Comparaison :

| Mesure | Première exécution | Seconde exécution |
|---|---|---|
| Part de v2 sur 3 000 requêtes | 10,2 % | 10,5 % |
| Taux de fautes mesuré, pour 30 % injectés | 28,2 % | 27,5 % |
| Échecs après la perte d'un Pod, un réplica | 219 / 700 | 220 / 700 |
| Échecs après la perte d'un Pod, deux réplicas | 0 / 700 | 1 / 700 |
| Commandes créées et traitées, en cumulé | 11 617 | 26 744 |

Cette seconde exécution a révélé une erreur dans le test 3 lui-même : il comptait un appel refusé lors de sa propre contre-épreuve, à l'exécution précédente. Le test corrigé passe ; le journal conservé est celui de la version corrigée.

| Test | Vérifications | Preuves |
|---|---|---|
| 1. Fonctionnement général | 15 / 15 | [01-fonctionnement](evidence/01-fonctionnement/) |
| 2. Routage canari | 5 / 5 | [02-canari](evidence/02-canari/) |
| 3. Sécurité mTLS | 10 / 10 | [03-mtls](evidence/03-mtls/) |
| 4. Segmentation réseau | 15 / 15 | [04-segmentation](evidence/04-segmentation/) |
| 5. Observabilité | 9 / 9 | [05-observabilite](evidence/05-observabilite/) |
| 6. Résilience | 9 / 9 | [06-resilience](evidence/06-resilience/) |

## Environnement de mesure

Un nœud Kubernetes 1.36.8, **2 processeurs virtuels et 8 Go de mémoire**, partagés entre le cluster et le générateur de charge. Certains composants y ont été compilés ou remplacés faute d'accès aux registres d'images : le détail est dans le [bilan](bilan.md#environnement-de-validation).

Conséquence pour la lecture : les **comportements** (répartition, refus, reprise) sont transposables ; les **latences** ne décrivent que cette petite machine et son broker de substitution.

---

## Test 1 : fonctionnement général

**Objectif.** Suivre une commande à travers tous les composants et vérifier son état à chaque étape.

**Configuration.** Déploiement standard, toutes les protections actives.

**Commande.** `tests/functional/01-fonctionnement.sh`

| Étape | Attendu | Obtenu |
|---|---|---|
| Création par la passerelle | 201, statut `CREATED` | Conforme |
| Base `orders` | Ligne présente, événement marqué publié | Conforme |
| Topic `order-events` | CloudEvent de type `order.created` | Conforme, sans le nom du client |
| Base `inventory` | `RESERVED` | Conforme |
| State Store | Lecture depuis Redis | `X-Data-Source: state-store` |
| API State de Dapr | Sauvegarde, lecture, suppression | 204, 200, 204, puis 204 (clé absente) |
| Article en rupture | `REJECTED` | Conforme |
| Quantité nulle, commande inconnue | 400, 404 | Conforme |
| Même événement livré deux fois | Stock inchangé | Conforme |
| Rôle `orders` sur la base `inventory` | Refus | `permission denied for database` |

**Interprétation.** La chaîne complète fonctionne avec le mTLS et les politiques réseau actifs. Les deux derniers cas comptent le plus : l'idempotence rend acceptable la livraison « au moins une fois », et la séparation des bases est imposée par PostgreSQL et non par convention.

---

## Test 2 : routage canari

**Objectif.** Vérifier la répartition 90/10, puis la modifier à chaud.

**Configuration.** [istio/virtualservice.yaml](../istio/virtualservice.yaml), poids 90 et 10. Requêtes `POST /api/orders`, 10 connexions simultanées.

**Commande.** `tests/load/02-canari.sh`

| Mesure | Requêtes | Consigne v2 | Obtenu v2 | Tolérance (3 σ) |
|---|---|---|---|---|
| Grand échantillon | 3 000 | 10 % | **10,2 %** (306) | ± 1,64 point |
| Canari élargi | 1 000 | 50 % | **50,6 %** (506) | ± 4,74 points |
| Retour arrière | 300 | 0 % | **0 %** | |

Aucune requête en échec, y compris pendant les changements de poids. Prometheus compte les mêmes valeurs que le client, à l'unité près : 2 694 vers la v1 et 306 vers la v2.

**La répartition est probabiliste.** Dix séries de 20 requêtes, avec la même configuration :

| Série | 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 | 9 | 10 |
|---|---|---|---|---|---|---|---|---|---|---|
| Part de v2 | 15 % | 15 % | 15 % | 25 % | **0 %** | 20 % | 20 % | 10 % | 5 % | 10 % |

**Interprétation.** Istio tire une version au sort à chaque requête. Le nombre de réponses v2 suit donc une loi binomiale, d'écart-type √(p(1−p)/n) : 6,7 points pour 20 requêtes, 0,55 point pour 3 000. Une série à 0 % est normale ; conclure à une panne du canari serait une erreur. En pratique, un canari à 10 % n'est jugé qu'après plusieurs milliers de requêtes.

Le passage de 10 à 50 % puis à 0 % n'a redémarré aucun Pod. Le retour arrière prend quelques secondes.

**Complément : canari et autoscaling.** Avec un seuil d'autoscaling abaissé pour l'essai et 50 requêtes par seconde, la v1 est passée de 1 à 3 réplicas en 45 secondes environ. La v2 a reçu 454 requêtes sur 5 000, soit 9,1 % : tripler les Pods v1 n'a pas déplacé la répartition. Avec Kubernetes seul, la v2 aurait reçu environ un quart du trafic. Preuve : [autoscaling.txt](evidence/autoscaling.txt).

---

## Test 3 : sécurité mTLS

**Objectif.** Montrer que les échanges sont chiffrés et authentifiés, et que les autres sont refusés.

**Configuration.** `PeerAuthentication` en `STRICT`, politiques d'autorisation en refus par défaut. Pour que le refus vienne d'Istio et non du réseau, le script ouvre temporairement les NetworkPolicies aux deux clients de test.

**Commande.** `tests/security/03-mtls.sh`

| Vérification | Obtenu |
|---|---|
| Identité d'Order Service | `spiffe://cluster.local/ns/commerce/sa/order-service` |
| Identité d'Inventory Service | `spiffe://cluster.local/ns/commerce/sa/inventory-service` |
| Validité des certificats | 24 heures |
| Requêtes HTTP servies sans mTLS | 0 |

| Client | Mode | Résultat | Couche qui refuse |
|---|---|---|---|
| Sans certificat | `STRICT` | Connexion coupée | mTLS |
| Certificat valide, identité non autorisée | `STRICT` | 403 `RBAC: access denied` | Autorisation |
| Sans certificat | `PERMISSIVE` | 403 `RBAC: access denied` | Autorisation |
| Sans certificat | `STRICT` rétabli | Connexion coupée | mTLS |
| Order Service | `STRICT` | 200 | Aucune |

**Interprétation.** La contre-épreuve est décisive. En `PERMISSIVE`, l'appel en clair atteint le proxy, qui répond en HTTP. En `STRICT`, il n'y a pas de réponse HTTP du tout. Le changement de comportement prouve que c'est bien le mode STRICT qui coupe la connexion.

Un certificat valide ne suffit pas : l'authentification (qui êtes-vous ?) et l'autorisation (avez-vous le droit ?) sont deux contrôles distincts.

---

## Test 4 : segmentation réseau

**Objectif.** Vérifier que les NetworkPolicies sont réellement appliquées par le CNI.

**Configuration.** [network-policies](../network-policies/), refus par défaut dans `commerce` et `data`. Les connexions partent d'un Pod sans sidecar, dans un autre namespace.

**Commande.** `tests/network/04-segmentation.sh`

| Destination | Avec les politiques | Sans les politiques | Rétablies |
|---|---|---|---|
| PostgreSQL 5432 | Bloqué | **Ouvert** | Bloqué |
| Redis 6379 | Bloqué | **Ouvert** | Bloqué |
| Kafka 9092 | Bloqué | **Ouvert** | Bloqué |
| Inventory Service | Bloqué | **Ouvert** | Bloqué |

| Communication interne | Obtenu |
|---|---|
| Inventory Service vers Redis | Redis répond |
| Order Service vers Redis | Aucune réponse |
| Commande complète, toutes politiques actives | `RESERVED` |

**Interprétation.** La colonne centrale est la preuve : sans politique, n'importe quel Pod du cluster atteint la base de données. C'est le comportement par défaut de Kubernetes.

La règle suit le moindre privilège. Les deux services sont légitimes, mais seul celui qui utilise le State Store peut joindre Redis.

---

## Test 5 : observabilité

**Objectif.** Provoquer des anomalies connues et vérifier qu'elles apparaissent dans les métriques, les alertes et le tableau de bord.

**Configuration.** Trafic constant de 20 requêtes par seconde. Istio injecte 30 % de réponses 503 ([tests/load/fautes.yaml](../tests/load/fautes.yaml)).

**Commande.** `tests/load/05-observabilite.sh`

| Phase | Reçu par le client | Mesuré par Prometheus | Alerte |
|---|---|---|---|
| Nominal | 0 erreur sur 1 500 | 0 % | Non |
| Fautes injectées à 30 % | 574 erreurs sur 2 000 (28,7 %) | 28,2 % | `TauxErreurs5xxEleve` déclenchée |
| Retour à la normale | 0 erreur sur 1 500 | 0 % | Refermée |

Un événement invalide a aussi été publié : le compteur `invalid_event` est passé de 0 à 1 et le message se trouve dans `order-events-dlq`. Enfin, les 47 requêtes du tableau de bord renvoient toutes des données.

![Tableau de bord pendant l'injection de fautes](images/grafana-vue-ensemble.png)

*De gauche à droite : le test canari (pic à 60 requêtes par seconde), le passage à 50 %, puis le test 5. La zone rouge est la période d'alerte, ajoutée automatiquement par Grafana.*

![Corrélation réseau et application](images/grafana-correlation.png)

**Interprétation.** Le tableau de bord permet de raisonner et pas seulement de constater :

- *Où passe le temps ?* Les courbes « requête HTTP complète » et « Order Service » sont proches : le réseau et les proxys ajoutent peu. La courbe « Dapr : publication » suit la même forme. Sur cette plateforme, l'essentiel du délai vient donc de l'attente de l'accusé de Kafka, et non du maillage.
- *Qui est responsable de l'erreur ?* Les 503 montent sur `order-service`, mais le nombre de commandes et d'erreurs applicatives reste stable. L'erreur est née avant l'application, ce qui est exact puisque la passerelle l'injecte.

Autres captures : [Dapr et application](images/grafana-dapr-application.png), [tableau complet](images/grafana-complet.png).

---

## Test 6 : résilience

**Objectif.** Mesurer l'effet d'une perte de Pod, puis d'une panne de Kafka.

**Configuration.** Trafic de 10 requêtes par seconde pendant 70 secondes. Suppression forcée d'un Pod v1, sans délai de grâce.

**Commande.** `tests/functional/06-resilience.sh`

| Réplicas de la v1 | Requêtes en échec | Remplacement du Pod |
|---|---|---|
| 1 | **219 sur 700** (31 %) | 24 s |
| 2 | **0 sur 700** | 28 s |

![Tableau de bord pendant le test de résilience](images/grafana-resilience.png)

| Panne de Kafka | Obtenu |
|---|---|
| Commandes pendant la panne | 5 sur 5 acceptées |
| Événements | 5 en attente dans la base |
| Après le retour de Kafka | 5 traitées, 3 s après la fin du redémarrage |

Contrôle final, sur l'ensemble des tests : **11 617 commandes créées, 11 617 traitées**, et le stock décompté correspond exactement aux quantités acceptées.

**Interprétation.**

- Kubernetes répare dans les deux cas en une vingtaine de secondes. Ce qui change pour l'utilisateur, c'est la présence d'un second réplica : l'auto-réparation ne remplace pas la redondance.
- Avec un seul réplica, les échecs s'étalent sur 24 secondes, le temps de démarrage de l'application Java. La v2 continue de répondre à sa part du trafic, car Istio ne bascule pas une version vers l'autre.
- Avec deux réplicas, la passerelle retire le Pod disparu et réessaie les connexions refusées. Une requête déjà en cours sur ce Pod peut encore échouer : c'est arrivé une fois à la seconde exécution. On ne la rejoue pas, car un `POST` pourrait créer deux commandes.
- La panne de Kafka est invisible pour le client. Elle ne retarde que le traitement, ce qui est l'intérêt de l'échange par événements associé à la relance.

---

## Reproduire

```bash
make test                             # les six tests, environ 15 minutes
tests/security/03-mtls.sh             # un seul test
REQUESTS=10000 tests/load/02-canari.sh
```

Les résultats sont écrits dans `results/`. Les valeurs varieront ; les vérifications tiennent compte de cette variabilité.
