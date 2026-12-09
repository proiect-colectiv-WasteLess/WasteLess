package ro.wasteless;

import static org.assertj.core.api.Assertions.*;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

import java.util.*;
import java.util.concurrent.atomic.AtomicInteger;
import org.junit.jupiter.api.*;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.test.web.servlet.*;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import ro.wasteless.support.*;
import tools.jackson.databind.JsonNode;
import tools.jackson.databind.json.JsonMapper;

/**
 * Real A+B integration: actual registration, after-commit listener, JWT decoder and authorization.
 */
@AutoConfigureMockMvc
class AuthenticatedCatalogIT extends PostgisIntegrationTest {
  @Autowired MockMvc mvc;
  @Autowired JdbcTemplate jdbc;
  @Autowired JsonMapper json;
  @Autowired ro.wasteless.business.api.BusinessAccess businessAccess;
  @Autowired ro.wasteless.business.api.LocationService locationService;
  @Autowired ro.wasteless.offer.api.BusinessOfferService offerService;
  @Autowired ro.wasteless.offer.api.OfferPredictionService predictionService;
  static final AtomicInteger NETWORK = new AtomicInteger();
  String address;

  record CreatedOffer(String id, String token) {}

  final List<CreatedOffer> createdOffers = new ArrayList<>();

  @AfterEach
  void cleanPublishedFixtures() throws Exception {
    // HTTP requests commit independently of the test; remove only this test's public feed entries.
    for (var offer : createdOffers)
      call(delete("/api/v1/businesses/me/offers/" + offer.id())
              .header("Authorization", "Bearer " + offer.token()))
          .andExpect(status().isNoContent());
  }

  @BeforeEach
  void setup() {
    address = "192.0.2." + NETWORK.incrementAndGet();
    for (var role : List.of("CLIENT", "BUSINESS", "ADMIN"))
      jdbc.update(
          "insert into roles(code,name) values (?,?) on conflict(code) do nothing",
          "ROLE_" + role,
          role);
    jdbc.update(
        "insert into offer_categories(slug,display_name) values ('bakery','Bakery') on conflict(slug) do update set is_active=true");
  }

  ResultActions call(MockHttpServletRequestBuilder request) throws Exception {
    return mvc.perform(
        request.with(
            r -> {
              r.setRemoteAddr(address);
              return r;
            }));
  }

  MockHttpServletRequestBuilder body(MockHttpServletRequestBuilder request, Object payload) {
    return request.contentType("application/json").content(json.writeValueAsString(payload));
  }

  JsonNode tree(ResultActions result) throws Exception {
    return json.readTree(result.andReturn().getResponse().getContentAsString());
  }

  record Identity(UUID id, String token, String email) {}

  Identity registerAndLogin(String role) throws Exception {
    String email = UUID.randomUUID() + "@example.test";
    var input =
        new HashMap<String, Object>(
            Map.of(
                "role",
                role,
                "email",
                email,
                "password",
                "Catalog-Test-2026!",
                "firstName",
                "Catalog",
                "lastName",
                "Integration"));
    if (role.equals("BUSINESS")) {
      input.put("businessName", "Integration bakery");
      input.put("latitude", 44.4268);
      input.put("longitude", 26.1025);
    }
    var registered =
        tree(call(body(post("/api/v1/auth/register"), input)).andExpect(status().isCreated()));
    var session =
        tree(
            call(body(
                    post("/api/v1/auth/login"),
                    Map.of("email", email, "password", "Catalog-Test-2026!")))
                .andExpect(status().isOk()));
    return new Identity(
        UUID.fromString(registered.get("id").asString()),
        session.get("accessToken").asString(),
        email);
  }

  UUID businessId(Identity owner) {
    return jdbc.queryForObject(
        "select id from businesses where owner_user_id=?", UUID.class, owner.id());
  }

  UUID locationId(Identity owner) {
    return jdbc.queryForObject(
        "select id from business_locations where business_id=? and is_primary",
        UUID.class,
        businessId(owner));
  }

  UUID fixtureOffer(Identity owner) {
    var category =
        jdbc.queryForObject("select id from offer_categories where slug='bakery'", UUID.class);
    var id = new Fixtures(jdbc).offer(businessId(owner), locationId(owner), category);
    jdbc.update(
        "update offers set pickup_start_at=?,pickup_end_at=? where id=?",
        java.sql.Timestamp.from(TestFoundation.NOW.plusSeconds(3600)),
        java.sql.Timestamp.from(TestFoundation.NOW.plusSeconds(7200)),
        id);
    createdOffers.add(new CreatedOffer(id.toString(), owner.token()));
    return id;
  }

