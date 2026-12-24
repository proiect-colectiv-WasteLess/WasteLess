package ro.wasteless;

import static com.github.tomakehurst.wiremock.client.WireMock.*;
import static com.github.tomakehurst.wiremock.core.WireMockConfiguration.options;
import static org.assertj.core.api.Assertions.*;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.user;
import static org.springframework.security.test.web.servlet.setup.SecurityMockMvcConfigurers.springSecurity;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

import com.github.tomakehurst.wiremock.WireMockServer;
import java.math.BigDecimal;
import java.util.*;
import org.junit.jupiter.api.*;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.test.context.*;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.setup.MockMvcBuilders;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.context.WebApplicationContext;
import ro.wasteless.offer.api.*;
import ro.wasteless.support.*;
import tools.jackson.databind.json.JsonMapper;

@Transactional
class PredictionEndpointsIT extends PostgisIntegrationTest {
  static final WireMockServer MODEL = new WireMockServer(options().dynamicPort());

  static {
    MODEL.start();
  }

  @DynamicPropertySource
  static void predictions(DynamicPropertyRegistry r) {
    r.add("app.predictions.enabled", () -> "true");
    r.add("app.predictions.service-url", MODEL::baseUrl);
    r.add("app.predictions.model-version", () -> "0.1.0");
  }

  @AfterAll
  static void stopModel() {
    MODEL.stop();
  }

  @Autowired JdbcTemplate jdbc;
  @Autowired WebApplicationContext context;
  @Autowired JsonMapper mapper;
  @Autowired BusinessOfferService businessOffers;
  MockMvc mvc;
  UUID owner, other, first, second, otherOffer;

  @BeforeEach
  void setup() throws Exception {
    MODEL.resetAll();
    PredictionHttpFixtures.warmUp(MODEL);
    mvc = MockMvcBuilders.webAppContextSetup(context).apply(springSecurity()).build();
    var fixtures = new Fixtures(jdbc);
    owner = fixtures.user();
    var business = fixtures.business(owner);
    fixtures.location(business);
    other = fixtures.user();
    var otherBusiness = fixtures.business(other);
    fixtures.location(otherBusiness);
    jdbc.update(
        "insert into offer_categories(slug,display_name) values ('bakery','Bakery') on conflict(slug) do update set is_active=true");
    try (var ignored = TestFoundation.asUser(owner, "BUSINESS")) {
      first = businessOffers.create(input("First private title")).id();
      second = businessOffers.create(input("Second private title")).id();
    }
    try (var ignored = TestFoundation.asUser(other, "BUSINESS")) {
      otherOffer = businessOffers.create(input("Other owner's title")).id();
    }
  }

  OfferInput input(String title) {
    return new OfferInput(
        title,
        "bakery",
        "Private description",
        new BigDecimal("12.00"),
        new BigDecimal("4.00"),
        10,
        TestFoundation.NOW.plusSeconds(3600),
        TestFoundation.NOW.plusSeconds(7200),
        "https://example.test/x.png",
        null,
        "EUR");
  }

  void success() {
    var ordered = new ArrayList<>(List.of(first, second));
    ordered.sort(Comparator.comparing(UUID::toString).reversed());
    var forecasts =
        ordered.stream()
            .map(
                id ->
                    Map.of(
                        "offerId",
                        id,
                        "expectedLeftoverUnits",
                        2,
                        "unsoldProbability",
                        0.2,
                        "riskLevel",
                        "LOW",
                        "modelVersion",
                        "0.1.0",
                        "generatedAt",
                        TestFoundation.NOW))
            .toList();
    MODEL.stubFor(
        post(urlEqualTo("/predict"))
            .willReturn(okJson(mapper.writeValueAsString(Map.of("predictions", forecasts)))));
  }

