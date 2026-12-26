package tn.enit.orders;

import java.util.Map;
import java.util.UUID;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.core.ParameterizedTypeReference;
import org.springframework.stereotype.Component;
import org.springframework.web.client.HttpClientErrorException;
import org.springframework.web.client.RestClient;
import org.springframework.web.client.RestClientException;

/** Lit l'état de traitement par l'API d'Inventory Service, jamais dans sa base. */
@Component
public class InventoryClient {

    static final String PENDING = "PENDING";
    static final String UNAVAILABLE = "UNAVAILABLE";

    private static final Logger log = LoggerFactory.getLogger(InventoryClient.class);
    private static final ParameterizedTypeReference<Map<String, Object>> JSON = new ParameterizedTypeReference<>() {
    };

    private final RestClient inventoryRestClient;

    public InventoryClient(RestClient inventoryRestClient) {
        this.inventoryRestClient = inventoryRestClient;
    }

    /** Une panne d'Inventory Service dégrade la réponse mais n'empêche pas de consulter la commande. */
    public String statusOf(UUID orderId) {
        try {
            Map<String, Object> body = inventoryRestClient.get()
                    .uri("/api/inventory/orders/{id}", orderId)
                    .retrieve()
                    .body(JSON);
            return body == null ? UNAVAILABLE : String.valueOf(body.get("status"));
        } catch (HttpClientErrorException.NotFound e) {
            return PENDING;
        } catch (RestClientException e) {
            log.atWarn().addKeyValue("orderId", orderId).addKeyValue("cause", e.getMessage())
                    .log("Inventory Service injoignable");
            return UNAVAILABLE;
        }
    }
}