  @Test
  void businessRegistrationRetryDoesNotDuplicateProvisionedProfileOrLocation() throws Exception {
    var owner = registerAndLogin("BUSINESS");
    call(body(
            post("/api/v1/auth/register"),
            Map.of(
                "role",
                "BUSINESS",
                "email",
                owner.email().toUpperCase(Locale.ROOT),
                "password",
                "Catalog-Test-2026!",
                "firstName",
                "Retry",
                "lastName",
                "Test",
                "businessName",
                "Duplicate bakery",
                "latitude",
                44.4268,
                "longitude",
                26.1025)))
        .andExpect(status().isConflict())
        .andExpect(jsonPath("$.code").value("CONFLICT"));
    assertThat(
            jdbc.queryForObject(
                "select count(*) from businesses where owner_user_id=?", Integer.class, owner.id()))
        .isEqualTo(1);
    assertThat(
            jdbc.queryForObject(
                "select count(*) from business_locations where business_id=?",
                Integer.class,
                businessId(owner)))
        .isEqualTo(1);
  }

  @Test
  void nearbyUsesOnlyOwnConsentedLocationAndWithdrawalRemovesItImmediately() throws Exception {
    var business = registerAndLogin("BUSINESS");
    var offer = fixtureOffer(business);
    var client = registerAndLogin("CLIENT");
    var other = registerAndLogin("CLIENT");
    var auth = "Bearer " + client.token();
    var coordinates = Map.of("latitude", 44.4268, "longitude", 26.1025, "accuracyMeters", 5);
    call(body(put("/api/v1/users/me/location").header("Authorization", auth), coordinates))
        .andExpect(status().isConflict());
    assertThat(
            jdbc.queryForObject(
                "select count(*) from user_locations where user_id=?", Integer.class, client.id()))
        .isZero();
    call(body(
            patch("/api/v1/users/me").header("Authorization", auth),
            Map.of("locationSharingEnabled", true)))
        .andExpect(status().isOk());
    call(body(put("/api/v1/users/me/location").header("Authorization", auth), coordinates))
        .andExpect(status().isNoContent());
    call(get("/api/v1/offers/nearby").header("Authorization", auth))
        .andExpect(status().isOk())
        .andExpect(jsonPath("$.content[*].id", org.hamcrest.Matchers.hasItem(offer.toString())));
    for (var identity : List.of(other, business))
      call(get("/api/v1/offers/nearby").header("Authorization", "Bearer " + identity.token()))
          .andExpect(status().isBadRequest())
          .andExpect(jsonPath("$.code").value("MISSING_LOCATION"));
    call(get("/api/v1/users/me").header("Authorization", auth))
        .andExpect(status().isOk())
        .andExpect(jsonPath("$.latitude").doesNotExist())
        .andExpect(jsonPath("$.longitude").doesNotExist());
    call(body(
            put("/api/v1/users/me/location").header("Authorization", "Bearer " + business.token()),
            coordinates))
        .andExpect(status().isForbidden());
    call(body(
            patch("/api/v1/users/me").header("Authorization", auth),
            Map.of("locationSharingEnabled", false)))
        .andExpect(status().isOk());
    assertThat(
            jdbc.queryForObject(
                "select count(*) from user_locations where user_id=?", Integer.class, client.id()))
        .isZero();
    call(get("/api/v1/offers/nearby").header("Authorization", auth))
        .andExpect(status().isBadRequest())
        .andExpect(jsonPath("$.code").value("MISSING_LOCATION"));
    call(get("/api/v1/offers/nearby").param("latitude", "44.4268").param("longitude", "26.1025"))
        .andExpect(status().isOk());
  }

