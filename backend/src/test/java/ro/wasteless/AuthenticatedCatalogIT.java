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

  record Identity(UUID id, String token) {}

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
        UUID.fromString(registered.get("id").asString()), session.get("accessToken").asString());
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
