package tn.enit.orders;

import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Size;

public record CreateOrderRequest(
        @NotBlank @Size(max = 100) String customer,
        @NotBlank @Size(max = 50) String sku,
        @Min(1) @Max(1000) int quantity) {
}
