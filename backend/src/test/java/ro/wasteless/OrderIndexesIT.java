package ro.wasteless;

import static org.assertj.core.api.Assertions.assertThat;

import java.util.Arrays;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.transaction.annotation.Transactional;
import ro.wasteless.support.Fixtures;
import ro.wasteless.support.PostgisIntegrationTest;

class OrderIndexesIT extends PostgisIntegrationTest {
  private static final String CUSTOMER_ORDERS =
      """
      SELECT id, reference, total_price, created_at FROM orders
      WHERE customer_user_id = ? AND status = 'ACTIVE'
      ORDER BY created_at DESC LIMIT 25
      """;
  private static final String BUSINESS_ORDERS =
      """
      SELECT id, reference, total_price, created_at FROM orders
      WHERE business_id = ? AND status = 'ACTIVE'
      ORDER BY created_at DESC LIMIT 25
      """;
  @Autowired JdbcTemplate jdbc;

  @Test
  @Transactional
  void activeOrderListsUseTheirCompositeIndexesAtOneHundredThousandOrders() {
    var fixtures = new Fixtures(jdbc);
    var background = fixtures.catalog();
    var target = fixtures.catalog();
    var customer = fixtures.user();
    loadOrders(background, background.owner(), 99_900);
    loadOrders(target, customer, 100);
    jdbc.execute("ANALYZE orders");
    verifyList(CUSTOMER_ORDERS, customer, "ix_orders_customer_status");
    verifyList(BUSINESS_ORDERS, target.business(), "ix_orders_business_status");
  }

  private void loadOrders(Fixtures.Catalog catalog, UUID customer, int count) {
    jdbc.update(
        """
        INSERT INTO orders (reference, customer_user_id, business_id, business_location_id,
          offer_id, status, quantity, unit_price, original_unit_price, total_price,
          item_name, business_name, pickup_start_at, pickup_end_at, pickup_code, created_at)
        SELECT 'BM' || nextval('order_reference_seq'), ?, ?, ?, ?,
          CASE g % 3 WHEN 0 THEN 'COMPLETED' WHEN 1 THEN 'ACTIVE' ELSE 'CANCELED' END,
          1, 4, 12, 4, 'Bag', 'Bakery', now(), now() + interval '1 hour', '123456',
          now() - g * interval '1 minute'
        FROM generate_series(1, ?) g
        """,
        customer, catalog.business(), catalog.location(), catalog.offer(), count);
  }

  private void verifyList(String query, UUID owner, String index) {
    var plan =
        String.join(
            "\n", jdbc.queryForList("EXPLAIN (ANALYZE, BUFFERS) " + query, String.class, owner));
    assertThat(plan).contains(index);
    assertThat(jdbc.queryForList(query, owner)).hasSize(25);
    var times = new long[50];
    for (int i = 0; i < times.length; i++) {
      long start = System.nanoTime();
      jdbc.queryForList(query, owner);
      times[i] = System.nanoTime() - start;
    }
    Arrays.sort(times);
    double p95Millis = times[47] / 1_000_000.0;
    System.out.printf(
        "%s JDBC p50 %.2f ms, p95 %.2f ms%n%s%n", index, times[24] / 1_000_000.0, p95Millis, plan);
    assertThat(p95Millis).isLessThan(200.0);
  }
}
