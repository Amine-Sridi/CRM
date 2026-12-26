package tn.enit.orders;

import org.springframework.boot.context.properties.ConfigurationProperties;

/**
 * Configuration du service, alimentée par des variables d'environnement (voir README).
 *
 * @param version      version applicative embarquée dans l'image ("v1" ou "v2")
 * @param daprUrl      adresse du sidecar Dapr
 * @param inventoryUrl adresse d'Inventory Service
 * @param pubsub       nom du composant Pub/Sub Dapr
 * @param topic        topic des événements de commande
 */
@ConfigurationProperties("orders")
public record OrderProperties(String version, String daprUrl, String inventoryUrl, String pubsub, String topic) {

    public boolean isV2() {
        return "v2".equals(version);
    }
}
