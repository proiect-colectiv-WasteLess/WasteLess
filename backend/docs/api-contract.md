# API contract proposal (WAS-68)

The platform, accounts, catalog/media and WAS-42–WAS-55 orders are integrated on this branch. Frontend HTTP wiring remains a separate handoff. See [catalog delivery](catalog.md), [image storage](media.md), [accounts](auth-accounts.md) and [orders](orders.md). Generated /v3/api-docs describes implemented endpoints.

## Wire rules

Base /api/v1; Authorization: Bearer <access token>; JSON camelCase; UUID identifiers as strings, except Order.id is the WL reference. Persisted timestamps and timestamp API fields use ISO-8601 UTC. Money is a JSON number in EUR with at most two decimals; backend calculations use BigDecimal without silent rounding. Single objects and arrays have no wrapper. Paginated lists alone return {content,page,size,totalElements,totalPages}; zero-based page, default size 20, maximum 100.

Existing Flutter display fields are preserved: Deal.pickupStart/pickupEnd are HH:mm strings, pickupWindow is HH:mm–HH:mm, and Order.timeAgo is a display string. These are NOT ISO timestamps. Derive display times using the business timezone at the API mapping boundary (Bucharest demo: Europe/Bucharest); expose additive pickupStartAt/pickupEndAt for absolute times. Existing category labels on BusinessOffer are display strings (e.g. Bakery); Deal.category is a lowercase enum. The proposed `other` category needs an additive frontend enum value before it is returned to Deal consumers.

## Endpoint ownership

| Method | Path | Owner / result |
|---|---|---|
| POST | /auth/register | A; 201 public user, no automatic login |
| POST | /auth/login | A; access/refresh tokens and user |
| POST | /auth/refresh, /auth/logout | A; rotate/revoke refresh token |
| POST | /auth/password-reset/request, /auth/password-reset/confirm | A; generic response, no account enumeration |
| GET/PATCH/DELETE | /users/me | A; current user/update/account deletion |
| PUT/DELETE | /users/me/location | A; consented coordinates/withdraw consent |
| GET | /users/me/impact | C; saved money/meals/impact |
| GET | /admin/users | A; admin-only PageResponse |
| GET | /categories | B; public array |
| GET | /offers/nearby | B; public PageResponse of Deal, latitude/longitude/radiusKm/category/query/page/size |
| GET | /offers/{id}, /businesses/{id} | B; public detail |
| GET/PATCH | /businesses/me | B; owned business |
| GET/POST | /businesses/me/locations | B; owned locations |
| GET/POST | /businesses/me/offers | B; PageResponse/create |
| GET/PATCH/DELETE | /businesses/me/offers/{id} | B; owned offer/detail/soft deletion |
| POST | /businesses/me/offers/{id}/pause, /businesses/me/offers/{id}/resume | B; updated Offer |
| GET | /businesses/me/offers/predictions | B; owned PageResponse of forecasts, status/category/page/size |
| GET | /businesses/me/offers/{id}/prediction | B; owned forecast, other businesses return 404 |
| GET/POST | /orders | C; own PageResponse/create order |
| GET | /orders/{id} | C; own Order |
| POST | /orders/{id}/cancel | C; own Order, refund/restock |
| GET | /businesses/me/orders | C; PageResponse, status filter |
| POST | /businesses/me/orders/{id}/validate-pickup | C; body {code}, completed Order |
| GET | /businesses/me/dashboard | C; aggregates |
| POST | /media/images | B; BUSINESS multipart file, {url} |

The existing account security configuration permits auth endpoints, validates JWTs and checks account status; unspecified routes remain denied. The principal name is the user UUID, used by CurrentUser. B implements OfferReservationPort (including OfferStockPort)/StoragePort, C implements PaymentGateway/IdempotencyStore. Shared interfaces contain no feature dependencies. Reservation fails atomically on insufficient stock; claim is an atomic unique-key insert. Payment providers must honor passed idempotency keys and implement authorize/capture for order placement. The local adapter is a deterministic mock, not a live payment service.

## DTO examples

