package ro.wasteless;

import static org.assertj.core.api.Assertions.assertThat;

import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.transaction.annotation.Transactional;
import ro.wasteless.support.Fixtures;
import ro.wasteless.support.PostgisIntegrationTest;

@Transactional
class MlAnalyticsIT extends PostgisIntegrationTest {
  @Autowired JdbcTemplate jdbc;

  @Test
  void roleCanReadOnlyCuratedViewsAndExpiredStockStaysStable() {
    var fixtures = new Fixtures(jdbc);
    var catalog = fixtures.catalog();
    var customer = fixtures.user();
    var order = fixtures.order(customer, catalog.business(), catalog.location(), catalog.offer());

    jdbc.update(
        "update offers set quantity_available=9, pickup_start_at=now()-interval '2 hours', pickup_end_at=now()-interval '1 hour' where id=?",
        catalog.offer());
    jdbc.update("update offers set status='EXPIRED' where id=?", catalog.offer());
    jdbc.update("update orders set status='CANCELED', canceled_at=now() where id=?", order);
    jdbc.update("update offers set quantity_available=10 where id=?", catalog.offer());
    for (String view :
        new String[] {"v_offer_outcomes", "v_order_velocity", "v_business_sell_through"}) {
      assertThat(
              jdbc.queryForObject(
                  "select has_table_privilege('ml_reader', ?, 'SELECT')",
                  Boolean.class,
                  "ml." + view))
          .isTrue();
    }
    for (String table : new String[] {"users", "refresh_tokens", "payments", "orders", "offers"}) {
      assertThat(
              jdbc.queryForObject(
                  "select has_table_privilege('ml_reader', ?, 'SELECT')",
                  Boolean.class,
                  "public." + table))
          .isFalse();
    }
    assertThat(
            jdbc.queryForObject(
                "select has_table_privilege('ml_reader', 'ml.offer_expiry_stock', 'SELECT')",
                Boolean.class))
        .isFalse();
    jdbc.execute("set local role ml_reader");
    try {
      assertThat(
              jdbc.queryForObject(
                  "select leftover_units from ml.v_offer_outcomes where offer_id=?",
                  Integer.class,
                  catalog.offer()))
          .isEqualTo(9);
      assertThat(
              jdbc.queryForObject(
                  "select unsold_flag from ml.v_offer_outcomes where offer_id=?",
                  Boolean.class,
                  catalog.offer()))
          .isTrue();
      assertThat(
              jdbc.queryForObject(
                  "select sum(order_count) from ml.v_order_velocity where offer_id=?",
                  Long.class,
                  catalog.offer()))
          .isEqualTo(1L);
    } finally {
      jdbc.execute("reset role");
    }
  }
}
