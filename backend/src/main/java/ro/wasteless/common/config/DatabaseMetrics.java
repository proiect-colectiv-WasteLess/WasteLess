package ro.wasteless.common.config;

import io.micrometer.core.instrument.Gauge;
import io.micrometer.core.instrument.binder.MeterBinder;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.dao.DataAccessException;
import org.springframework.jdbc.core.JdbcTemplate;

@Configuration
public class DatabaseMetrics {
  @Bean
  MeterBinder databaseAvailability(JdbcTemplate jdbc) {
    return registry ->
        Gauge.builder(
                "database.up",
                jdbc,
                database -> {
                  try {
                    return database.queryForObject("select 1", Integer.class);
                  } catch (DataAccessException failure) {
                    return 0;
                  }
                })
            .description("Database query availability")
            .register(registry);
  }
}
