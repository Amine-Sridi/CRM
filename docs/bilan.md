# 8. Bilan

## Critères d'acceptation

| Critère | État | Preuve ou remarque |
|---|---|---|
| Les deux microservices fonctionnent | ✅ | [Test 1](experiments.md#test-1--fonctionnement-général) ; 7 tests unitaires Java, 10 en Python |
| Les conteneurs sont construits correctement | 🟡 | `Dockerfile` d'Inventory Service exécuté. Celui d'Order Service **reste à exécuter** (voir plus bas) |
| Les applications sont déployées sur Kubernetes | ✅ | [État de la plateforme](evidence/etat-plateforme.txt) |
| Les bases sont accessibles selon les règles prévues | ✅ | Tests 1 et 4 |
| Dapr fonctionne | ✅ | Tests 1, 5 et 6 |
| Kafka reçoit et distribue les événements | ✅ | Tests 1 et 6, avec un broker de substitution (voir plus bas) |
| Redis fonctionne comme State Store | ✅ | Test 1 |
| Istio contrôle le trafic HTTP | ✅ | Tests 2, 3 et 5 |
| Le canari 90/10 est vérifié | ✅ | 10,2 % sur 3 000 requêtes |
| Le mTLS fonctionne en mode STRICT | ✅ | Test 3, avec contre-épreuve |
| Les NetworkPolicies ont été testées | ✅ | Test 4, avec contre-épreuve |
| Prometheus collecte les métriques | ✅ | Test 5 |
| Grafana affiche les indicateurs | ✅ | 47 requêtes sur 47 avec données |
| Les tests sont documentés | ✅ | [Expérimentations](experiments.md) |
| Installation et suppression reproductibles | 🟡 | Suppression puis réinstallation complètes réussies avec les scripts, en moins de deux minutes, images déjà présentes. Parcours Kind **à exécuter** |
| Le README permet de reproduire le projet | 🟡 | À confirmer par une première exécution de `make up` |
| Documentation académique | ✅ | `docs/` |
| Support de soutenance | ✅ | [soutenance.pptx](soutenance.pptx) |

✅ vérifié. 🟡 réalisé, avec une vérification restante.

## Environnement de validation

Les expérimentations n'ont **pas** été exécutées sur Kind. L'environnement disponible n'avait accès ni à Docker Hub, ni aux autres registres d'images, ni à Maven Central. Un vrai cluster Kubernetes y a donc été monté avec k3s, à partir de binaires officiels ou de codes sources publiés sur GitHub.

Les manifestes, les règles Istio et Dapr, les politiques réseau et les scripts `install-platform.sh`, `deploy.sh`, `clean.sh`, `status.sh` et `canary.sh` y ont été utilisés **tels qu'ils sont dans le dépôt**. Seule la provenance des images différait :

| Composant | Prévu dans le dépôt | Utilisé pour la validation |
|---|---|---|
| Kubernetes | Kind 0.33, nœud 1.36.4, kindnet | k3s 1.36.8, contrôleur de NetworkPolicy intégré |
| Istio, plan de contrôle et agent | Images 1.32.2 | Compilés depuis le code source 1.32.2 |
| Envoy | Version livrée par Istio | `envoy-contrib` 1.40.2 officiel, même branche et filtres Istio inclus |
| Dapr | Images 1.19.3 | Binaires officiels 1.19.3 |
| **Kafka** | `apache/kafka:3.9.1` | **AutoMQ 1.7.5, un dérivé de Kafka 3.9.1** compatible avec son protocole, dont le stockage diffère |
| PostgreSQL | 17.12 | 17.12 (conda-forge) |
| Redis | 8.10.5 | 8.10.3 (conda-forge) |
| Prometheus | 3.17.0 | Binaire officiel 3.17.0 |
| Grafana | Image 13.4.1 | Compilé depuis le code source 13.4.1, avec un autre pilote SQLite ; greffon Prometheus officiel |
| kube-state-metrics | 2.21.0 | Compilé depuis le code source 2.21.0 |
| Order Service | Image construite par Maven | Même code et mêmes ressources, compilés avec `javac` contre Spring Boot 4.1.3 |
| Inventory Service | Image `python:3.13.18-slim` | `Dockerfile` du dépôt, sur une base Python 3.13 équivalente |

### Ce qui n'a pas été exécuté

- `make tools`, `make cluster` et `make build` ;
- la construction Maven d'Order Service. Les noms des dépendances ont été vérifiés dans le code source de Spring Boot 4.1.3 ;
- `docker compose up`. Seule la syntaxe du fichier a été validée ;
- le workflow GitHub Actions, qui exécute précisément tout ce qui précède.

### Pour lever ces réserves

Un envoi du dépôt sur GitHub suffit : le workflow [ci.yaml](../.github/workflows/ci.yaml) construit les images officielles, crée un cluster Kind, lance les six tests et publie les preuves. En local : `make tools up test`.

Il est conseillé de le faire **avant la soutenance**, puis de remplacer `docs/evidence` par les nouveaux résultats. Avec le véritable Kafka, les latences devraient changer.

## Fonctionnalités

| Domaine | Opérationnel | Limite |
|---|---|---|
| Trafic | Canari réglable à chaud, retour arrière, délais, nouvelles tentatives sûres | Promotion manuelle |
| Sécurité | mTLS STRICT, identités, autorisations, segmentation, secrets hors de Git | Données hors du maillage, donc non chiffrées ; pas de HTTPS à l'entrée |
| Événements | Publication, abonnement filtré, nouvelles tentatives, file d'erreurs, relance | Un seul broker ; la file d'erreurs n'est pas relue automatiquement |
| État | Sauvegarde, lecture, expiration, repli sur la base | Un seul Redis, sans persistance |
| Observabilité | Métriques Istio, Dapr, application et infrastructure ; cinq alertes | Pas de traces ni de notification |
| Résilience | Remplacement des Pods, autoscaling de 1 à 3 réplicas, tolérance à une panne de Kafka | Un réplica par défaut ; PostgreSQL reste un point de défaillance unique |

L'autoscaling a été observé avec un seuil abaissé de 500 à 100 millicœurs pour l'essai ([preuve](evidence/autoscaling.txt)).
