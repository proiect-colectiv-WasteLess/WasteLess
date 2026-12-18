package ro.wasteless.offer.api;

import java.util.UUID;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.*;
import ro.wasteless.common.api.PageResponse;

@RestController
@RequestMapping("/api/v1/businesses/me/offers")
@PreAuthorize("hasRole('BUSINESS')")
public class OfferPredictionController {
  private final OfferPredictionService predictions;

  public OfferPredictionController(OfferPredictionService predictions) {
    this.predictions = predictions;
  }

  @GetMapping("/predictions")
  public PageResponse<OfferPredictionResponse> list(
      @RequestParam(defaultValue = "ACTIVE") String status,
      @RequestParam(required = false) String category,
      @RequestParam(defaultValue = "0") int page,
      @RequestParam(defaultValue = "20") int size) {
    return predictions.list(status, category, page, size);
  }

  @GetMapping("/{id}/prediction")
  public OfferPredictionResponse single(@PathVariable UUID id) {
    return predictions.single(id);
  }
}
