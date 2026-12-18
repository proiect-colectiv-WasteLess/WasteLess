package ro.wasteless.offer.prediction;

import java.io.IOException;
import java.math.*;
import java.time.*;
import java.util.*;
import org.springframework.core.io.ResourceLoader;
import org.springframework.stereotype.Component;
import ro.wasteless.common.port.SalesPredictionPort.*;
import tools.jackson.databind.JsonNode;
import tools.jackson.databind.json.JsonMapper;

/** Consumes M5's exported table, using the exact UTC grouping, clipping and M1 risk rules. */
@Component
public class HeuristicPredictor {
  private record Coefficients(BigDecimal share, BigDecimal probability) {}

  private final Map<String, Coefficients> groups = new HashMap<>();
  private final Coefficients defaults;
  private final String version;
  private final Clock clock;

  public HeuristicPredictor(
      PredictionSettings settings, ResourceLoader loader, JsonMapper mapper, Clock clock) {
    this.clock = clock;
    version = settings.fallbackVersion();
    try (var input = loader.getResource(settings.fallbackTable()).getInputStream()) {
      var table = mapper.readTree(input);
      if (table.path("schemaVersion").asInt() != 1)
        throw new IllegalArgumentException("Unsupported M5 fallback schema");
      validateThreshold(table, "HIGH", "probability", "0.60");
      validateThreshold(table, "HIGH", "stockFraction", "0.50");
      validateThreshold(table, "MEDIUM", "probability", "0.30");
      validateThreshold(table, "MEDIUM", "stockFraction", "0.25");
      defaults = coefficients(table.path("default"));
      if (!table.path("groups").isArray()) throw new IllegalArgumentException("Missing M5 groups");
      for (var group : table.path("groups")) {
        int hour = group.path("pickupHour").asInt(-1);
        String category = group.path("category").asString("");
        if (hour < 0
            || hour > 23
            || category.isBlank()
            || groups.put(category + ":" + hour, coefficients(group)) != null)
          throw new IllegalArgumentException("Invalid or duplicate M5 group");
      }
    } catch (IOException e) {
      throw new IllegalStateException("Cannot read versioned M5 fallback table", e);
    }
  }

  private static void validateThreshold(
      JsonNode table, String level, String field, String expected) {
    var value = table.path("riskThresholds").path(level).path(field);
    if (!value.isNumber() || value.decimalValue().compareTo(new BigDecimal(expected)) != 0)
      throw new IllegalArgumentException("M5 risk thresholds differ from M1");
  }

  private static Coefficients coefficients(JsonNode node) {
    var share = unit(node.path("leftoverShare"));
    var probability = unit(node.path("unsold"));
    return new Coefficients(share, probability);
  }

  private static BigDecimal unit(JsonNode value) {
    if (!value.isNumber()) throw new IllegalArgumentException("Missing M5 coefficient");
    var number = value.decimalValue();
    if (number.signum() < 0 || number.compareTo(BigDecimal.ONE) > 0)
      throw new IllegalArgumentException("M5 coefficient outside [0,1]");
    return number;
  }

  public List<Forecast> predict(List<ScoringOffer> offers) {
    var generated = clock.instant();
    return offers.stream()
        .map(
            o -> {
              var stock = BigDecimal.valueOf(o.quantityAvailable());
              var coefficient =
                  groups.getOrDefault(
                      o.category() + ":" + o.pickupStart().atZone(ZoneOffset.UTC).getHour(),
                      defaults);
              var units = stock.multiply(coefficient.share()).max(BigDecimal.ZERO).min(stock);
              var probability =
                  o.quantityAvailable() == 0 ? BigDecimal.ZERO : coefficient.probability();
              if (!o.scoredAt().isBefore(o.pickupEnd())) {
                units = stock;
                probability = stock.signum() == 0 ? BigDecimal.ZERO : BigDecimal.ONE;
              }
              return new Forecast(
                  o.offerId(),
                  units,
                  probability,
                  risk(units, probability, o.quantityAvailable()),
                  version,
                  true,
                  generated);
            })
        .toList();
  }

  public static RiskLevel risk(BigDecimal units, BigDecimal probability, int stock) {
    if (stock == 0) return RiskLevel.LOW;
    var available = BigDecimal.valueOf(stock);
    if (probability.compareTo(new BigDecimal("0.60")) >= 0
        || units.compareTo(available.multiply(new BigDecimal("0.50"))) >= 0) return RiskLevel.HIGH;
    if (probability.compareTo(new BigDecimal("0.30")) >= 0
        || units.compareTo(available.multiply(new BigDecimal("0.25"))) >= 0)
      return RiskLevel.MEDIUM;
    return RiskLevel.LOW;
  }
}
