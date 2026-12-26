package tn.enit.orders;

import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneOffset;
import java.util.UUID;

import com.fasterxml.jackson.annotation.JsonInclude;

/**
 * Réponse de l'API. {@code serviceVersion} est présent dans les deux versions et sert à mesurer le canari ;
 * {@code estimatedDelivery} est la nouveauté fonctionnelle de la v2 et reste absent de la v1.
 */
@JsonInclude(JsonInclude.Include.NON_NULL)
public record OrderResponse(
        UUID id,
        String customer,
        String sku,
        int quantity,
        String status,
        Instant createdAt,
        String serviceVersion,
        String inventoryStatus,
        LocalDate estimatedDelivery) {

    static final int DELIVERY_DAYS = 3;

    static OrderResponse of(Order order, OrderProperties properties, String inventoryStatus) {
        LocalDate delivery = properties.isV2()
                ? order.createdAt().atZone(ZoneOffset.UTC).toLocalDate().plusDays(DELIVERY_DAYS)
                : null;
        return new OrderResponse(order.id(), order.customer(), order.sku(), order.quantity(), order.status(),
                order.createdAt(), properties.version(), inventoryStatus, delivery);
    }
}
