package ro.wasteless;

import static com.github.tomakehurst.wiremock.client.WireMock.*;
import static com.github.tomakehurst.wiremock.core.WireMockConfiguration.options;
import static org.assertj.core.api.Assertions.*;
import static org.mockito.Mockito.*;

import com.github.tomakehurst.wiremock.WireMockServer;
import io.micrometer.core.instrument.simple.SimpleMeterRegistry;
import java.io.IOException;
import java.math.BigDecimal;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.time.*;
import java.util.*;
import java.util.concurrent.*;
import org.junit.jupiter.api.*;
import org.springframework.core.io.DefaultResourceLoader;
import ro.wasteless.common.port.SalesPredictionPort.*;
import ro.wasteless.offer.prediction.*;
import tools.jackson.databind.json.JsonMapper;

class PredictionResilienceTest {
  WireMockServer server;
  final JsonMapper mapper = JsonMapper.builder().build();
  final UUID business = UUID.randomUUID();
  MutableClock clock;
  ResilientPredictionAdapter client;
  SimpleMeterRegistry metrics;
  ScoringOffer offer;

  @BeforeAll
  static void warmUpHttpStack() {
    // The adapter enforces a 500 ms production budget. On a cold JVM the first request
    // spends most of it loading the JDK HTTP client, which made the strict request-count
    // assertions flaky; a refused local connection warms the stack without a server.
    try {
      HttpClient.newHttpClient()
          .send(
              HttpRequest.newBuilder(URI.create("http://127.0.0.1:1/")).build(),
              HttpResponse.BodyHandlers.discarding());
    } catch (IOException ignored) {
      // Connection refused is expected here.
    } catch (InterruptedException e) {
      Thread.currentThread().interrupt();
    }
  }

  @BeforeEach
  void setup() {
    server = new WireMockServer(options().dynamicPort());
    server.start();
    clock = new MutableClock(Instant.parse("2026-12-04T12:00:00Z"));
    metrics = new SimpleMeterRegistry();
    offer =
        new ScoringOffer(
            UUID.randomUUID(),
            new BigDecimal("4.00"),
            new BigDecimal("12.00"),
            "bakery",
            10,
            10,
            clock.instant().plusSeconds(3600),
            clock.instant().plusSeconds(7200),
            clock.instant().minusSeconds(3600),
            clock.instant());
    client = client(true, 500, 500);
  }

  ResilientPredictionAdapter client(boolean enabled, int timeout, int cacheEntries) {
    var config =
        new PredictionSettings(
            enabled,
            server.baseUrl(),
            timeout,
            300,
            cacheEntries,
            2,
            30,
            "0.1.0",
            "classpath:prediction/fallback-v1.json",
            "m5-synthetic-d181e6e-v1");
    return new ResilientPredictionAdapter(
        config,
        new HeuristicPredictor(config, new DefaultResourceLoader(), mapper, clock),
        mapper,
        clock,
        metrics);
  }

  String response(ScoringOffer o, String version) {
    return mapper.writeValueAsString(
        Map.of(
            "predictions",
            List.of(
                Map.of(
                    "offerId",
                    o.offerId(),
                    "expectedLeftoverUnits",
                    2,
                    "unsoldProbability",
                    0.2,
                    "riskLevel",
                    "LOW",
                    "modelVersion",
                    version,
                    "generatedAt",
                    clock.instant()))));
  }

  void success() {
    server.stubFor(post(urlEqualTo("/predict")).willReturn(okJson(response(offer, "0.1.0"))));
  }

  @AfterEach
  void stop() {
    server.stop();
    metrics.close();
  }

  @Test
  void contractContainsOnlyM1OfferDataAndOneBatchCall() {
    success();
    var forecasts = client.forecastsFor(business, List.of(offer));
    assertThat(forecasts).hasSize(1);
    assertThat(forecasts.getFirst().degraded()).isFalse();
    assertThat(forecasts.getFirst().expectedLeftoverUnits()).isEqualByComparingTo("2");
    server.verify(1, postRequestedFor(urlEqualTo("/predict")));
    var request =
        mapper.readTree(server.getAllServeEvents().getFirst().getRequest().getBodyAsString());
    var keys = new HashSet<String>();
    request.get("offers").get(0).propertyNames().forEach(keys::add);
    assertThat(keys)
        .containsExactlyInAnyOrder(
            "offerId",
            "price",
            "originalPrice",
            "category",
            "quantityTotal",
            "quantityAvailable",
            "pickupStart",
            "pickupEnd",
            "createdAt",
            "scoredAt");
    assertThat(request.toString())
        .doesNotContain(
            business.toString(), "title", "email", "phone", "customer", "latitude", "longitude");
    assertThat(server.getAllServeEvents().getFirst().getRequest().getHeader("X-Request-Id"))
        .matches("[0-9a-fA-F-]{16,64}");
  }

