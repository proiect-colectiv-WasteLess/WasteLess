package ro.wasteless.offer.api;

import java.time.Clock;
import java.util.*;
import java.util.stream.Collectors;
import org.springframework.data.domain.*;
import org.springframework.data.jpa.domain.Specification;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import ro.wasteless.business.api.*;
import ro.wasteless.common.api.PageResponse;
import ro.wasteless.common.port.SalesPredictionPort;
import ro.wasteless.common.port.SalesPredictionPort.*;
import ro.wasteless.offer.domain.*;
import ro.wasteless.offer.infrastructure.*;

@Service
@PreAuthorize("hasRole('BUSINESS')")
@Transactional(readOnly = true)
public class OfferPredictionService {
  private final BusinessAccess access;
  private final OfferRepository offers;
  private final OfferCategoryRepository categories;
  private final SalesPredictionPort predictions;
  private final Clock clock;

  public OfferPredictionService(
      BusinessAccess access,
      OfferRepository offers,
      OfferCategoryRepository categories,
      SalesPredictionPort predictions,
      Clock clock) {
    this.access = access;
    this.offers = offers;
    this.categories = categories;
    this.predictions = predictions;
    this.clock = clock;
  }

  public PageResponse<OfferPredictionResponse> list(
      String status, String category, int page, int size) {
    if (page < 0 || size < 1 || size > 50)
      throw new CatalogValidationException("page", "page must be >=0 and size between 1 and 50");
    var business = access.current().getId();
    OfferStatus requested;
    try {
      requested = "ALL".equals(status) ? null : OfferStatus.valueOf(status);
    } catch (IllegalArgumentException e) {
      throw new CatalogValidationException("status", "Unknown offer status");
    }
    UUID categoryId = null;
    if (category != null && !category.isBlank())
      categoryId =
          categories
              .findBySlugAndIsActiveTrue(
                  "fruitAndVeg".equals(category) ? "fruit-and-veg" : category)
              .or(
                  () ->
                      "fruit-and-veg".equals(OfferCategory.canonicalSlug(category))
                          ? categories.findBySlugAndIsActiveTrue("fruitAndVeg")
                          : Optional.empty())
              .orElseThrow(() -> new CatalogValidationException("category", "Unknown category"))
              .getId();
    final UUID filterCategory = categoryId;
    Specification<Offer> filter =
        (root, q, cb) -> {
          var predicates = new ArrayList<jakarta.persistence.criteria.Predicate>();
          predicates.add(cb.equal(root.get("businessId"), business));
          if (requested == OfferStatus.DELETED) predicates.add(cb.isNotNull(root.get("deletedAt")));
          else {
            predicates.add(cb.isNull(root.get("deletedAt")));
            if (requested != null) predicates.add(cb.equal(root.get("status"), requested));
          }
          if (filterCategory != null)
            predicates.add(cb.equal(root.get("categoryId"), filterCategory));
          return cb.and(predicates.toArray(jakarta.persistence.criteria.Predicate[]::new));
        };
    var selected =
        offers.findAll(
            filter,
            PageRequest.of(
                page, size, Sort.by(Sort.Order.desc("createdAt"), Sort.Order.desc("id"))));
    var responses = score(business, selected.getContent());
    return new PageResponse<>(
        responses, page, size, selected.getTotalElements(), selected.getTotalPages());
  }

  public OfferPredictionResponse single(UUID id) {
    var business = access.current().getId();
    var offer = offers.findByIdAndBusinessId(id, business).orElseThrow(BusinessAccess::notFound);
    return score(business, List.of(offer)).getFirst();
  }

  private List<OfferPredictionResponse> score(UUID business, List<Offer> selected) {
    if (selected.isEmpty()) return List.of();
    var categoryIds = selected.stream().map(o -> o.categoryId).collect(Collectors.toSet());
    var slugs =
        categories.findAllById(categoryIds).stream()
            .collect(
                Collectors.toMap(
                    OfferCategory::getId, c -> OfferCategory.canonicalSlug(c.getSlug())));
    var now = clock.instant();
    var inputs =
        selected.stream()
            .map(
                o ->
                    new ScoringOffer(
                        o.getId(),
                        o.price,
                        o.originalPrice,
                        slugs.getOrDefault(o.categoryId, "other"),
                        o.quantityTotal,
                        o.quantityAvailable,
                        o.pickupStartAt,
                        o.pickupEndAt,
                        o.getCreatedAt(),
                        now))
            .toList();
    var forecasts = predictions.forecastsFor(business, inputs);
    var byId = forecasts.stream().collect(Collectors.toMap(Forecast::offerId, f -> f));
    return selected.stream()
        .map(
            o -> {
              var f = byId.get(o.getId());
              return new OfferPredictionResponse(
                  o.getId(),
                  o.title,
                  o.quantityAvailable,
                  f.expectedLeftoverUnits(),
                  f.unsoldProbability(),
                  f.riskLevel(),
                  f.modelVersion(),
                  f.degraded(),
                  f.generatedAt());
            })
        .toList();
  }
}
