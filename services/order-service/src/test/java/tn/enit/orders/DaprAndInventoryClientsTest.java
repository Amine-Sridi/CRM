package tn.enit.orders;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.io.IOException;
import java.net.InetAddress;
import java.net.InetSocketAddress;
import java.nio.charset.StandardCharsets;
import java.time.Instant;
import java.util.UUID;
import java.util.concurrent.atomic.AtomicReference;

import com.sun.net.httpserver.HttpServer;
import io.micrometer.core.instrument.simple.SimpleMeterRegistry;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.web.client.RestClient;

/** Vérifie les échanges HTTP réels avec un serveur local, sans simulacre du client. */
class DaprAndInventoryClientsTest {

    private HttpServer server;
    private RestClient client;
    private final AtomicReference<String> requestUri = new AtomicReference<>();
    private final AtomicReference<String> requestBody = new AtomicReference<>();
    private volatile int status = 200;
    private volatile String body = "{}";

    @BeforeEach
    void start() throws IOException {
        server = HttpServer.create(new InetSocketAddress(InetAddress.getLoopbackAddress(), 0), 0);
        server.createContext("/", exchange -> {
            requestUri.set(exchange.getRequestURI().toString());
            requestBody.set(new String(exchange.getRequestBody().readAllBytes(), StandardCharsets.UTF_8));
            byte[] bytes = body.getBytes(StandardCharsets.UTF_8);
            exchange.getResponseHeaders().add("Content-Type", "application/json");
            exchange.sendResponseHeaders(status, status == 204 ? -1 : bytes.length);
            if (status != 204) {
                exchange.getResponseBody().write(bytes);
            }
            exchange.close();
        });
        server.start();
        client = RestClient.create("http://127.0.0.1:" + server.getAddress().getPort());
    }

    @AfterEach
    void stop() {
        server.stop(0);
    }

    @Test
    void publieSurLeTopicAvecLeTypeOrderCreated() {
        status = 204;
        SimpleMeterRegistry registry = new SimpleMeterRegistry();
        Order order = order();

        assertTrue(publisher(registry).publish(order));

        assertTrue(requestUri.get().startsWith("/v1.0/publish/order-pubsub/order-events?"), requestUri.get());
        assertTrue(requestUri.get().contains("metadata.cloudevent.type=order.created"), requestUri.get());
        assertTrue(requestBody.get().contains(order.id().toString()), requestBody.get());
        assertFalse(requestBody.get().contains(order.customer()), "le nom du client ne doit pas être diffusé");
        assertEquals(1, registry.get("order.events.published").tag("result", "success").counter().count());
    }

    @Test
    void signaleUnEchecDePublicationSansLeverDException() {
        status = 500;
        SimpleMeterRegistry registry = new SimpleMeterRegistry();

        assertFalse(publisher(registry).publish(order()));

        assertEquals(1, registry.get("order.events.published").tag("result", "error").counter().count());
    }

    @Test
    void renvoieLeStatutDuStock() {
        body = "{\"status\":\"RESERVED\"}";
        assertEquals("RESERVED", new InventoryClient(client).statusOf(UUID.randomUUID()));
    }

    @Test
    void uneCommandePasEncoreTraiteeEstEnAttente() {
        status = 404;
        assertEquals(InventoryClient.PENDING, new InventoryClient(client).statusOf(UUID.randomUUID()));
    }

    @Test
    void unePanneDInventoryDegradeLaReponse() {
        status = 503;
        assertEquals(InventoryClient.UNAVAILABLE, new InventoryClient(client).statusOf(UUID.randomUUID()));
    }

    private OrderEventPublisher publisher(SimpleMeterRegistry registry) {
        return new OrderEventPublisher(client,
                new OrderProperties("v1", "", "", "order-pubsub", "order-events"), registry);
    }

    private static Order order() {
        return new Order(UUID.randomUUID(), "Amine Sridi", "LAPTOP-01", 1, "CREATED", Instant.now());
    }
}
