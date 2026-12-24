package ro.wasteless.order.service;

import java.time.Clock;
import java.util.*;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.jdbc.core.namedparam.NamedParameterJdbcTemplate;
import org.springframework.stereotype.Component;
import ro.wasteless.order.api.OrderResponse;
import ro.wasteless.order.domain.FoodOrder;

@Component
public class OrderViews {
  private final JdbcTemplate jdbc;
  private final Clock clock;

  public OrderViews(JdbcTemplate jdbc, Clock clock) {
    this.jdbc = jdbc;
    this.clock = clock;
  }

  public OrderResponse view(FoodOrder order) {
    return pageViews(List.of(order)).get(order.id);
  }

  public Map<UUID, OrderResponse> pageViews(List<FoodOrder> orders) {
    if (orders.isEmpty()) return Map.of();
    var ids = orders.stream().map(order -> order.id).toList();
    Map<UUID, OrderResponse.RefundView> refunds = new HashMap<>();
    new NamedParameterJdbcTemplate(jdbc)
        .query(
            """
        select distinct on (order_id) order_id,status,amount,currency,failure_reason
        from refunds where order_id in (:ids)
        order by order_id,requested_at desc,id desc
        """,
            Map.of("ids", ids),
            rs -> {
              refunds.put(
                  rs.getObject("order_id", UUID.class),
                  new OrderResponse.RefundView(
                      rs.getString("status"),
                      rs.getBigDecimal("amount"),
                      rs.getString("currency"),
                      rs.getString("failure_reason")));
            });
    Map<UUID, OrderResponse> result = new HashMap<>();
    for (var order : orders)
      result.put(order.id, OrderResponse.of(order, clock).withRefund(refunds.get(order.id)));
    return result;
  }
}