Prediction endpoints are additive resources; BusinessOffer and Deal stay unchanged. Forecast fields are `offerId,title,available,expectedLeftoverUnits,unsoldProbability,riskLevel,modelVersion,degraded,generatedAt`. Risk is LOW/MEDIUM/HIGH, numbers are JSON numbers, generatedAt is ISO UTC. Model failures return a valid 200 with the versioned M5 fallback and degraded=true. See [prediction configuration and M1 contract](predictions.md).

Deal:
```json
{"id":"00000000-0000-0000-0000-000000000001","name":"Bakery bag","shop":"Fresh Bakery","oldPrice":12.00,"price":4.00,"distanceKm":1.2,"pickupStart":"17:30","pickupEnd":"19:00","left":3,"rating":4.9,"imageAsset":"https://example.test/bag.jpg","category":"bakery","description":"Surprise bag"}
```
Offer:
```json
{"id":"00000000-0000-0000-0000-000000000001","title":"Bakery bag","imageAsset":"https://example.test/bag.jpg","available":3,"price":4.00,"originalPrice":12.00,"stockLevel":"low","category":"Bakery","description":"Surprise bag","pickupWindow":"17:30–19:00","isPaused":false}
```
Order:
```json
{"id":"WL-000001","quantity":1,"itemName":"Bakery bag","shop":"Fresh Bakery","imageAsset":"https://example.test/bag.jpg","pickupWindow":"Today, 17:30-19:00","code":"1234","price":4.00,"timeAgo":"Just now","isCompleted":false,"status":"ACTIVE","createdAt":"2026-11-16T15:00:00Z","canceledAt":null,"refund":null}
```
Order.price is total paid (quantity × unit price), not unit price. status ACTIVE|COMPLETED|CANCELED; isCompleted is true only for COMPLETED. stockLevel low|medium|high. Deal categories bakery|meals|groceries|desserts|fruitAndVeg|drinks; `other` is pending frontend compatibility review. Remote imageAsset rendering must be agreed with frontend before HTTP wiring (existing assets are local paths).

POST /orders body: {offerId,quantity,paymentMethod}; require Idempotency-Key. Same user/scope/key and request hash replay saved status/body; different payload returns 409 IDEMPOTENCY_MISMATCH. Concurrent matching claims serialize in PostgreSQL and replay after commit. Never persist card data. Cancel body {reason}, also requiring Idempotency-Key; pickup validation body {code}, exactly four digits. CLIENT sees only own orders; BUSINESS sees/validates only orders for its own business. The /validate alias is also available. See [order contracts and verification](orders.md).

## Errors

RFC 9457 application/problem+json, status/title/detail plus code/message/traceId/fieldErrors. Each field error is {field,message}; never echo rejected secrets. X-Request-Id is accepted only as 1–64 letters/digits/underscore/hyphen; otherwise generated and returned.

400 VALIDATION_FAILED/MISSING_LOCATION; catalog field validation uses 422 VALIDATION_FAILED; unsupported image content uses 415 VALIDATION_FAILED; 401 UNAUTHORIZED; 403 FORBIDDEN; 404 NOT_FOUND; 409 CONFLICT/OFFER_SOLD_OUT/OFFER_NOT_AVAILABLE/ORDER_NOT_CANCELABLE/INVALID_PICKUP_CODE/IDEMPOTENCY_MISMATCH; 429 RATE_LIMITED; 502 REFUND_FAILED. MVC errors use the same ProblemDetail shape and keep HTTP headers such as Allow for a 405. Unexpected server errors use INTERNAL_ERROR with a generic client message. Failures must not expose SQL, tokens or personal coordinates.


## Compatibility and release

Breaking changes require a new /api/v2 route; additive v1 fields retain their existing semantics.
The executable smoke collection is [wasteless.postman_collection.json](wasteless.postman_collection.json), with [local](wasteless-local.postman_environment.json) and [CI](wasteless-ci.postman_environment.json) environments. Set the disposable dev account password at runtime.
See [frontend integration](frontend-integration.md) for screen-by-screen mapping and known gaps.
Team signoff and an actual Flutter run remain separate from contract automation.
