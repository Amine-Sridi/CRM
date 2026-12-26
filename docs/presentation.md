# 1. Présentation générale

## Contexte

Une application monolithique communique avec elle-même par des appels de fonction. Découpée en microservices, elle communique par le réseau. Chaque échange peut alors être lent, intercepté, refusé ou perdu, et il implique souvent plusieurs protocoles : HTTP pour les appels directs, événements pour le reste.

Kubernetes sait placer et redémarrer les conteneurs. Il ne sait pas envoyer 10 % du trafic vers une nouvelle version, chiffrer les échanges entre deux Pods, ni dire quel service ralentit les autres.

## Problématique

> Comment concevoir une architecture Cloud Native permettant de contrôler, sécuriser et superviser les communications entre microservices, tout en assurant une gestion flexible du trafic et une bonne visibilité sur les performances du système ?

## Réponse proposée

Répartir les responsabilités entre trois couches, et vérifier chacune par une expérience :

| Couche | Outil | Question à laquelle elle répond |
|---|---|---|
| Réseau (niveaux 3 et 4) | NetworkPolicies | Ce Pod a-t-il le droit d'ouvrir cette connexion ? |
| Maillage (niveau 7) | Istio | Qui appelle, avec quelle identité, et vers quelle version ? |
| Application | Dapr | Comment publier un événement ou stocker un état sans dépendre d'un produit ? |

## Objectifs

1. Développer deux microservices indépendants, chacun avec sa base.
2. Les conteneuriser et les déployer sur Kubernetes.
3. Échanger des événements par Dapr et Kafka, et gérer un état avec Dapr et Redis.
4. Répartir le trafic à 90/10 entre deux versions avec Istio.
5. Imposer le mTLS et des autorisations fondées sur l'identité des services.
6. Segmenter le réseau en refus par défaut.
7. Collecter les métriques avec Prometheus et les présenter dans Grafana.
8. Valider l'ensemble par six expérimentations reproductibles.

## Périmètre

**Inclus :** deux microservices, trois images (Order Service v1 et v2, Inventory Service), un nœud Kubernetes local, une instance de Kafka, de Redis et de PostgreSQL.

**Exclu volontairement :** interface web, authentification des utilisateurs, haute disponibilité, multi-cluster et cloud public.

## Méthode

Chaque propriété annoncée est associée à un script qui la vérifie et qui conserve la preuve. Une expérience comporte autant que possible une **contre-épreuve** : on retire la protection et on constate que le comportement change. Sans cela, un test qui passe ne prouverait pas que la protection en est la cause.

| Étape | Résultat |
|---|---|
| Vérification des compatibilités | Tableau des versions ([architecture](architecture.md#compatibilité-des-versions)) |
| Développement | Deux services et leurs tests unitaires |
| Déploiement | Manifestes et scripts relançables |
| Expérimentation | Six scripts, preuves dans [evidence](evidence/) |
| Analyse | [Interprétations](experiments.md) et [limites](conclusion.md) |
