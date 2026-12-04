package ro.wasteless.user.internal;

import io.micrometer.core.instrument.MeterRegistry;
import java.sql.Timestamp;
import java.time.Clock;
import java.time.temporal.ChronoUnit;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Component;
import org.springframework.transaction.support.TransactionTemplate;

@Component
class RetentionJob {
  private final JdbcTemplate jdbc;
  private final TransactionTemplate transaction;
  private final Clock clock;
  private final MeterRegistry metrics;

  RetentionJob(
      JdbcTemplate jdbc, TransactionTemplate transaction, Clock clock, MeterRegistry metrics) {
    this.jdbc = jdbc;
    this.transaction = transaction;
    this.clock = clock;
    this.metrics = metrics;
  }

  @Scheduled(cron = "${app.retention-cron:0 15 3 * * *}", zone = "UTC")
  void purge() {
    var instant = clock.instant();
    var now = Timestamp.from(instant);
    try {
      Integer count =
          transaction.execute(
              status -> {
                int deleted = jdbc.update("DELETE FROM refresh_tokens WHERE expires_at <= ?", now);
                deleted +=
                    jdbc.update(
                        "DELETE FROM password_reset_tokens WHERE expires_at <= ? OR used_at <= ?",
                        now,
                        now);
                deleted +=
                    jdbc.update(
                        "DELETE FROM email_verification_tokens WHERE expires_at <= ? OR used_at <= ?",
                        now,
                        now);
                deleted += jdbc.update("DELETE FROM idempotency_keys WHERE expires_at <= ?", now);
                deleted +=
                    jdbc.update(
                        "DELETE FROM user_locations AS l USING users AS u WHERE l.user_id = u.id AND (l.updated_at <= ? OR NOT u.location_sharing_enabled OR u.status = 'DELETED')",
                        Timestamp.from(instant.minus(30, ChronoUnit.DAYS)));
                return deleted;
              });
      metrics.counter("wasteless.retention.rows.removed").increment(count);
      metrics.counter("wasteless.retention.runs", "outcome", "success").increment();
    } catch (RuntimeException failure) {
      metrics.counter("wasteless.retention.runs", "outcome", "failure").increment();
      throw failure;
    }
  }
}
