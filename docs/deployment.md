# 5. Déploiement

## Prérequis

| Élément | Minimum |
|---|---|
| Système | Linux, macOS, ou Windows avec WSL 2 |
| Docker | Version récente, 8 Go de mémoire et 4 processeurs alloués |
| Disque | 15 Go libres |
| Outils | `bash`, `make`, `curl`, `openssl`, Python 3 |
| Port | 8080 libre sur la machine |

**Windows :** installer Docker Desktop, activer l'intégration WSL 2, puis travailler dans un terminal Ubuntu. Cloner dans `~/` : sous `/mnt/c`, et surtout dans un dossier OneDrive, les accès disque sont lents et les droits d'exécution peuvent être perdus.

```bash
sudo apt install -y make curl openssl python3
git clone https://github.com/Amine-Sridi/CRM.git ~/CRM && cd ~/CRM
```

## Installation

| Étape | Commande | Vérification |
|---|---|---|
| 1. Outils | `make tools` | Les quatre versions s'affichent |
| 2. Cluster | `make cluster` | Le nœud est `Ready` |
| 3. Istio et Dapr | `make platform` | `istiod`, la passerelle et trois composants Dapr sont prêts |
| 4. Images | `make build` | Trois images construites |
| 5. Déploiement | `make deploy` | Chaque composant est annoncé « prêt » |

`make up` enchaîne les étapes 2 à 5. La première exécution télécharge plusieurs gigaoctets d'images.

L'ordre de `make deploy` est choisi : les politiques réseau d'abord, pour qu'aucun Pod n'existe sans protection ; puis les données et les topics ; puis les composants Dapr et les règles Istio ; les services en dernier.

## Vérification

```bash
make status
curl http://localhost:8080/api/inventory
make test
```

## Grafana et Prometheus

```bash
make port-forward
```

- Grafana : <http://localhost:3000>, en lecture seule sans connexion. Le tableau de bord s'ouvre sur l'accueil.
- Prometheus : <http://localhost:9090>. Les alertes sont dans `/alerts`, les cibles dans `/targets`.

Le tableau de bord est aussi importable ailleurs : [monitoring/grafana/dashboards/commerce.json](../monitoring/grafana/dashboards/commerce.json).

## Exploitation

| Besoin | Commande |
|---|---|
| Passer le canari à 50 % | `make canary WEIGHT=50` |
| Revenir à la v1 | `make canary WEIGHT=0` |
| Reconstruire après un changement de code | `make build deploy`, puis `kubectl -n commerce rollout restart deployment` |
| Utiliser un autre cluster | `SKIP_IMAGE_LOAD=1 make deploy` et `GATEWAY_URL=http://<nœud>:30080 make test` |

## Suppression

```bash
make clean                   # supprime le cluster et les images
KEEP_CLUSTER=1 make clean    # retire le projet, Istio et Dapr, garde le cluster
```

## Dépannage

| Symptôme | Cause probable | Action |
|---|---|---|
| `Pending` | Mémoire ou processeur insuffisants | Augmenter les ressources de Docker |
| `ErrImagePull` ou `ImagePullBackOff` sur nos services | Images absentes du cluster | `make build deploy` |
| Pod applicatif à `2/3` | daprd ne joint pas Kafka ou son plan de contrôle | `kubectl -n commerce logs <pod> -c daprd` |
| 503 `no healthy upstream` | Order Service n'est pas prêt | `kubectl -n commerce get pods` |
| 403 `RBAC: access denied` | Chemin ou identité non prévus | Voir `istio/authorizationpolicy.yaml` |
| 404 sur `/` | Normal : seuls `/api/orders`, `/api/inventory` et `/actuator/health` sont exposés | |
| `bad interpreter: ^M` | Fins de ligne Windows | Cloner dans WSL ; `.gitattributes` impose LF |
| Port 8080 occupé | Autre application | Modifier `hostPort` dans `kubernetes/kind-cluster.yaml`, puis `GATEWAY_URL` |

## Intégration continue

[.github/workflows/ci.yaml](../.github/workflows/ci.yaml) rejoue le parcours complet à chaque envoi sur `main` : tests unitaires, cluster Kind, installation et six expérimentations. Les preuves sont publiées dans l'artefact `resultats`.