  @Test
  void realJwtCannotReadMutateOrAttachAnotherBusinessResources() throws Exception {
    var owner = registerAndLogin("BUSINESS");
    var intruder = registerAndLogin("BUSINESS");
    var offer = fixtureOffer(owner);
    var auth = "Bearer " + intruder.token();
    String path = "/api/v1/businesses/me/offers/" + offer;
    call(get(path).header("Authorization", auth)).andExpect(status().isNotFound());
    call(body(patch(path).header("Authorization", auth), Map.of("title", "Stolen offer")))
        .andExpect(status().isNotFound());
    call(delete(path).header("Authorization", auth)).andExpect(status().isNotFound());
    call(post(path + "/pause").header("Authorization", auth)).andExpect(status().isNotFound());
    call(get(path + "/prediction").header("Authorization", auth)).andExpect(status().isNotFound());
    String location = "/api/v1/businesses/me/locations/" + locationId(owner);
    call(body(patch(location).header("Authorization", auth), Map.of("city", "Stolen city")))
        .andExpect(status().isNotFound());
    call(delete(location).header("Authorization", auth)).andExpect(status().isNotFound());
    call(get("/api/v1/businesses/me/locations").header("Authorization", auth))
        .andExpect(status().isOk())
        .andExpect(
            jsonPath(
                "$[*].id",
                org.hamcrest.Matchers.not(
                    org.hamcrest.Matchers.hasItem(locationId(owner).toString()))));
    // Neither a real resource ID nor a random ID reveals anything about another owner.
    for (var id : List.of(locationId(owner), UUID.randomUUID())) {
      var payload =
          Map.of(
              "title",
              "Valid offer",
              "category",
              "bakery",
              "price",
              4,
              "originalPrice",
              12,
              "quantity",
              10,
              "locationId",
              id.toString(),
              "pickupStartAt",
              TestFoundation.NOW.plusSeconds(3600).toString(),
              "pickupEndAt",
              TestFoundation.NOW.plusSeconds(7200).toString(),
              "imageAsset",
              "https://example.test/x.png");
      call(body(post("/api/v1/businesses/me/offers").header("Authorization", auth), payload))
          .andExpect(status().isNotFound());
    }
    assertThat(jdbc.queryForObject("select title from offers where id=?", String.class, offer))
        .isEqualTo("Bag");
    // Services enforce the role even when no HTTP controller is involved and the ID owns a
    // business.
    try (var ignored = TestFoundation.asUser(owner.id(), "CLIENT")) {
      assertThatThrownBy(businessAccess::current)
          .isInstanceOf(org.springframework.security.access.AccessDeniedException.class);
      assertThatThrownBy(locationService::list)
          .isInstanceOf(org.springframework.security.access.AccessDeniedException.class);
      assertThatThrownBy(() -> offerService.get(offer))
          .isInstanceOf(org.springframework.security.access.AccessDeniedException.class);
      assertThatThrownBy(() -> predictionService.single(offer))
          .isInstanceOf(org.springframework.security.access.AccessDeniedException.class);
    }
  }

  @Test
  void registeredBusinessCanPublishAndReadPredictionsWithARealJwt() throws Exception {
    var business = registerAndLogin("BUSINESS");
    var profile =
        tree(
            call(get("/api/v1/businesses/me").header("Authorization", "Bearer " + business.token()))
                .andExpect(status().isOk()));
    assertThat(profile.get("name").asString()).isEqualTo("Integration bakery");
    assertThat(
            jdbc.queryForObject(
                "select count(*) from businesses where owner_user_id=?",
                Integer.class,
                business.id()))
        .isEqualTo(1);
    assertThat(
            jdbc.queryForObject(
                "select count(*) from business_locations where business_id=? and is_primary",
                Integer.class,
                UUID.fromString(profile.get("id").asString())))
        .isEqualTo(1);
    call(body(
            put("/api/v1/businesses/me/location")
                .header("Authorization", "Bearer " + business.token()),
            Map.of(
                "addressLine1",
                "Test street 1",
                "city",
                "Bucharest",
                "countryCode",
                "RO",
                "latitude",
                44.4268,
                "longitude",
                26.1025)))
        .andExpect(status().isOk());
    String title = "JWT catalog " + UUID.randomUUID();
    var offer =
        tree(
            call(body(
                    post("/api/v1/businesses/me/offers")
                        .header("Authorization", "Bearer " + business.token()),
                    Map.of(
                        "title",
                        title,
                        "category",
                        "bakery",
                        "price",
                        4,
                        "originalPrice",
                        12,
                        "quantity",
                        10,
                        "pickupStartAt",
                        TestFoundation.NOW.plusSeconds(3600).toString(),
                        "pickupEndAt",
                        TestFoundation.NOW.plusSeconds(7200).toString(),
                        "imageAsset",
                        "https://example.test/x.png")))
                .andExpect(status().isCreated()));
    String id = offer.get("id").asString();
    createdOffers.add(new CreatedOffer(id, business.token()));
    call(get("/api/v1/offers/nearby")
            .param("latitude", "44.4268")
            .param("longitude", "26.1025")
            .param("query", title))
        .andExpect(status().isOk())
        .andExpect(jsonPath("$.content[0].id").value(id));
    call(get("/api/v1/businesses/me/offers/" + id + "/prediction")
            .header("Authorization", "Bearer " + business.token()))
        .andExpect(status().isOk())
        .andExpect(jsonPath("$.offerId").value(id))
        .andExpect(jsonPath("$.degraded").value(true));
    var other = registerAndLogin("BUSINESS");
    call(post("/api/v1/businesses/me/offers/" + id + "/pause")
            .header("Authorization", "Bearer " + other.token()))
        .andExpect(status().isNotFound());
    call(get("/api/v1/businesses/me/offers/" + id + "/prediction")
            .header("Authorization", "Bearer " + other.token()))
        .andExpect(status().isNotFound());
    var client = registerAndLogin("CLIENT");
    call(get("/api/v1/businesses/me/offers/predictions")
            .header("Authorization", "Bearer " + client.token()))
        .andExpect(status().isForbidden());
    call(get("/api/v1/businesses/me/offers/predictions")).andExpect(status().isUnauthorized());
  }
}
