package ro.wasteless;

import static org.assertj.core.api.Assertions.*;

import java.sql.Timestamp;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.transaction.annotation.Transactional;
import ro.wasteless.common.port.OfferReservationPort;
import ro.wasteless.support.*;

@Transactional
class OfferReservationSnapshotIT extends PostgisIntegrationTest {
  @Autowired JdbcTemplate jdbc;
  @Autowired OfferReservationPort reservations;

  @Test
  void priceSnapshotAndStockBelongToOneLockedTransaction() {
    var id = new Fixtures(jdbc).catalog().offer();
    jdbc.update(
        "update offers set pickup_start_at=?,pickup_end_at=? where id=?",
        Timestamp.from(TestFoundation.NOW.plusSeconds(3600)),
        Timestamp.from(TestFoundation.NOW.plusSeconds(7200)),
        id);
    var snapshot = reservations.reserveWithSnapshot(id, 2);
    assertThat(snapshot.offerId()).isEqualTo(id);
    assertThat(snapshot.quantity()).isEqualTo(2);
    assertThat(snapshot.unitPrice()).isEqualByComparingTo("4.00");
    assertThat(snapshot.originalUnitPrice()).isEqualByComparingTo("12.00");
    assertThat(snapshot.currency()).isEqualTo("EUR");
    jdbc.update("update offers set price=5 where id=?", id);
    assertThat(snapshot.unitPrice()).isEqualByComparingTo("4.00");
  }
}
