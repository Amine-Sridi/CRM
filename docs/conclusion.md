# 7. Conclusion et perspectives

## Réponse à la problématique

L'architecture contrôle, sécurise et observe les communications sans que le code des services s'en charge :

- **Contrôler.** Le canari se règle en modifiant deux poids. Aucun redéploiement n'est nécessaire pour avancer ou revenir en arrière.
- **Sécuriser.** Trois contrôles indépendants se succèdent : connexion réseau, certificat, autorisation. Chacun a été testé séparément.
- **Observer.** Les mesures du réseau et de l'application sont réunies. On peut dire si une lenteur vient du trafic, de la publication ou du traitement.

L'enseignement principal concerne le partage des rôles. Istio et Dapr se recouvrent assez pour que la question « lequel des deux ? » se pose à chaque fonction. Y répondre une fois pour toutes, dans un tableau, a évité des réglages contradictoires.

## Limites

| Limite | Conséquence |
|---|---|
| Un seul nœud, un seul exemplaire de Kafka, Redis et PostgreSQL | La perte du nœud ou de PostgreSQL arrête le système |
| Un réplica par version par défaut | Une panne de Pod est visible des utilisateurs le temps du remplacement ([test 6](experiments.md)) |
| Échanges avec Kafka, Redis et PostgreSQL non chiffrés | Acceptable en local, pas en production |
| HTTP simple entre l'utilisateur et la passerelle | Il manque un certificat public |
| Pas d'authentification des utilisateurs | Toute personne qui atteint la passerelle peut commander |
| Pas de traces distribuées | Suivre une commande demande de chercher son identifiant dans les journaux |
| Alertes affichées mais non envoyées | Aucune notification |
| Décision de promotion du canari prise par un humain | Pas de retour arrière automatique |
| Mesures sur une petite machine partagée | Les latences décrivent cet environnement et ne se généralisent pas |

## Perspectives

Par ordre d'intérêt :

1. **Traces distribuées** avec OpenTelemetry. Istio et Dapr savent déjà émettre des traces ; il reste à propager les en-têtes dans les services et à choisir un stockage.
2. **Canari automatique** avec Argo Rollouts ou Flagger, qui augmenteraient le poids selon le taux d'erreurs et reviendraient en arrière seuls. Ce serait le passage de la surveillance à la supervision.
3. **Chiffrement vers les données**, en intégrant le namespace `data` au maillage ou en activant TLS et SASL.
4. **Haute disponibilité** : trois brokers Kafka, un opérateur PostgreSQL, plusieurs nœuds et des `PodDisruptionBudget`.
5. **GitOps** avec Argo CD, pour que Git devienne la seule source de vérité et que les écarts soient détectés.
6. **Alertmanager**, pour notifier les alertes existantes.
7. **Mode ambient d'Istio**, à comparer au mode sidecar sur la mémoire et la latence.
