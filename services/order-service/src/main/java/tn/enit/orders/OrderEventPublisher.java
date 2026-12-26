package tn.enit.orders;

import java.time.Instant;
import java.util.UUID;

import io.micrometer.core.instrument.Counter;
import io.micrometer.core.instrument.MeterRegistry;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.http.MediaType;
import org.springframework.stereotype.Component;
import org.springframework.web.client.RestClient;
import org.springframework.web.client.RestClientException;

/** Publie {@code order.created} par l'API Pub/Sub de Dapr : aucun client Kafka dans le code. */
@Component
public class OrderEventPublisher {

    static final String EVENT_TYPE = "order.created";

    private static final Logger log = LoggerFactory.getLogger(OrderEventPublisher.class);

    private final RestClient daprClient;
    private final OrderProperties properties;
    private final Counter published;
    private final Counter failed;

    public OrderEventPublisher(RestClient daprClient, OrderProperties properties, MeterRegistry registry) {
        this.daprClient = daprClient;
        this.properties = properties;
        this.published = counter(registry, "success");
        this.failed = counter(registry, "error");
    }

    private static Counter counter(MeterRegistry registry, String result) {
        return Counter.builder("order.events.published")
                .description("Evenements order.created remis au sidecar Dapr")
                .tag("result", result)
                .register(registry);
    }

    /** @return vrai si Dapr a accepté l'événement, faux s'il faudra le relancer. */
    public boolean publish(Order order) {
        try {
            daprClient.post()
                    .uri("/v1.0/publish/{pubsub}/{topic}?metadata.cloudevent.type={type}&metadata.partitionKey={key}",
                            properties.pubsub(), properties.topic(), EVENT_TYPE, order.id())
                    .contentType(MediaType.APPLICATION_JSON)
                    .body(new OrderCreated(order.id(), order.sku(), order.quantity(), order.createdAt()))
                    .retrieve()
                    .toBodilessEntity();
            published.increment();
            log.atInfo().addKeyValue("orderId", order.id()).log("order.created publie");
            return true;
        } catch (RestClientException e) {
            failed.increment();
            log.atWarn().addKeyValue("orderId", order.id()).addKeyValue("cause", e.getMessage())
                    .log("publication refusee, nouvelle tentative programmee");
            return false;
        }
    }

    /** Le nom du client n'est pas diffusé : Inventory Service n'en a pas besoin. */
    record OrderCreated(UUID orderId, String sku, int quantity, Instant createdAt) {
    }
}
