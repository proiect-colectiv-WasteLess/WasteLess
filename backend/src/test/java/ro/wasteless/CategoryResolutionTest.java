package ro.wasteless;

import static org.assertj.core.api.Assertions.*;
import static org.mockito.Mockito.*;

import jakarta.validation.Validator;
import java.math.BigDecimal;
import java.time.*;
import java.util.*;
import org.junit.jupiter.api.Test;
import ro.wasteless.business.api.CatalogValidationException;
import ro.wasteless.business.domain.BusinessLocation;
import ro.wasteless.business.infrastructure.BusinessLocationRepository;
import ro.wasteless.offer.api.*;
import ro.wasteless.offer.domain.*;
import ro.wasteless.offer.infrastructure.OfferCategoryRepository;

class CategoryResolutionTest {
  @Test
  void exactSlugWinsOverAnotherCategoriesDisplayName() {
    var categories = mock(OfferCategoryRepository.class);
    var locations = mock(BusinessLocationRepository.class);
    var validator = mock(Validator.class);
    var now = Instant.parse("2026-12-04T12:00:00Z");
    var business = UUID.randomUUID();
    var expected = UUID.randomUUID();
    var fake = category(UUID.randomUUID(), "000-unrelated", "Bakery");
    var canonical = category(expected, "bakery", "Bakery");
    when(categories.findByIsActiveTrueOrderBySortOrderAscSlugAsc())
        .thenReturn(List.of(fake, canonical));
    var location = new BusinessLocation();
    location.id = UUID.randomUUID();
    location.addressLine1 = "Street";
    location.city = "Bucharest";
    location.countryCode = "RO";
    when(locations.findByBusinessIdAndIsPrimaryTrue(business)).thenReturn(Optional.of(location));
    var rules = new OfferRules(validator, categories, locations, Clock.fixed(now, ZoneOffset.UTC));
    var offer = new Offer();
    rules.apply(offer, business, input("bakery", now));
    assertThat(offer.categoryId).isEqualTo(expected);
    assertThatThrownBy(() -> rules.apply(new Offer(), business, input("Bakery", now)))
        .isInstanceOf(CatalogValidationException.class)
        .hasMessage("Invalid request");
  }

  static OfferCategory category(UUID id, String slug, String label) {
    var c = mock(OfferCategory.class);
    when(c.getId()).thenReturn(id);
    when(c.getSlug()).thenReturn(slug);
    when(c.getDisplayName()).thenReturn(label);
    return c;
  }

  static OfferInput input(String category, Instant now) {
    return new OfferInput(
        "Bakery bag",
        category,
        "",
        new BigDecimal("12.00"),
        new BigDecimal("4.00"),
        10,
        now.plusSeconds(3600),
        now.plusSeconds(7200),
        "https://example.test/x.png",
        null,
        "EUR");
  }
}
