package tn.enit.orders;

import java.time.Instant;
import java.util.UUID;

public record Order(UUID id, String customer, String sku, int quantity, String status, Instant createdAt) {
}
