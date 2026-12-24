package ro.wasteless.offer.prediction;

import io.micrometer.core.instrument.MeterRegistry;
import java.io.IOException;
import java.math.BigDecimal;
import java.net.*;
import java.net.http.*;
import java.time.*;
import java.util.*;
import java.util.concurrent.*;
import org.slf4j.*;
import org.springframework.stereotype.Component;
import ro.wasteless.common.port.SalesPredictionPort;
import tools.jackson.databind.JsonNode;
import tools.jackson.databind.json.JsonMapper;

@Component
public class ResilientPredictionAdapter implements SalesPredictionPort {
  private record Batch(List<ScoringOffer> offers) {}

  private record Fingerprint(
      UUID id,
      BigDecimal price,
      BigDecimal originalPrice,
      String category,
      int total,
      int available,
      Instant start,
      Instant end,
      Instant created) {
    static Fingerprint of(ScoringOffer o) {
      return new Fingerprint(
          o.offerId(),
          o.price(),
          o.originalPrice(),
          o.category(),
          o.quantityTotal(),
          o.quantityAvailable(),
          o.pickupStart(),
          o.pickupEnd(),
          o.createdAt());
    }
  }

  private record Key(UUID business, List<Fingerprint> offers) {}

  private record Entry(Instant expires, List<Forecast> forecasts) {}

  private final Map<Key, Entry> cache = new LinkedHashMap<>(16, 0.75f, true);
  private final ConcurrentMap<Key, CompletableFuture<List<Forecast>>> inFlight =
      new ConcurrentHashMap<>();
  private final PredictionSettings settings;
  private final HeuristicPredictor fallback;
  private final JsonMapper mapper;
  private final Clock clock;
  private final MeterRegistry metrics;
  private final HttpClient http;
  private final URI endpoint;
  private int failures;
  private Instant openUntil;
  private boolean probeRunning;

  @org.springframework.beans.factory.annotation.Autowired
  public ResilientPredictionAdapter(
      PredictionSettings settings,
      HeuristicPredictor fallback,
      JsonMapper mapper,
      Clock clock,
      MeterRegistry metrics) {
    this(
        settings,
        fallback,
        mapper,
        clock,
        metrics,
        HttpClient.newBuilder()
            .connectTimeout(Duration.ofMillis(settings.timeoutMs()))
            .followRedirects(HttpClient.Redirect.NEVER)
            .build());
  }

  public ResilientPredictionAdapter(
      PredictionSettings settings,
      HeuristicPredictor fallback,
      JsonMapper mapper,
      Clock clock,
      MeterRegistry metrics,
      HttpClient http) {
    this.settings = settings;
    this.fallback = fallback;
    this.mapper = mapper;
    this.clock = clock;
    this.metrics = metrics;
    this.http = http;
    endpoint = URI.create(settings.serviceUrl().replaceAll("/+$", "") + "/predict");
  }

  @Override
  public List<Forecast> forecastsFor(UUID businessId, List<ScoringOffer> offers) {
    Objects.requireNonNull(businessId);
    offers = List.copyOf(offers);
    if (offers.size() > 50
        || offers.stream().map(ScoringOffer::offerId).distinct().count() != offers.size())
      throw new IllegalArgumentException("Scoring requires at most 50 distinct offers");
    if (offers.isEmpty()) return List.of();
    // Dark launch: no network requests; the additive business resource remains safe and
    // deterministic.
    if (!settings.enabled()) {
      metrics.counter("predictions.requests", "outcome", "disabled").increment();
      return fallback.predict(offers);
    }
    var key = new Key(businessId, offers.stream().map(Fingerprint::of).toList());
    synchronized (cache) {
      var entry = cache.get(key);
      // Do not reuse forecasts after an offer has reached its actual outcome time.
      if (entry != null
          && entry.expires().isAfter(clock.instant())
          && offers.stream().allMatch(o -> o.pickupEnd().isAfter(clock.instant()))) {
        metrics.counter("predictions.requests", "outcome", "cache").increment();
        return entry.forecasts();
      }
      cache.remove(key);
    }
    var future = new CompletableFuture<List<Forecast>>();
    var existing = inFlight.putIfAbsent(key, future);
    if (existing != null) {
      try {
        return existing.get(settings.timeoutMs(), TimeUnit.MILLISECONDS);
      } catch (InterruptedException e) {
        Thread.currentThread().interrupt();
        return fallback.predict(offers);
      } catch (ExecutionException | TimeoutException e) {
        return fallback.predict(offers);
      }
    }
    try {
      var result = load(offers);
      if (result.stream().noneMatch(Forecast::degraded))
        synchronized (cache) {
          cache.put(key, new Entry(clock.instant().plusSeconds(settings.cacheSeconds()), result));
          while (cache.size() > settings.cacheEntries())
            cache.remove(cache.keySet().iterator().next());
        }
      future.complete(result);
      return result;
    } catch (RuntimeException e) {
      // Never leave other requests waiting on a failed owner.
      var result = fallback.predict(offers);
      future.complete(result);
      return result;
    } finally {
      inFlight.remove(key, future);
    }
  }

