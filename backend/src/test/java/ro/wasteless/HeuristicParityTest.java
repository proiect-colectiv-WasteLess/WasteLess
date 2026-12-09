package ro.wasteless;

import static org.assertj.core.api.Assertions.*;

import java.math.BigDecimal;
import java.time.*;
import java.util.List;
import org.junit.jupiter.api.Test;
import org.springframework.core.io.DefaultResourceLoader;
import ro.wasteless.common.port.SalesPredictionPort.*;
import ro.wasteless.offer.prediction.*;
import tools.jackson.databind.json.JsonMapper;

class HeuristicParityTest {
  @Test
  void fallbackBytesMatchTheirRecordedProvenance() throws Exception {
    var loader = new DefaultResourceLoader();
    var mapper = JsonMapper.builder().build();
    try (var table = loader.getResource("classpath:prediction/fallback-v1.json").getInputStream();
        var metadata =
            loader
                .getResource("classpath:prediction/fallback-v1-provenance.json")
                .getInputStream()) {
      var provenance = mapper.readTree(metadata);
      var hash =
          java.util.HexFormat.of()
              .formatHex(
                  java.security.MessageDigest.getInstance("SHA-256").digest(table.readAllBytes()));
      assertThat(hash).isEqualTo(provenance.path("tableSha256").asString());
      assertThat(provenance.path("sourceCommit").asString())
          .isEqualTo("d181e6e8e5bd415fb5dec49c0d095ef249623d79");
    }
  }

  @Test
  void javaMatchesUnchangedPythonM5ForCategoriesZeroStockAndObservedOutcomes() throws Exception {
    var mapper = JsonMapper.builder().build();
    var loader = new DefaultResourceLoader();
    var settings =
        new PredictionSettings(
            false,
            "http://localhost:8000",
            500,
            300,
            500,
            5,
            30,
            "",
            "classpath:prediction/fallback-v1.json",
            "m5-synthetic-d181e6e-v1");
    var fallback =
        new HeuristicPredictor(
            settings,
            loader,
            mapper,
            Clock.fixed(Instant.parse("2026-12-04T12:00:00Z"), ZoneOffset.UTC));
    try (var input = loader.getResource("classpath:prediction/m5-parity.json").getInputStream()) {
      var cases = mapper.readTree(input);
      assertThat(cases.size()).isEqualTo(10);
      for (var example : cases) {
        var offer = mapper.treeToValue(example.get("offer"), ScoringOffer.class);
        var actual = fallback.predict(List.of(offer)).getFirst();
        assertThat(actual.expectedLeftoverUnits().doubleValue())
            .isCloseTo(example.get("expectedLeftoverUnits").asDouble(), within(1e-8));
        assertThat(actual.unsoldProbability().doubleValue())
            .isCloseTo(example.get("unsoldProbability").asDouble(), within(1e-8));
        assertThat(actual.riskLevel().name()).isEqualTo(example.get("riskLevel").asString());
      }
    }
  }

  @Test
  void riskThresholdsAreInclusiveAndZeroStockIsLow() {
    assertThat(HeuristicPredictor.risk(new BigDecimal("5"), BigDecimal.ZERO, 10))
        .isEqualTo(RiskLevel.HIGH);
    assertThat(HeuristicPredictor.risk(BigDecimal.ZERO, new BigDecimal("0.60"), 10))
        .isEqualTo(RiskLevel.HIGH);
    assertThat(HeuristicPredictor.risk(new BigDecimal("2.5"), BigDecimal.ZERO, 10))
        .isEqualTo(RiskLevel.MEDIUM);
    assertThat(HeuristicPredictor.risk(BigDecimal.ZERO, new BigDecimal("0.30"), 10))
        .isEqualTo(RiskLevel.MEDIUM);
    assertThat(HeuristicPredictor.risk(BigDecimal.ZERO, BigDecimal.ZERO, 0))
        .isEqualTo(RiskLevel.LOW);
  }
}
