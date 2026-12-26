package tn.enit.orders;

import java.net.http.HttpClient;
import java.time.Clock;
import java.time.Duration;

import org.springframework.boot.SpringApplication;
import org.springframework.boot.autoconfigure.SpringBootApplication;
import org.springframework.boot.context.properties.ConfigurationPropertiesScan;
import org.springframework.context.annotation.Bean;
import org.springframework.http.client.JdkClientHttpRequestFactory;
import org.springframework.scheduling.annotation.EnableScheduling;
import org.springframework.web.client.RestClient;

@SpringBootApplication
@ConfigurationPropertiesScan
@EnableScheduling
public class OrderServiceApplication {

    public static void main(String[] args) {
        SpringApplication.run(OrderServiceApplication.class, args);
    }

    @Bean
    Clock clock() {
        return Clock.systemUTC();
    }

    /** API HTTP locale du sidecar Dapr : seul point de contact du service avec la messagerie. */
    @Bean
    RestClient daprClient(OrderProperties properties) {
        return restClient(properties.daprUrl(), Duration.ofSeconds(3));
    }

    /** Appel synchrone vers Inventory Service : il traverse le maillage Istio (mTLS, autorisation, métriques). */
    @Bean
    RestClient inventoryRestClient(OrderProperties properties) {
        return restClient(properties.inventoryUrl(), Duration.ofSeconds(1));
    }

    private static RestClient restClient(String baseUrl, Duration timeout) {
        HttpClient http = HttpClient.newBuilder()
                .version(HttpClient.Version.HTTP_1_1)
                .connectTimeout(timeout)
                .build();
        JdkClientHttpRequestFactory factory = new JdkClientHttpRequestFactory(http);
        factory.setReadTimeout(timeout);
        return RestClient.builder().baseUrl(baseUrl).requestFactory(factory).build();
    }
}
