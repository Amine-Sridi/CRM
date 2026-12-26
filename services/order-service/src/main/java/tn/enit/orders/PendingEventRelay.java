package tn.enit.orders;

import java.time.Clock;
import java.time.Duration;

import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Component;
import org.springframework.transaction.annotation.Transactional;

/**
 * Relance les événements dont la publication a échoué (Kafka ou Dapr indisponible au moment de la commande).
 * La livraison est donc « au moins une fois » ; Inventory Service est idempotent.
 */
@Component
public class PendingEventRelay {

    private static final Duration GRACE = Duration.ofSeconds(10);
    private static final int BATCH = 50;

    private final OrderRepository repository;
    private final OrderEventPublisher publisher;
    private final Clock clock;

    public PendingEventRelay(OrderRepository repository, OrderEventPublisher publisher, Clock clock) {
        this.repository = repository;
        this.publisher = publisher;
        this.clock = clock;
    }

    @Scheduled(fixedDelayString = "PT10S", initialDelayString = "PT10S")
    @Transactional
    public void relay() {
        for (Order order : repository.lockUnpublished(clock.instant().minus(GRACE), BATCH)) {
            if (!publisher.publish(order)) {
                return;
            }
            repository.markPublished(order.id(), clock.instant());
        }
    }
}