  private List<Forecast> load(List<ScoringOffer> offers) {
    long started = System.nanoTime();
    boolean degraded = true;
    String outcome = "circuit_open";
    try {
      if (!permit()) return fallback.predict(offers);
      try {
        var result = request(offers, started + TimeUnit.MILLISECONDS.toNanos(settings.timeoutMs()));
        succeeded();
        degraded = false;
        outcome = "success";
        return result;
      } catch (InterruptedException e) {
        Thread.currentThread().interrupt();
        failed();
        outcome = "interrupted";
        return fallback.predict(offers);
      } catch (IOException | RuntimeException e) {
        failed();
        outcome = "fallback";
        return fallback.predict(offers);
      }
    } finally {
      long elapsed = System.nanoTime() - started;
      metrics.timer("predictions.latency").record(elapsed, TimeUnit.NANOSECONDS);
      metrics.counter("predictions.requests", "outcome", outcome).increment();
      if (degraded) metrics.counter("predictions.degraded").increment();
      LoggerFactory.getLogger(getClass())
          .info(
              mapper.writeValueAsString(
                  Map.of(
                      "event",
                      "prediction_request",
                      "latencyMs",
                      TimeUnit.NANOSECONDS.toMillis(elapsed),
                      "degraded",
                      degraded,
                      "outcome",
                      outcome)));
    }
  }

  private synchronized boolean permit() {
    if (openUntil == null) return true;
    if (clock.instant().isBefore(openUntil) || probeRunning) return false;
    probeRunning = true;
    return true;
  }

  private synchronized void succeeded() {
    failures = 0;
    openUntil = null;
    probeRunning = false;
  }

  private synchronized void failed() {
    if (++failures >= settings.failureThreshold() || probeRunning)
      openUntil = clock.instant().plusSeconds(settings.circuitSeconds());
    probeRunning = false;
  }

  private List<Forecast> request(List<ScoringOffer> offers, long deadline)
      throws IOException, InterruptedException {
    var payload = mapper.writeValueAsBytes(new Batch(offers));
    if (payload.length > 128 * 1024) throw new IOException("Prediction request exceeds M1 limit");
    String requestId = MDC.get("requestId");
    if (requestId == null || !requestId.matches("[0-9a-fA-F-]{16,64}"))
      requestId = UUID.randomUUID().toString();
    HttpResponse<byte[]> response = null;
    for (int attempt = 0; attempt < 2; attempt++) {
      long remaining = deadline - System.nanoTime();
      if (remaining <= 0) throw new HttpTimeoutException("Prediction deadline exceeded");
      var request =
          HttpRequest.newBuilder(endpoint)
              .timeout(Duration.ofNanos(remaining))
              .header("Content-Type", "application/json")
              .header("X-Request-Id", requestId)
              .POST(HttpRequest.BodyPublishers.ofByteArray(payload))
              .build();
      try {
        response = http.send(request, HttpResponse.BodyHandlers.ofByteArray());
        break;
      } catch (ConnectException e) {
        if (attempt == 1) throw e;
      }
      // No retry on timeout, HTTP error, malformed JSON or any other IO failure.
    }
    if (response == null || response.statusCode() != 200 || response.body().length > 128 * 1024)
      throw new IOException("Invalid prediction response");
    return validate(mapper.readTree(response.body()), offers);
  }

  private List<Forecast> validate(JsonNode root, List<ScoringOffer> offers) throws IOException {
    var predictions = root.path("predictions");
    if (!predictions.isArray() || predictions.size() != offers.size())
      throw new IOException("Incomplete prediction batch");
    var result = new ArrayList<Forecast>();
    for (int i = 0; i < offers.size(); i++) {
      var o = offers.get(i);
      var p = predictions.get(i);
      if (!p.path("offerId").asString("").equals(o.offerId().toString()))
        throw new IOException("Unexpected prediction identity or order");
      var units = number(p.path("expectedLeftoverUnits"));
      var probability = number(p.path("unsoldProbability"));
      if (units.signum() < 0
          || units.compareTo(BigDecimal.valueOf(o.quantityAvailable())) > 0
          || probability.signum() < 0
          || probability.compareTo(BigDecimal.ONE) > 0)
        throw new IOException("Prediction outside bounds");
      if (!o.scoredAt().isBefore(o.pickupEnd())
          && (units.compareTo(BigDecimal.valueOf(o.quantityAvailable())) != 0
              || probability.compareTo(
                      o.quantityAvailable() == 0 ? BigDecimal.ZERO : BigDecimal.ONE)
                  != 0)) throw new IOException("Prediction disagrees with observed outcome");
      var risk = RiskLevel.valueOf(p.path("riskLevel").asString(""));
      if (risk != HeuristicPredictor.risk(units, probability, o.quantityAvailable())
          || (o.quantityAvailable() == 0 && probability.signum() != 0))
        throw new IOException("Inconsistent prediction risk");
      String version = p.path("modelVersion").asString("");
      if (!version.matches("[A-Za-z0-9._-]{1,64}")
          || (!settings.modelVersion().isBlank() && !settings.modelVersion().equals(version)))
        throw new IOException("Unexpected model version");
      var generated = Instant.parse(p.path("generatedAt").asString(""));
      if (generated.isAfter(clock.instant().plusSeconds(60)))
        throw new IOException("Invalid prediction timestamp");
      result.add(new Forecast(o.offerId(), units, probability, risk, version, false, generated));
    }
    return List.copyOf(result);
  }

  private static BigDecimal number(JsonNode node) throws IOException {
    if (!node.isNumber()) throw new IOException("Missing numeric prediction");
    return node.decimalValue();
  }
}
