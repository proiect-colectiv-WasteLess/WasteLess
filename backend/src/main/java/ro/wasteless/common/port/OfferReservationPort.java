package ro.wasteless.common.port;

import java.math.BigDecimal;
import java.util.UUID;

/** Additive B6 boundary: existing void OfferStockPort consumers remain source compatible. */
public interface OfferReservationPort extends OfferStockPort {
  Reservation reserveWithSnapshot(UUID offerId, int quantity);

  record Reservation(
      UUID offerId,
      int quantity,
      BigDecimal unitPrice,
      BigDecimal originalUnitPrice,
      String currency) {}
}