  @Test
  void successCacheIsScopedToBusinessStockAndTtl() {
    success();
    client.forecastsFor(business, List.of(offer));
    client.forecastsFor(business, List.of(offer));
    server.verify(1, postRequestedFor(urlEqualTo("/predict")));
    client.forecastsFor(UUID.randomUUID(), List.of(offer));
    server.verify(2, postRequestedFor(urlEqualTo("/predict")));
    var changed =
        new ScoringOffer(
            offer.offerId(),
            offer.price(),
            offer.originalPrice(),
            offer.category(),
            10,
            9,
            offer.pickupStart(),
            offer.pickupEnd(),
            offer.createdAt(),
            clock.instant());
    client.forecastsFor(business, List.of(changed));
    server.verify(3, postRequestedFor(urlEqualTo("/predict")));
    clock.advance(301);
    success();
    client.forecastsFor(business, List.of(offer));
    server.verify(4, postRequestedFor(urlEqualTo("/predict")));
  }

  @Test
  void timeoutReturnsBoundedFallbackWithoutRetry() {
    client = client(true, 200, 500);
    server.stubFor(
        post(urlEqualTo("/predict"))
            .willReturn(okJson(response(offer, "0.1.0")).withFixedDelay(900)));
    long start = System.nanoTime();
    var result = client.forecastsFor(business, List.of(offer));
    assertThat(Duration.ofNanos(System.nanoTime() - start)).isLessThan(Duration.ofMillis(800));
    assertFallback(result);
    server.verify(1, postRequestedFor(urlEqualTo("/predict")));
  }

  @Test
  void repeatedFailuresOpenCircuitAndRecoverWithAProbe() {
    server.stubFor(post(urlEqualTo("/predict")).willReturn(serverError()));
    assertFallback(client.forecastsFor(business, List.of(offer)));
    assertFallback(client.forecastsFor(business, List.of(offer)));
    assertFallback(client.forecastsFor(business, List.of(offer)));
    server.verify(2, postRequestedFor(urlEqualTo("/predict")));
    clock.advance(31);
    success();
    assertThat(client.forecastsFor(business, List.of(offer)).getFirst().degraded()).isFalse();
    server.verify(3, postRequestedFor(urlEqualTo("/predict")));
    assertThat(metrics.counter("predictions.requests", "outcome", "circuit_open").count())
        .isEqualTo(1);
  }

  @Test
  void malformedMissingWrongVersionOutOfBoundsAndWrongRiskDegrade() throws Exception {
    for (String body :
        List.of(
            "not json",
            "{}",
            "{\"predictions\":[]}",
            response(offer, "unexpected-version"),
            response(offer, "0.1.0")
                .replace("\"expectedLeftoverUnits\":2", "\"expectedLeftoverUnits\":11"),
            response(offer, "0.1.0").replace("\"riskLevel\":\"LOW\"", "\"riskLevel\":\"HIGH\""),
            response(offer, "0.1.0")
                .replace(offer.offerId().toString(), UUID.randomUUID().toString()))) {
      var config =
          new PredictionSettings(
              true,
              server.baseUrl(),
              500,
              300,
              500,
              2,
              30,
              "0.1.0",
              "classpath:prediction/fallback-v1.json",
              "m5-synthetic-d181e6e-v1");
      var http = mock(HttpClient.class);
      @SuppressWarnings("unchecked")
      HttpResponse<byte[]> response = mock(HttpResponse.class);
      when(response.statusCode()).thenReturn(200);
      when(response.body()).thenReturn(body.getBytes(java.nio.charset.StandardCharsets.UTF_8));
      when(http.send(any(HttpRequest.class), any(HttpResponse.BodyHandler.class)))
          .thenReturn(response);
      var adapter =
          new ResilientPredictionAdapter(
              config,
              new HeuristicPredictor(config, new DefaultResourceLoader(), mapper, clock),
              mapper,
              clock,
              metrics,
              http);
      assertFallback(adapter.forecastsFor(business, List.of(offer)));
      verify(http, times(1)).send(any(HttpRequest.class), any(HttpResponse.BodyHandler.class));
    }
  }

