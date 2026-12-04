package ro.wasteless.common.port;

import java.math.BigDecimal;
import java.time.Instant;
import java.util.List;
import java.util.UUID;

/**
 * M1 scoring contract. No titles, business identifiers, customer data or framework types cross it.
 */
public interface SalesPredictionPort {
  List<Forecast> forecastsFor(UUID businessId, List<ScoringOffer> offers);

  record ScoringOffer(
      UUID offerId,
      BigDecimal price,
      BigDecimal originalPrice,
      String category,
      int quantityTotal,
      int quantityAvailable,
      Instant pickupStart,
      Instant pickupEnd,
      Instant createdAt,
      Instant scoredAt) {
    public ScoringOffer {
      java.util.Objects.requireNonNull(offerId);
      java.util.Objects.requireNonNull(price);
      java.util.Objects.requireNonNull(createdAt);
      java.util.Objects.requireNonNull(scoredAt);
      java.util.Objects.requireNonNull(pickupStart);
      java.util.Objects.requireNonNull(pickupEnd);
      if (category == null
          || category.isBlank()
          || category.length() > 100
          || price.signum() < 0
          || (originalPrice != null && originalPrice.signum() < 0)
          || quantityTotal < 0
          || quantityAvailable < 0
          || quantityAvailable > quantityTotal
          || createdAt.isAfter(scoredAt)
          || !pickupEnd.isAfter(pickupStart))
        throw new IllegalArgumentException("Invalid M1 scoring offer");
    }
  }

  enum RiskLevel {
    LOW,
    MEDIUM,
    HIGH
  }

  record Forecast(
      UUID offerId,
      BigDecimal expectedLeftoverUnits,
      BigDecimal unsoldProbability,
      RiskLevel riskLevel,
      String modelVersion,
      boolean degraded,
      Instant generatedAt) {}
}
