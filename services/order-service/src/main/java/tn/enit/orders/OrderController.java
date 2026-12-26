package tn.enit.orders;

import java.net.URI;
import java.util.UUID;

import jakarta.validation.Valid;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

@RestController
@RequestMapping("/api/orders")
public class OrderController {

    private final OrderService orders;
    private final InventoryClient inventory;
    private final OrderProperties properties;

    public OrderController(OrderService orders, InventoryClient inventory, OrderProperties properties) {
        this.orders = orders;
        this.inventory = inventory;
        this.properties = properties;
    }

    @PostMapping
    public ResponseEntity<OrderResponse> create(@Valid @RequestBody CreateOrderRequest request) {
        Order order = orders.create(request);
        return ResponseEntity.created(URI.create("/api/orders/" + order.id()))
                .body(OrderResponse.of(order, properties, null));
    }

    @GetMapping("/{id}")
    public ResponseEntity<OrderResponse> get(@PathVariable UUID id) {
        return orders.find(id)
                .map(order -> ResponseEntity.ok(OrderResponse.of(order, properties, inventory.statusOf(id))))
                .orElseGet(() -> ResponseEntity.notFound().build());
    }
}
