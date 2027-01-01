package org.sirantar.recadero;

import org.springframework.boot.test.context.TestConfiguration;
import org.springframework.boot.testcontainers.service.connection.ServiceConnection;
import org.springframework.context.annotation.Bean;
import org.testcontainers.containers.GenericContainer;
import org.testcontainers.containers.PostgreSQLContainer;
import org.testcontainers.utility.DockerImageName;

/**
 * Shared Testcontainers setup for integration tests.
 *
 * <p>The containers are declared as {@link ServiceConnection} beans, so Spring
 * Boot derives the datasource and Redis connection details from them and
 * ignores the placeholder values in {@code application-test.yml}.
 * A {@code @DynamicPropertySource} method here would not work: Spring only
 * reads those on the test class hierarchy, not on an imported configuration
 * (see #42). Spring caches the context, so the containers are started once
 * and reused by every test that shares the same configuration.
 */
@TestConfiguration(proxyBeanMethods = false)
public class TestcontainersConfiguration {

  @Bean
  @ServiceConnection
  PostgreSQLContainer<?> postgresContainer() {
    return new PostgreSQLContainer<>(DockerImageName.parse("postgres:16.2-alpine"))
        .withDatabaseName("recadero_test")
        .withUsername("recadero")
        .withPassword("recadero123");
  }

  @Bean
  @ServiceConnection(name = "redis")
  GenericContainer<?> redisContainer() {
    return new GenericContainer<>(DockerImageName.parse("redis:7.2-alpine"))
        .withExposedPorts(6379);
  }
}