  @Test
  void disabledAndEmptyBatchesNeverCallUpstreamAndCacheHasABound() {
    client = client(false, 500, 1);
    assertFallback(client.forecastsFor(business, List.of(offer)));
    assertThat(client.forecastsFor(business, List.of())).isEmpty();
    server.verify(0, postRequestedFor(urlEqualTo("/predict")));
    client = client(true, 500, 1);
    success();
    var another = UUID.randomUUID();
    client.forecastsFor(business, List.of(offer));
    client.forecastsFor(another, List.of(offer));
    client.forecastsFor(business, List.of(offer));
    server.verify(3, postRequestedFor(urlEqualTo("/predict")));
  }

  @Test
  void concurrentRequestsShareOneBatchAndLogsContainNoOfferOrBusinessIds() throws Exception {
    var logger =
        (ch.qos.logback.classic.Logger)
            org.slf4j.LoggerFactory.getLogger(ResilientPredictionAdapter.class);
    var appender =
        new ch.qos.logback.core.read.ListAppender<ch.qos.logback.classic.spi.ILoggingEvent>();
    appender.start();
    logger.addAppender(appender);
    try {
      server.stubFor(
          post(urlEqualTo("/predict"))
              .willReturn(okJson(response(offer, "0.1.0")).withFixedDelay(150)));
      var start = new CountDownLatch(1);
      var tasks = new ArrayList<Future<List<Forecast>>>();
      try (var executor = Executors.newFixedThreadPool(8)) {
        for (int i = 0; i < 8; i++)
          tasks.add(
              executor.submit(
                  () -> {
                    start.await();
                    return client.forecastsFor(business, List.of(offer));
                  }));
        start.countDown();
        for (var task : tasks)
          assertThat(task.get(3, TimeUnit.SECONDS).getFirst().degraded()).isFalse();
      }
      server.verify(1, postRequestedFor(urlEqualTo("/predict")));
      assertThat(appender.list).isNotEmpty();
      for (var event : appender.list)
        assertThat(event.getFormattedMessage())
            .doesNotContain(
                offer.offerId().toString(), business.toString(), "customer", "email", "phone");
    } finally {
      logger.detachAppender(appender);
      appender.stop();
    }
  }

  @Test
  void unreachableServiceStillReturnsFallback() {
    server.stop();
    assertFallback(client.forecastsFor(business, List.of(offer)));
  }

  @Test
  void expiredOffersUseObservedOutcomeAndBatchesStayBounded() {
    var ended =
        new ScoringOffer(
            offer.offerId(),
            offer.price(),
            offer.originalPrice(),
            offer.category(),
            10,
            10,
            clock.instant().minusSeconds(7200),
            clock.instant().minusSeconds(3600),
            clock.instant().minusSeconds(10000),
            clock.instant());
    server.stubFor(post(urlEqualTo("/predict")).willReturn(okJson(response(ended, "0.1.0"))));
    var result = client.forecastsFor(business, List.of(ended)).getFirst();
    assertThat(result.degraded()).isTrue();
    assertThat(result.expectedLeftoverUnits()).isEqualByComparingTo("10");
    assertThat(result.unsoldProbability()).isEqualByComparingTo("1");
    assertThatThrownBy(
            () -> client.forecastsFor(business, java.util.Collections.nCopies(51, offer)))
        .isInstanceOf(IllegalArgumentException.class);
    assertThatThrownBy(() -> client.forecastsFor(business, List.of(offer, offer)))
        .isInstanceOf(IllegalArgumentException.class);
  }

  void assertFallback(List<Forecast> forecasts) {
    assertThat(forecasts).hasSize(1);
    var f = forecasts.getFirst();
    assertThat(f.degraded()).isTrue();
    assertThat(f.modelVersion()).startsWith("m5-");
    assertThat(f.expectedLeftoverUnits()).isBetween(BigDecimal.ZERO, BigDecimal.TEN);
    assertThat(f.unsoldProbability()).isBetween(BigDecimal.ZERO, BigDecimal.ONE);
  }

  static class MutableClock extends Clock {
    private Instant now;

    MutableClock(Instant now) {
      this.now = now;
    }

    void advance(long seconds) {
      now = now.plusSeconds(seconds);
    }

    @Override
    public ZoneId getZone() {
      return ZoneOffset.UTC;
    }

    @Override
    public Clock withZone(ZoneId zone) {
      return this;
    }

    @Override
    public Instant instant() {
      return now;
    }
  }
}
