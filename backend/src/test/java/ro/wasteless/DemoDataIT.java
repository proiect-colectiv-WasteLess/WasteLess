package ro.wasteless;

import static org.assertj.core.api.Assertions.*;

import org.flywaydb.core.Flyway;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.crypto.bcrypt.BCryptPasswordEncoder;
import ro.wasteless.support.PostgisIntegrationTest;

class DemoDataIT extends PostgisIntegrationTest {
  @Autowired JdbcTemplate jdbc;

  @Test
  void productionDatabaseHasNoDemoAccounts() {
    assertThat(
            jdbc.queryForObject(
                "select count(*) from users where email in ('noa@wasteless.app','freshbakery@wasteless.app')",
                Integer.class))
        .isZero();
  }

  @Test
  void devSeedsAreRepeatableAndFinanciallyConsistent() {
    String schema = "demo_" + java.util.UUID.randomUUID().toString().replace("-", "");
    var flyway =
        Flyway.configure()
            .dataSource(DB.getJdbcUrl(), DB.getUsername(), DB.getPassword())
            .schemas(schema)
            .locations("classpath:db/migration", "classpath:db/dev")
            .placeholders(java.util.Map.of("demoSeedEnabled", "true", "mlSchema", schema + "_ml"))
            .load();
    try {
      flyway.migrate();
      flyway.migrate();
      var data =
          new org.springframework.jdbc.datasource.SingleConnectionDataSource(
              DB.getJdbcUrl(), DB.getUsername(), DB.getPassword(), true);
      try {
        var db = new JdbcTemplate(data);
        db.execute("set search_path to " + schema + ",public");
        assertThat(
                db.queryForObject(
                    "select count(*) from orders where status='ACTIVE'", Integer.class))
            .isEqualTo(3);
        assertThat(
                db.queryForObject(
                    "select count(*) from orders where status='COMPLETED'", Integer.class))
            .isEqualTo(3);
        assertThat(
                db.queryForObject(
                    "select count(*) from orders where status='CANCELED'", Integer.class))
            .isEqualTo(1);
        assertThat(db.queryForObject("select count(*) from payments", Integer.class)).isEqualTo(7);
        assertThat(
                db.queryForObject(
                    "select count(*) from refunds where status='SUCCEEDED'", Integer.class))
            .isEqualTo(1);
        assertThat(db.queryForObject("select count(*) from offers", Integer.class)).isEqualTo(4);
        var hash =
            db.queryForObject(
                "select password_hash from users where email='noa@wasteless.app'", String.class);
        assertThat(new BCryptPasswordEncoder().matches("WasteLess-Dev-Only-2026!", hash)).isTrue();
        assertThat(
                db.queryForObject(
                    "select count(*) from orders o join payments p on p.order_id=o.id where p.amount<>o.total_price",
                    Integer.class))
            .isZero();
        db.update(
            """
            UPDATE offers SET status = 'EXPIRED',
              pickup_start_at = now() - interval '2 hours',
              pickup_end_at = now() - interval '1 hour'
            WHERE title = 'Bakery surprise bag'
            """);
        db.execute("SET ROLE ml_reader");
        try {
          assertThat(
                  db.queryForObject(
                      "SELECT leftover_units FROM " + schema + "_ml.v_offer_outcomes",
                      Integer.class))
              .isEqualTo(17);
          for (String table : java.util.List.of("users", "refresh_tokens", "payments")) {
            assertThatThrownBy(
                    () ->
                        db.queryForObject(
                            "SELECT count(*) FROM " + schema + "." + table, Integer.class))
                .isInstanceOf(org.springframework.dao.DataAccessException.class);
          }
        } finally {
          db.execute("RESET ROLE");
        }
        var customer =
            db.queryForObject(
                "SELECT id FROM users WHERE email = 'noa@wasteless.app'", java.util.UUID.class);
        db.update("UPDATE users SET status = 'DELETED' WHERE id = ?", customer);
        assertThat(
                db.queryForObject(
                    "SELECT email::text FROM users WHERE id = ?", String.class, customer))
            .isEqualTo(customer + "@deleted.wasteless.invalid");
        assertThat(
                db.queryForObject(
                    "SELECT count(*) FROM orders WHERE customer_user_id = ?",
                    Integer.class,
                    customer))
            .isEqualTo(7);
      } finally {
        new JdbcTemplate(data).execute("DROP SCHEMA IF EXISTS " + schema + "_ml CASCADE");
        data.destroy();
      }
    } finally {
      Flyway.configure()
          .dataSource(DB.getJdbcUrl(), DB.getUsername(), DB.getPassword())
          .schemas(schema)
          .schemas(schema, schema + "_ml")
          .cleanDisabled(false)
          .load()
          .clean();
    }
  }
}