  @Test
  void ownerGetsExactlyOwnForecastsInOneBatchAndStableContract() throws Exception {
    success();
    var result =
        mvc.perform(
                get("/api/v1/businesses/me/offers/predictions")
                    .with(user(owner.toString()).roles("BUSINESS")))
            .andExpect(status().isOk())
            .andExpect(jsonPath("$.totalElements").value(2))
            .andExpect(jsonPath("$.content[0].degraded").value(false))
            .andReturn();
    var json = mapper.readTree(result.getResponse().getContentAsString());
    var ids = new HashSet<String>();
    for (var row : json.get("content")) {
      ids.add(row.get("offerId").asString());
      var keys = new HashSet<String>();
      row.propertyNames().forEach(keys::add);
      assertThat(keys)
          .containsExactlyInAnyOrder(
              "offerId",
              "title",
              "available",
              "expectedLeftoverUnits",
              "unsoldProbability",
              "riskLevel",
              "modelVersion",
              "degraded",
              "generatedAt");
      assertThat(row.get("available").isIntegralNumber()).isTrue();
      assertThat(row.get("degraded").isBoolean()).isTrue();
    }
    assertThat(ids).containsExactlyInAnyOrder(first.toString(), second.toString());
    MODEL.verify(1, postRequestedFor(urlEqualTo("/predict")));
    var body = MODEL.getAllServeEvents().getFirst().getRequest().getBodyAsString();
    for (var scored : mapper.readTree(body).get("offers")) {
      assertThat(java.time.Instant.parse(scored.get("createdAt").asString()))
          .isBeforeOrEqualTo(java.time.Instant.parse(scored.get("scoredAt").asString()));
    }
    assertThat(body)
        .doesNotContain(
            "private title",
            "Private description",
            owner.toString(),
            other.toString(),
            otherOffer.toString(),
            "email",
            "phone");
    mvc.perform(
            get("/api/v1/businesses/me/offers/predictions")
                .with(user(owner.toString()).roles("BUSINESS")))
        .andExpect(status().isOk());
    MODEL.verify(1, postRequestedFor(urlEqualTo("/predict")));
  }

  @Test
  void clientAndForeignBusinessAreRejectedBeforeAnyModelCall() throws Exception {
    mvc.perform(
            get("/api/v1/businesses/me/offers/predictions")
                .with(user(owner.toString()).roles("CLIENT")))
        .andExpect(status().isForbidden());
    mvc.perform(
            get("/api/v1/businesses/me/offers/" + otherOffer + "/prediction")
                .with(user(owner.toString()).roles("BUSINESS")))
        .andExpect(status().isNotFound());
    MODEL.verify(0, postRequestedFor(urlEqualTo("/predict")));
  }

  @Test
  void modelFailureReturns200AndFiltersAndEmptyPagesRemainValid() throws Exception {
    MODEL.stubFor(post(urlEqualTo("/predict")).willReturn(serverError()));
    mvc.perform(
            get("/api/v1/businesses/me/offers/predictions")
                .with(user(owner.toString()).roles("BUSINESS")))
        .andExpect(status().isOk())
        .andExpect(jsonPath("$.content[0].degraded").value(true))
        .andExpect(jsonPath("$.totalElements").value(2));
    mvc.perform(
            get("/api/v1/businesses/me/offers/" + first + "/prediction")
                .with(user(owner.toString()).roles("BUSINESS")))
        .andExpect(status().isOk())
        .andExpect(jsonPath("$.offerId").value(first.toString()))
        .andExpect(jsonPath("$.degraded").value(true));
    try (var ignored = TestFoundation.asUser(owner, "BUSINESS")) {
      businessOffers.pause(first);
      businessOffers.pause(second);
    }
    int calls = MODEL.getAllServeEvents().size();
    mvc.perform(
            get("/api/v1/businesses/me/offers/predictions")
                .with(user(owner.toString()).roles("BUSINESS")))
        .andExpect(status().isOk())
        .andExpect(jsonPath("$.content").isEmpty())
        .andExpect(jsonPath("$.totalElements").value(0));
    assertThat(MODEL.getAllServeEvents()).hasSize(calls);
    mvc.perform(
            get("/api/v1/businesses/me/offers/predictions")
                .param("status", "PAUSED")
                .param("category", "bakery")
                .param("size", "1")
                .with(user(owner.toString()).roles("BUSINESS")))
        .andExpect(status().isOk())
        .andExpect(jsonPath("$.content.length()").value(1))
        .andExpect(jsonPath("$.totalElements").value(2));
    mvc.perform(
            get("/api/v1/businesses/me/offers/predictions")
                .param("category", "unknown")
                .with(user(owner.toString()).roles("BUSINESS")))
        .andExpect(status().isUnprocessableContent());
    mvc.perform(
            get("/api/v1/businesses/me/offers/predictions")
                .param("size", "51")
                .with(user(owner.toString()).roles("BUSINESS")))
        .andExpect(status().isUnprocessableContent());
  }
}
