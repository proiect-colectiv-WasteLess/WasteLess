package ro.wasteless.offer.api;

import java.math.BigDecimal;
import java.time.Instant;
import java.util.UUID;
import ro.wasteless.common.port.SalesPredictionPort.*;

public record OfferPredictionResponse(
    UUID offerId,
    String title,
    int available,
    BigDecimal expectedLeftoverUnits,
    BigDecimal unsoldProbability,
    RiskLevel riskLevel,
    String modelVersion,
    boolean degraded,
    Instant generatedAt) {}
