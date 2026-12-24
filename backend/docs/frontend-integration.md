# Frontend integration checklist (WAS-69)

The integrated Flutter app uses real authentication, business APIs and customer
discovery, orders and impact APIs. The basket and notifications remain local.
Business AI insights still use a local repository. Preserve model fields and wire
contracts when replacing the remaining local data sources.

| Screen | Endpoint | Mapping and status |
| --- | --- | --- |
| Welcome/login/register | POST /auth/register, /auth/login | AuthUser and AuthSession exist; registration then login |
| Customer home/explore | GET /categories, /offers/nearby | Deal JSON fields match the existing model; latitude/longitude, radiusKm, category and sort; pagination |
| Product | GET /offers/{id} | Deal.id is UUID, left is inventory, oldPrice/price numbers |
| Cart/checkout | POST /orders | Client-side basket; each placement sends offerId, quantity, paymentMethod (no card data) and unique Idempotency-Key |
| Success | GET /orders/{id} | Order.id is the reference, code is 4 digits; preserve display pickupWindow |
| Customer orders | GET /orders, POST /orders/{id}/cancel | status, createdAt, canceledAt are additive; refund subobject |
| Notifications | No backend notification resource yet | Existing local alerts have no corresponding server contract; track as a feature gap |
| Customer profile | GET/PATCH /users/me, GET /users/me/impact | UserView and impact metrics; PUT/DELETE /users/me/location for explicit consent |
| Business dashboard | GET /businesses/me/dashboard, /businesses/me/offers | Business API is wired; dashboard aggregates and paginated offers |
| Business create/edit | POST/PATCH /businesses/me/offers, POST /media/images | OfferInput uses quantity, pickupStartAt/pickupEndAt ISO instants, imageAsset, locationId; pause/resume endpoints |
| Business orders | GET /businesses/me/orders, POST /businesses/me/orders/{id}/validate-pickup | BusinessOrder display keys and status; body code |
| Business AI insights | GET /businesses/me/offers/predictions | Forecast resource has modelVersion/degraded/risk; remove static invented pricing recommendations when wiring |
| Business profile | GET/PATCH /businesses/me and /users/me; /businesses/me/locations | Existing API wiring; remote image paths are HTTP(S) |

Use the configured API base URL: localhost for web/desktop, 10.0.2.2 for
the Android emulator, HTTPS for deployed clients. Every private call sends
Authorization: Bearer. Keep refresh credentials in OS-backed secure storage and
rotate using POST /auth/refresh; on 401 perform a single refresh then retry once.
Never log tokens or card data. Clear the session on logout or failed refresh.
Display ProblemDetail.message and map fieldErrors to forms. Retry a request with
the same idempotency key and payload; use a new key for an intentional new order
or cancellation. The app must request location permission and user consent
before PUT /users/me/location. Explicit coordinates may be used for nearby query
without persisting them.

## Manual acceptance

On an isolated seeded backend, client login -> nearby -> order -> cancel ->
verify refund and restocked offer. Business login -> create an offer -> pause ->
verify hidden -> resume -> customer order -> advance test time to pickup window
-> business validate four-digit code -> completed on both sides. The automated
AuthenticatedOrdersIT and business integration tests cover backend flows.
The opt-in Flutter smoke test exercises the AppStore and live HTTP clients for
both roles. Run it from frontend against an isolated, seeded backend with
LIVE_API=1 and `flutter test test/live --dart-define=API_BASE_URL=http://localhost:8080`.
The full manual UI pass through pickup and completion remains a release check.

Use the Postman smoke collection and backend contract tests to isolate any wire
mismatch before changing Dart models. Do not treat time display strings as ISO
timestamp fields or Order.price as per-unit price.
