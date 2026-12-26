package tn.enit.orders;

import java.time.Clock;
import java.time.temporal.ChronoUnit;
import java.util.Optional;
import java.util.UUID;

import io.micrometer.core.instrument.Counter;
import io.micrometer.core.instrument.MeterRegistry;
import org.springframework.stereotype.Service;

@Service
public class OrderService {

    private final OrderRepository repository;
    private final OrderEventPublisher publisher;
    private final Clock clock;
    private final Counter created;

    public OrderService(OrderRepository repository, OrderEventPublisher publisher, Clock clock,
                        MeterRegistry registry) {
        this.repository = repository;
        this.publisher = publisher;
        this.clock = clock;
        this.created = Counter.builder("orders.created")
                .description("Commandes enregistrees en base")
                .register(registry);
    }

    /**
     * La commande est validée en base avant la publication : un échec de messagerie ne perd pas la commande,
     * et {@link PendingEventRelay} republie plus tard.
     */
    public Order create(CreateOrderRequest request) {
        // PostgreSQL stocke des microsecondes : on tronque pour que création et relecture renvoient la même valeur.
        Order order = new Order(UUID.randomUUID(), request.customer(), request.sku(), request.quantity(),
                "CREATED", clock.instant().truncatedTo(ChronoUnit.MICROS));
        repository.insert(order);
        created.increment();
        if (publisher.publish(order)) {
            repository.markPublished(order.id(), clock.instant());
        }
        return order;
    }

    public Optional<Order> find(UUID id) {
        return repository.findById(id);
    }
}
