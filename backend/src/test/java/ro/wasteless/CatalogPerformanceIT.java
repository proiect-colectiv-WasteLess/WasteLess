package ro.wasteless;

import static org.assertj.core.api.Assertions.*;

import jakarta.persistence.EntityManagerFactory;
import java.sql.Timestamp;
import java.util.*;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.transaction.annotation.Transactional;
import ro.wasteless.offer.api.BusinessOfferService;
import ro.wasteless.offer.api.DiscoveryRequest;
import ro.wasteless.offer.infrastructure.DiscoveryService;
import ro.wasteless.support.*;

@Transactional
class CatalogPerformanceIT extends PostgisIntegrationTest {
  @Autowired JdbcTemplate jdbc;
  @Autowired DiscoveryService discovery;
  @Autowired BusinessOfferService businessOffers;
  @Autowired EntityManagerFactory entityManagerFactory;

  @Test
  void discoveryP95StaysBelow300msForTenThousandOffers() {
    var fixtures = new Fixtures(jdbc);
    var owner = fixtures.user();
    var business = fixtures.business(owner);
    fixtures.location(business);
    var category =
        jdbc.queryForObject(
            "insert into offer_categories(slug,display_name) values ('bakery','Bakery') on conflict(slug) do update set is_active=true returning id",
            UUID.class);
    jdbc.update(
        "insert into business_locations(business_id,address_line1,city,country_code,latitude,longitude) select ?,'Performance fixture','Bucharest','RO',44.4268+((g%10)-5)*0.0001,26.1025+((g/10)-5)*0.0001 from generate_series(1,100) g",
        business);
    var query = "Perf-WAS37-" + business;
    jdbc.update(
        """
        insert into offers(business_id,location_id,category_id,title,image_url,original_price,price,quantity_total,quantity_available,pickup_start_at,pickup_end_at)
        select ?,locations.ids[1+(g%101)],?,?||g,'https://example.test/x.png',12,1+(g%10),10,10,cast(? as timestamptz),cast(? as timestamptz)
        from generate_series(1,10000) g cross join (select array_agg(id order by id) as ids from business_locations where business_id=?) locations
        """,
        business,
        category,
        query,
        Timestamp.from(TestFoundation.NOW.plusSeconds(3600)),
        Timestamp.from(TestFoundation.NOW.plusSeconds(7200)),
        business);
    jdbc.execute("analyze offers");
    jdbc.execute("analyze business_locations");
    var sorts = List.of("NEAREST", "BIGGEST_DISCOUNT", "LOWEST_PRICE", "ENDING_SOON");
    var timings = new ArrayList<Double>();
    for (int i = 0; i < 24; i++) {
      long started = System.nanoTime();
      var result =
          discovery.nearby(
              new DiscoveryRequest(
                  44.4268,
                  26.1025,
                  1,
                  query,
                  "bakery",
                  null,
                  null,
                  null,
                  false,
                  sorts.get(i % 4),
                  0,
                  50));
      double elapsed = (System.nanoTime() - started) / 1_000_000.0;
      assertThat(result.totalElements()).isEqualTo(10000);
      assertThat(result.content()).hasSize(50);
      if (i >= 4) timings.add(elapsed);
    }
    Collections.sort(timings);
    double p95 = timings.get((int) Math.ceil(timings.size() * 0.95) - 1);
    System.out.printf(
        java.util.Locale.ROOT,
        "WAS-37 discovery: offers=10000 locations=101 measuredRequests=20 p50Ms=%.2f p95Ms=%.2f%n",
        timings.get(9),
        p95);
    assertThat(p95).as("B10 discovery p95 with 10k offers").isLessThan(300.0);
  }

  @Test
  void businessOfferListQueryCountDoesNotGrowWithPageSize() throws Exception {
    var fixtures = new Fixtures(jdbc);
    var catalog = fixtures.catalog();
    var category = fixtures.category();
    for (int i = 0; i < 30; i++) {
      fixtures.offer(catalog.business(), catalog.location(), category);
    }
    var stats = entityManagerFactory.unwrap(org.hibernate.SessionFactory.class).getStatistics();
    boolean previous = stats.isStatisticsEnabled();
    stats.setStatisticsEnabled(true);
    try (var ignored = TestFoundation.asUser(catalog.owner(), "BUSINESS")) {
      long before = stats.getPrepareStatementCount();
      assertThat(businessOffers.list("ALL", 0, 5).content()).hasSize(5);
      long small = stats.getPrepareStatementCount() - before;
      before = stats.getPrepareStatementCount();
      assertThat(businessOffers.list("ALL", 0, 20).content()).hasSize(20);
      long large = stats.getPrepareStatementCount() - before;
      assertThat(large).as("constant page-query count").isLessThanOrEqualTo(small + 1);
    } finally {
      stats.setStatisticsEnabled(previous);
    }
  }
}
