package ro.wasteless.payment.infrastructure;

import io.micrometer.core.instrument.Gauge;
import io.micrometer.core.instrument.binder.MeterBinder;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.jdbc.core.JdbcTemplate;

@Configuration
public class RefundMetrics {
  @Bean
  MeterBinder refundFailures(JdbcTemplate jdbc) {
    return registry ->
        Gauge.builder(
                "refunds.failed",
                jdbc,
                database ->
                    database.queryForObject(
                        "select count(*) from refunds where status='FAILED'", Long.class))
            .description("Outstanding failed refunds")
            .register(registry);
  }
}
