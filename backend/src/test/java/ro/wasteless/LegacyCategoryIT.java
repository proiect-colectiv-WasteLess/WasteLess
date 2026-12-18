package ro.wasteless;

import static org.assertj.core.api.Assertions.*;

import java.math.BigDecimal;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.transaction.annotation.Transactional;
import ro.wasteless.offer.api.*;
import ro.wasteless.offer.infrastructure.DiscoveryService;
import ro.wasteless.support.*;

@Transactional
class LegacyCategoryIT extends PostgisIntegrationTest {
  @Autowired JdbcTemplate jdbc;
  @Autowired BusinessOfferService businessOffers;
  @Autowired CategoryController categories;
  @Autowired DiscoveryService discovery;
  @Autowired OfferPredictionService predictions;

  @Test
  void existingFruitSeedSupportsCanonicalSlugsAndFlutterNames() throws Exception {
    jdbc.update(
        "insert into offer_categories(slug,display_name) values ('fruitAndVeg','Fruit and vegetables') on conflict(slug) do update set is_active=true");
    var fixtures = new Fixtures(jdbc);
    var owner = fixtures.user();
    var business = fixtures.business(owner);
    fixtures.location(business);
    try (var ignored = TestFoundation.asUser(owner, "BUSINESS")) {
      var offer =
          businessOffers.create(
              new OfferInput(
                  "Fruit rescue bag",
                  "fruit-and-veg",
                  "",
                  new BigDecimal("12.00"),
                  new BigDecimal("4.00"),
                  10,
                  TestFoundation.NOW.plusSeconds(3600),
                  TestFoundation.NOW.plusSeconds(7200),
                  "https://example.test/x.png",
                  null,
                  "EUR"));
      assertThat(categories.list()).anyMatch(c -> c.slug().equals("fruit-and-veg"));
      for (var category : java.util.List.of("fruit-and-veg", "fruitAndVeg")) {
        var page =
            discovery.nearby(
                new DiscoveryRequest(
                    44.4268, 26.1025, 1, null, category, null, null, null, false, "NEAREST", 0,
                    20));
        assertThat(page.content())
            .anyMatch(d -> d.id().equals(offer.id()) && d.category().equals("fruitAndVeg"));
        assertThat(predictions.list("ACTIVE", category, 0, 20).content()).hasSize(1);
      }
    }
  }
}
