package tn.enit.orders;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNull;

import java.time.Instant;
import java.time.LocalDate;
import java.util.UUID;

import org.junit.jupiter.api.Test;

class OrderResponseTest {

    private final Order order = new Order(UUID.randomUUID(), "Amine", "LAPTOP-01", 2, "CREATED",
            Instant.parse("2026-12-30T23:30:00Z"));

    private static OrderProperties version(String version) {
        return new OrderProperties(version, "http://dapr", "http://inventory", "order-pubsub", "order-events");
    }

    @Test
    void v1NePresentePasLeNouveauChamp() {
        OrderResponse response = OrderResponse.of(order, version("v1"), null);

        assertEquals("v1", response.serviceVersion());
        assertNull(response.estimatedDelivery());
    }

    @Test
    void v2AjouteLaDateDeLivraisonEstimee() {
        OrderResponse response = OrderResponse.of(order, version("v2"), null);

        assertEquals("v2", response.serviceVersion());
        assertEquals(LocalDate.of(2027, 1, 2), response.estimatedDelivery());
    }
}
