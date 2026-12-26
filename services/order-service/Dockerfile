# syntax=docker/dockerfile:1
ARG BUILD_IMAGE=maven:3.10.3-eclipse-temurin-21-noble
ARG RUNTIME_IMAGE=eclipse-temurin:21-jre-noble

FROM ${BUILD_IMAGE} AS build
WORKDIR /build
# Les dépendances forment une couche séparée : modifier le code ne les retélécharge pas.
COPY pom.xml .
RUN mvn -B -q dependency:go-offline
COPY src ./src
RUN mvn -B -q package && \
    java -Djarmode=tools -jar target/order-service.jar extract --layers --destination extracted

FROM ${RUNTIME_IMAGE}
WORKDIR /srv
COPY --from=build /build/extracted/dependencies/ ./
COPY --from=build /build/extracted/spring-boot-loader/ ./
COPY --from=build /build/extracted/snapshot-dependencies/ ./
COPY --from=build /build/extracted/application/ ./
# La version est figée dans l'image : order-service:1.0.0 est toujours v1, order-service:2.0.0 toujours v2.
ARG APP_VERSION=v1
ENV APP_VERSION=${APP_VERSION} \
    JAVA_TOOL_OPTIONS="-XX:MaxRAMPercentage=70 -XX:+UseSerialGC -XX:+ExitOnOutOfMemoryError"
USER 10001:10001
EXPOSE 8080
CMD ["java", "-jar", "order-service.jar"]
