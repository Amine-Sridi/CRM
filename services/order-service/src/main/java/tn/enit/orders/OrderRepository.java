package tn.enit.orders;

import java.sql.Timestamp;
import java.time.Instant;
import java.util.List;
import java.util.Optional;
import java.util.UUID;

import org.springframework.jdbc.core.RowMapper;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Repository;

@Repository
public class OrderRepository {

    private static final String COLUMNS = "id, customer, sku, quantity, status, created_at";

    private static final RowMapper<Order> MAPPER = (rs, n) -> new Order(
            rs.getObject("id", UUID.class),
            rs.getString("customer"),
            rs.getString("sku"),
            rs.getInt("quantity"),
            rs.getString("status"),
            rs.getTimestamp("created_at").toInstant());

    private final JdbcClient jdbc;

    public OrderRepository(JdbcClient jdbc) {
        this.jdbc = jdbc;
    }

    public void insert(Order order) {
        jdbc.sql("INSERT INTO orders (" + COLUMNS + ") VALUES (?, ?, ?, ?, ?, ?)")
                .params(order.id(), order.customer(), order.sku(), order.quantity(), order.status(),
                        Timestamp.from(order.createdAt()))
                .update();
    }

    public Optional<Order> findById(UUID id) {
        return jdbc.sql("SELECT " + COLUMNS + " FROM orders WHERE id = ?").param(id).query(MAPPER).optional();
    }

    public void markPublished(UUID id, Instant when) {
        jdbc.sql("UPDATE orders SET event_published_at = ? WHERE id = ?")
                .params(Timestamp.from(when), id)
                .update();
    }

    /** SKIP LOCKED : plusieurs réplicas peuvent relancer les événements sans se gêner. */
    public List<Order> lockUnpublished(Instant createdBefore, int limit) {
        return jdbc.sql("SELECT " + COLUMNS + " FROM orders WHERE event_published_at IS NULL AND created_at < ?"
                        + " ORDER BY created_at LIMIT ? FOR UPDATE SKIP LOCKED")
                .params(Timestamp.from(createdBefore), limit)
                .query(MAPPER)
                .list();
    }
}
