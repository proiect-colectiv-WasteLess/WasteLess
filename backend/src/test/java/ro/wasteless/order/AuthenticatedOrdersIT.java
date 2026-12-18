package ro.wasteless.order;

import static org.assertj.core.api.Assertions.*;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

import java.time.*;
import java.util.*;
import org.junit.jupiter.api.*;
import org.springframework.test.context.bean.override.convention.TestBean;
import org.springframework.test.web.servlet.*;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import ro.wasteless.support.TestFoundation;
import tools.jackson.databind.JsonNode;

/** Exercises A's real JWT filter, B's publication and reservation adapter, and C's order flow. */
class AuthenticatedOrdersIT extends OrderTestSupport {
  @TestBean(name = "testClock", methodName = "mutableClock")
  Clock clock;

  static MutableClock mutableClock() {
    return new MutableClock();
  }

  static class MutableClock extends Clock {
    Instant now = TestFoundation.NOW;

    public ZoneId getZone() {
      return ZoneOffset.UTC;
    }

    public Clock withZone(ZoneId zone) {
      return Clock.fixed(now, zone);
    }

    public Instant instant() {
      return now;
    }
  }

  String address;
  final List<UUID> published = new ArrayList<>();

  @BeforeEach
  void setup() {
    ((MutableClock) clock).now = TestFoundation.NOW;
    address = "orders-" + UUID.randomUUID();
    for (String role : List.of("CLIENT", "BUSINESS"))
      jdbc.update(
          "insert into roles(code,name) values (?,?) on conflict(code) do nothing",
          "ROLE_" + role,
          role);
    jdbc.update(
        "insert into offer_categories(slug,display_name) values ('bakery','Bakery') on conflict(slug) do update set is_active=true");
  }

  @AfterEach
  void hidePublishedFixtures() {
    for (var id : published) jdbc.update("update offers set deleted_at=now() where id=?", id);
  }

  ResultActions call(MockHttpServletRequestBuilder request, String token, Object payload)
      throws Exception {
    if (token != null) request.header("Authorization", "Bearer " + token);
    if (payload != null)
      request.contentType("application/json").content(mapper.writeValueAsString(payload));
    return mvc.perform(
        request.with(
            r -> {
              r.setRemoteAddr(address);
              return r;
            }));
  }

  JsonNode tree(ResultActions result) throws Exception {
    return body(result.andReturn());
  }

  String identity(String role) throws Exception {
    String email = UUID.randomUUID() + "@example.test";
    var input =
        new HashMap<String, Object>(
            Map.of(
                "role",
                role,
                "email",
                email,
                "password",
                "Orders-Test-2026!",
                "firstName",
                "Orders",
                "lastName",
                "Integration"));
    if (role.equals("BUSINESS")) {
      input.put("businessName", "Orders bakery");
      input.put("latitude", 44.4268);
      input.put("longitude", 26.1025);
    }
    call(post("/api/v1/auth/register"), null, input).andExpect(status().isCreated());
    return tree(call(
                post("/api/v1/auth/login"),
                null,
                Map.of("email", email, "password", "Orders-Test-2026!"))
            .andExpect(status().isOk()))
        .get("accessToken")
        .asString();
  }

  UUID publish(String business) throws Exception {
    call(
            put("/api/v1/businesses/me/location"),
            business,
            Map.of(
                "addressLine1",
                "Orders street 1",
                "city",
                "Bucharest",
                "countryCode",
                "RO",
                "latitude",
                44.4268,
                "longitude",
                26.1025))
        .andExpect(status().isOk());
    var offer =
        tree(
            call(
                    post("/api/v1/businesses/me/offers"),
                    business,
                    Map.of(
                        "title",
                        "JWT order " + UUID.randomUUID(),
                        "category",
                        "bakery",
                        "price",
                        4,
                        "originalPrice",
                        12,
                        "quantity",
                        3,
                        "pickupStartAt",
                        TestFoundation.NOW.plusSeconds(60).toString(),
                        "pickupEndAt",
                        TestFoundation.NOW.plusSeconds(7200).toString(),
                        "imageAsset",
                        "https://example.test/order.png"))
                .andExpect(status().isCreated()));
    var id = UUID.fromString(offer.get("id").asString());
    published.add(id);
    return id;
  }

  JsonNode order(String client, UUID offer) throws Exception {
    return tree(
        call(
                post("/api/v1/orders").header("Idempotency-Key", UUID.randomUUID().toString()),
                client,
                Map.of("offerId", offer, "quantity", 2, "paymentMethod", "CARD"))
            .andExpect(status().isCreated()));
  }

  @Test
  void realJwtPublicationReservationCancellationAndOwnership() throws Exception {
    var business = identity("BUSINESS");
    var otherBusiness = identity("BUSINESS");
    var client = identity("CLIENT");
    var otherClient = identity("CLIENT");
    var offer = publish(business);
    call(get("/api/v1/offers/" + offer), client, null).andExpect(status().isOk());
    call(
            post("/api/v1/orders").header("Idempotency-Key", "business-denied"),
            business,
            Map.of("offerId", offer, "quantity", 1, "paymentMethod", "CARD"))
        .andExpect(status().isForbidden());
    var order = order(client, offer);
    String ref = order.get("id").asString();
    assertThat(order.get("code").asString()).matches("[0-9]{4}");
    assertThat(order.get("price").decimalValue()).isEqualByComparingTo("8.00");
    assertThat(stock(offer)).isEqualTo(1);
    call(get("/api/v1/orders/" + ref), otherClient, null).andExpect(status().isNotFound());
    call(get("/api/v1/orders"), client, null)
        .andExpect(status().isOk())
        .andExpect(jsonPath("$.content[0].id").value(ref));
    call(get("/api/v1/businesses/me/orders"), business, null)
        .andExpect(status().isOk())
        .andExpect(jsonPath("$.content[0].id").value(ref));
    call(get("/api/v1/businesses/me/orders"), otherBusiness, null)
        .andExpect(status().isOk())
        .andExpect(jsonPath("$.content").isEmpty());
    call(
            post("/api/v1/orders/" + ref + "/cancel")
                .header("Idempotency-Key", UUID.randomUUID().toString()),
            client,
            Map.of("reason", "Changed plans"))
        .andExpect(status().isOk())
        .andExpect(jsonPath("$.status").value("CANCELED"))
        .andExpect(jsonPath("$.refund.status").value("SUCCEEDED"));
    assertThat(stock(offer)).isEqualTo(3);
  }

  @Test
  void pickupUsesRealJwtOwnershipAndFeedsImpact() throws Exception {
    var business = identity("BUSINESS");
    var intruder = identity("BUSINESS");
    var client = identity("CLIENT");
    var offer = publish(business);
    var order = order(client, offer);
    // Advance application time into the actual published pickup window, without sleeps or SQL
    // edits.
    ((MutableClock) clock).now = TestFoundation.NOW.plusSeconds(61);
    String path = "/api/v1/businesses/me/orders/" + order.get("id").asString() + "/validate";
    var code = Map.of("code", order.get("code").asString());
    call(post(path), intruder, code).andExpect(status().isNotFound());
    call(post(path), business, code)
        .andExpect(status().isOk())
        .andExpect(jsonPath("$.status").value("COMPLETED"));
    call(get("/api/v1/users/me/impact"), client, null)
        .andExpect(status().isOk())
        .andExpect(jsonPath("$.mealsRescued").value(2));
    assertThat(stock(offer)).isEqualTo(1);
  }
}
