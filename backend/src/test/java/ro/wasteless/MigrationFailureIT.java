package ro.wasteless;

import static org.assertj.core.api.Assertions.*;

import java.nio.file.*;
import org.flywaydb.core.Flyway;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import org.testcontainers.postgresql.PostgreSQLContainer;
import org.testcontainers.utility.DockerImageName;

class MigrationFailureIT {
  @TempDir Path directory;

  @Test
  void brokenMigrationIsIdentifiedAndBaselineUpgradeWorks() throws Exception {
    try (var db =
        new PostgreSQLContainer(
            DockerImageName.parse("postgis/postgis:16-3.4")
                .asCompatibleSubstituteFor("postgres"))) {
      db.start();
      var first =
          Flyway.configure()
              .dataSource(db.getJdbcUrl(), db.getUsername(), db.getPassword())
              .locations("classpath:db/migration")
              .target("2")
              .load();
      first.migrate();
      var upgrade =
          Flyway.configure()
              .dataSource(db.getJdbcUrl(), db.getUsername(), db.getPassword())
              .locations("classpath:db/migration")
              .load();
      upgrade.migrate();
      assertThat(
              java.util.Arrays.stream(upgrade.info().applied())
                  .map(m -> m.getScript())
                  .filter(script -> script.startsWith("V"))
                  .toList())
          .containsExactly(
              "V1__identity.sql",
              "V2__catalog.sql",
              "V3__orders_payments.sql",
              "V4__search_indexes.sql",
              "V5__order_indexes.sql",
              "V6__four_digit_pickup_codes.sql",
              "V7__ml_analytics.sql",
              "V8__platform_query_indexes.sql",
              "V9__ml_publication_snapshots.sql");
      Files.writeString(directory.resolve("V10__deliberately_broken.sql"), "THIS IS NOT SQL;");
      var broken =
          Flyway.configure()
              .dataSource(db.getJdbcUrl(), db.getUsername(), db.getPassword())
              .locations("classpath:db/migration", "filesystem:" + directory)
              .load();
      assertThatThrownBy(broken::migrate).hasStackTraceContaining("V10__deliberately_broken.sql");
    }
  }
}
