package ro.wasteless.order.infrastructure;

import java.util.*;
import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.jdbc.core.namedparam.NamedParameterJdbcTemplate;
import org.springframework.stereotype.Component;
import ro.wasteless.common.api.*;
import ro.wasteless.common.security.CurrentUser;

@Component
public class BusinessOwnerLookup {
  private final JdbcTemplate jdbc;
  private final CurrentUser user;

  public BusinessOwnerLookup(JdbcTemplate jdbc, CurrentUser user) {
    this.jdbc = jdbc;
    this.user = user;
  }

  public UUID currentBusiness() {
    return jdbc
        .query(
            "select id from businesses where owner_user_id=? and deleted_at is null and status='ACTIVE'",
            (r, n) -> r.getObject(1, UUID.class),
            user.id())
        .stream()
        .findFirst()
        .orElseThrow(
            () ->
                new DomainException(
                    ErrorCode.NOT_FOUND, HttpStatus.NOT_FOUND, "Business not found"));
  }

  public Map<UUID, String> customerNames(Collection<UUID> customers) {
    if (customers.isEmpty()) return Map.of();
    Map<UUID, String> names = new HashMap<>();
    new NamedParameterJdbcTemplate(jdbc)
        .query(
            "select id,first_name,last_name from users where id in (:ids)",
            Map.of("ids", customers),
            rs -> {
              String first = rs.getString("first_name");
              String last = rs.getString("last_name");
              first = first == null || first.isBlank() ? "Customer" : first.strip();
              names.put(
                  rs.getObject("id", UUID.class),
                  last == null || last.isBlank()
                      ? first
                      : first
                          + " "
                          + new String(Character.toChars(last.strip().codePointAt(0)))
                          + ".");
            });
    return names;
  }
}
