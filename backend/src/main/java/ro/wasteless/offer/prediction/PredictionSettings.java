package ro.wasteless.offer.prediction;

import org.springframework.boot.context.properties.ConfigurationProperties;
import org.springframework.boot.context.properties.bind.DefaultValue;

@ConfigurationProperties("app.predictions")
public record PredictionSettings(
    @DefaultValue("false") boolean enabled,
    @DefaultValue("http://localhost:8000") String serviceUrl,
    @DefaultValue("500") int timeoutMs,
    @DefaultValue("300") int cacheSeconds,
    @DefaultValue("500") int cacheEntries,
    @DefaultValue("5") int failureThreshold,
    @DefaultValue("30") int circuitSeconds,
    @DefaultValue("") String modelVersion,
    @DefaultValue("classpath:prediction/fallback-v1.json") String fallbackTable,
    @DefaultValue("m5-synthetic-d181e6e-v1") String fallbackVersion) {
  public PredictionSettings {
    if (!fallbackVersion.matches("[A-Za-z0-9._-]{1,64}")
        || (!modelVersion.isBlank() && !modelVersion.matches("[A-Za-z0-9._-]{1,64}")))
      throw new IllegalArgumentException("Invalid prediction model version");
    if (timeoutMs < 1
        || timeoutMs > 500
        || cacheSeconds < 1
        || cacheSeconds > 300
        || cacheEntries < 1
        || cacheEntries > 10000
        || failureThreshold < 1
        || circuitSeconds < 1
        || circuitSeconds > 300)
      throw new IllegalArgumentException(
          "Invalid prediction timeout, cache or circuit configuration");
    var uri = java.net.URI.create(serviceUrl);
    if (!java.util.Set.of("http", "https").contains(uri.getScheme())
        || uri.getHost() == null
        || uri.getUserInfo() != null
        || uri.getQuery() != null
        || uri.getFragment() != null)
      throw new IllegalArgumentException(
          "Prediction service URL must be an absolute HTTP(S) URL without credentials");
  }
}
