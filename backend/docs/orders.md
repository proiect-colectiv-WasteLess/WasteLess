# Orders, payments and fulfilment

WAS-42 through WAS-55 are integrated on was-42-55-integration, created from current
main (5c65668). Original ticket branches remain intact. This delivery reuses the
existing account/JWT implementation, catalog reservation adapter and migrations;
it does not modify main, teammate branches, Flutter or root configuration.

WAS-42 maps the existing P13 orders schema with scalar identifiers and durable snapshots.
References use the database sequence. Four-digit codes, including leading zeroes, are
serialized per business and protected by a partial unique index. V6 adjusts the P13
six-digit constraint with explicit approval. Existing six-digit codes become their
last four digits; clients displaying previously issued codes must refresh order details.
An active per-business suffix collision aborts the transaction and must be resolved
before deployment; migration never silently allocates a different random code.

The foundation framework versions and Java 21 target remain unchanged.

WAS-43: PAYMENT_MODE=mock selects a deterministic local payment port. The existing
Compose default PAYMENT_MODE=stub selects the same adapter outside prod, so local
startup remains compatible. Production stub mode deliberately has no payment bean;
production needs an explicitly configured provider. There is no live bank adapter.
Charge
amounts 13.13 / 14.14 simulate decline / timeout, 15.15 makes refunds permanently
fail, 16.16 makes the first two refund attempts transiently fail. Normal amounts
succeed. CARD, APPLE_PAY and GOOGLE_PAY are recorded, never card credentials.
Captured payment amount/currency are immutable (no setters, non-updatable columns).
To replace the mock implement common.port.PaymentGateway in a different mode;
order code depends only on that port. The common port retains charge/refund and
adds explicit authorize/capture operations. Their defaults fail explicitly until
a provider implements them; the supplied mock and test HTTP provider implement both.
Real-provider timeout/DB-commit reconciliation must be implemented by that adapter;
this local provider does not claim distributed atomicity for a future remote bank.

WAS-44: POST /api/v1/orders accepts offerId, integer quantity and paymentMethod.
Idempotency-Key is required; WAS-45 supplies durable replay. Order.id in JSON is
the WL reference, not the internal UUID. The response preserves Flutter keys;
UTC timestamps and date-aware Bucharest pickup labels are computed by an injected
Clock. Source image URLs are preserved; null means the frontend should use a placeholder.
No Flutter files are modified.

The installed catalog OfferStockAdapter implements OfferReservationPort and performs
the stock decrement in the same transaction. No fallback stock bean is installed.
The order reader checks business availability and expiry, locks the source offer,
and checks its price snapshot against the catalog reservation snapshot. The catalog
enforces active status, pickup end and stock under a database row lock. Currency
EUR and total NUMERIC(10,2) bounds are checked.
Payment is authorize+capture through the common port; no provider class is imported.
The existing JWT decoder and account-status filter supply the UUID principal and
ROLE_CLIENT/ROLE_BUSINESS. No authentication bypass or replacement login is introduced.

WAS-45: Idempotency-Key is required (1..100 characters) on create and cancel.
The database unique key atomically serializes concurrent claims. The claim, side
effects and JSON result commit together: no successful response is visible before
its order/payment commits. JSONB replay preserves JSON values and original status;
object member order is insignificant. Different canonical DTO payload -> 409
IDEMPOTENCY_MISMATCH. Rejected/rolled-back requests do not cache a success.
Keys expire after 24h; expired bodies are never returned and a new claim replaces
the expired row. JdbcIdempotencyStore.purgeExpired is available to P18 cleanup.
The mock rolls back its local operation cache if the application transaction fails.

WAS-46: GET /orders?status=ACTIVE|COMPLETED|CANCELED&page=0&size=20 and
GET /orders/{WL-reference} are CLIENT-only. Other users see 404 on detail.
Pages are bounded to 100, sorted createdAt descending with a stable id tie-breaker.
List/detail use stored snapshots after hard offer deletion (FK becomes null).
The additive refund object contains status, amount, currency and a safe failure
reason for the canceled tab; null means no refund exists. No live offer is needed.

WAS-47: POST /orders/{reference}/cancel with {reason?} requires the owner CLIENT
and Idempotency-Key. Default cutoff is strictly before pickupStartAt; optional
app.orders.cancel-grace-seconds (>=0) extends it. Order lock serializes cancellation
and pickup. Successful full refund, CANCELED transition and restock commit together.
Already-canceled requests return 200 without another refund or restock. If the source
offer has been hard-deleted, refund/cancellation still succeed using order snapshots;
there is no remaining inventory row to restore.

Refund failure policy: persist FAILED refund, keep order ACTIVE and stock reserved,
return 502 REFUND_FAILED. The failed response is replayed for its original request key;
a fresh attempt uses a new key. Detail exposes the failure. No failed refund is
reported as refunded. Provider details are not exposed in error messages.

WAS-48: Refund records map P13. The captured payment row is locked before summing
prior successful refunds; only the remaining captured amount can be returned.
Transient failures retry at 30s, 60s (default maximum 3 attempts, capped backoff 30min);
permanent failures do not retry. Attempts are encoded as safe failure-code#attempt
in P13 failure_reason because the shared schema has no retry columns. No sleep is
used in requests or tests. Config: app.orders.refund-max-attempts (1..8),
refund-backoff-seconds, refund-pending-age-seconds, refund-reconciliation-delay-ms.
Pending refunds are reconciled after 300s by default; a bounded 100-order batch runs
each minute. Each retry locks the order and rechecks ACTIVE/cutoff, so validation
winning first cannot lead to a later refund. Success cancels and restores stock
in the same transaction. Original failed HTTP replies remain replayable; fresh
GET shows reconciliation outcome. Existing failed rows remain visible.

WAS-49: GET /businesses/me/orders has the same bounded pagination and optional
status filter as customer history. Business identity is resolved from the current
owner, never a request parameter. It reuses all Order UI keys, adds customerName
(first name + last initial) and never selects customer contact fields.

WAS-50: POST /businesses/me/orders/{reference}/validate with {code:"1234"}.
The /validate-pickup alias preserves P2's proposed route. Owner business only;
other businesses receive 404. ACTIVE, matching code and pickupStartAt <= now <=
pickupEndAt + 900 seconds are required. Completed repeats return 200, without a
second transition. Canceled orders cannot be completed. Configurable pickup-grace-seconds.
Code comparison uses constant-time bytes; errors never repeat codes.
Five wrong codes in 300s block subsequent attempts (429), scoped to the owned order.
The bounded single-instance limiter uses injected Clock, expires entries and clears
on success. Multiple app replicas require a shared limiter adapter before scaling.

WAS-51: OrderAudit is an append-only port. Creation, completion, cancellation
and refund transitions insert history in the same transaction as the state change.
Refund rows use REFUND_PENDING/REFUND_FAILED/REFUND_SUCCEEDED in P13's text
status columns, independently of the order's three terminal-state rules.
Rejected actions roll back their attempted audit rows; a committed failed refund
is a real refund-state change, not a canceled order. History has no update/delete
application API and survives offer deletion. Completion/cancellation publish the
shared in-process events only after commit; replays do not publish duplicates.
Listener failures are logged after commit without reporting the committed order
as rolled back. These are local events, not a durable external message queue.

WAS-52: GET /users/me/impact is CLIENT-only, aggregate-only and uses P14's
customer/status index. Completed EUR orders contribute quantity meals, quantity *
(originalUnitPrice - unitPrice) savings, and 1.2 kg CO2 per meal. ACTIVE/CANCELED
orders never contribute. ImpactLevels is the single source for levels 1..5:
0, 10, 25, 50, 100 meals; mealsToNextLevel is zero at maximum level.

WAS-53: GET /businesses/me/dashboard?from=YYYY-MM-DD&to=YYYY-MM-DD is BUSINESS-only.
Defaults to today in Europe/Bucharest; to defaults to from. Bounds are inclusive
local dates, converted to a half-open UTC interval (including DST rules), maximum
367 inclusive days. Completed-at determines revenue/products/completed counts;
created-at determines ACTIVE count; canceled-at determines CANCELED count.
Offer counts are current inventory (independent of date range), excluding deleted
offers; active must be orderable. Revenue is completed EUR totals only, commission
10% rounded HALF_UP to cents, net = revenue - commission. These are metrics only:
no fee collection, payout or payment infrastructure is added.

WAS-54: Full regression tests include MockMvc JSON contracts and role/ownership
boundaries, real Flyway+PostGIS persistence, stock/payment side effects, refund
policy, cancellation replay, metrics and pickup. A WireMock-backed test-only
PaymentGateway proves the order service does not depend on the local provider
and that HTTP provider failure rolls stock back. Clock is fixed by P19.

Run ./mvnw clean verify with Docker (default postgis/postgis:16-3.4 Testcontainers).
Without Docker, point TEST_DB_URL, TEST_DB_USERNAME, TEST_DB_PASSWORD at an isolated
PostgreSQL database with PostGIS available; all integration classes share that DB.
No integration test silently skips. Never use a real business database: fixtures
write data and migration tests create/drop isolated schemas. Order tests explicitly
use the mock; baseline tests use the compatible stub alias. No real card data is sent.
Strict JSON rejects unknown ownership/price fields, fractional integer quantities
and numeric enum ordinals. Header/parameter validation uses the common ProblemDetail.

WAS-55: Real PostgreSQL concurrency tests synchronize with latches, not sleeps.
Twelve simultaneous requests for five units produce exactly five captured
payments/orders, zero stock, five distinct active pickup codes and five creation
audit rows. Identical concurrent keys execute once. Parallel cancellation produces
one refund/restock and one terminal audit row. Pickup/cancel race enables a grace
policy so both are eligible and checks exactly one winner. Pause, soft deletion
and hard deletion holding the offer lock make concurrent placement fail without
an order/payment. Successful placement before a later pause remains valid:
the offer lock defines the linearization order, not the final offer flag alone.

## Integration verification

On 2026-12-09, JDK 21.0.13 and real PostgreSQL 14.20/PostGIS 3.6 on Windows:
`mvnw clean spotless:apply verify` passed 40 unit/architecture tests and 81 integration
tests, with zero failures, errors or skips. Packaging, Spotless and JaCoCo passed.

The full suite includes the existing account/catalog/platform tests, the C order
regressions and AuthenticatedOrdersIT. The latter uses actual registration/login
tokens through the production JWT filter, publishes through B's HTTP API, reserves
through B's real stock adapter, checks cross-account isolation and cancellation,
and advances an injected test Clock for pickup and impact. No JWT mock is used there.

Docker is not installed here: the default Testcontainers PostgreSQL 16/PostGIS 3.4
image path was not executed. The external-database mode ran all migrations and
tests against actual PostgreSQL/PostGIS, not an in-memory replacement.

Other C tests use Spring Security test principals for focused role/ownership coverage.
Flutter integration is not included.
Only the deterministic payment adapter is delivered; a real payment provider
requires reconciliation/compensation for external-network/commit failure.

## Demonstration with existing account/catalog APIs

Use the registration/login JSON in [accounts](auth-accounts.md): register BUSINESS,
then log in and retain accessToken. Registration returns a public user, not a token.
Complete the business address with PUT /api/v1/businesses/me/location and publish
POST /api/v1/businesses/me/offers as in [catalog](catalog.md); use future ISO UTC
pickupStartAt/pickupEndAt, category bakery, quantity 3, price 4 and originalPrice 12.
Save the returned offer UUID. Register/log in CLIENT and retain its accessToken.
The following bash/cURL commands use those returned values (no real secrets in files):

```bash
API=http://localhost:8080/api/v1
CLIENT_TOKEN='<client accessToken>'
BUSINESS_TOKEN='<business accessToken>'
OFFER_ID='<published offer UUID>'
curl -sS "$API/offers/$OFFER_ID" -H "Authorization: Bearer $CLIENT_TOKEN"
curl -sS -X POST "$API/orders" \
  -H "Authorization: Bearer $CLIENT_TOKEN" -H 'Content-Type: application/json' \
  -H 'Idempotency-Key: demo-create-1' \
  -d "{\"offerId\":\"$OFFER_ID\",\"quantity\":2,\"paymentMethod\":\"CARD\"}"
# Copy response.id (WL reference) and response.code (four-character string).
ORDER_REF='<response.id>'
curl -sS "$API/businesses/me/offers/$OFFER_ID" -H "Authorization: Bearer $BUSINESS_TOKEN"
# available is now 1. Identical create key/body returns the same order, without another decrement.
curl -sS "$API/orders/$ORDER_REF" -H "Authorization: Bearer $CLIENT_TOKEN"
curl -sS "$API/businesses/me/orders" -H "Authorization: Bearer $BUSINESS_TOKEN"
curl -sS -X POST "$API/orders/$ORDER_REF/cancel" \
  -H "Authorization: Bearer $CLIENT_TOKEN" -H 'Content-Type: application/json' \
  -H 'Idempotency-Key: demo-cancel-1' -d '{"reason":"Changed plans"}'
curl -sS "$API/businesses/me/offers/$OFFER_ID" -H "Authorization: Bearer $BUSINESS_TOKEN"
# available returns to 3; order status CANCELED and refund SUCCEEDED.
```

For pickup, create a separate order and, during its pickup window, POST
/api/v1/businesses/me/orders/{reference}/validate with the owner business token
and JSON `{"code":"<four digits from the order>"}`. It becomes COMPLETED, without
restocking; /users/me/impact and /businesses/me/dashboard reflect completion.
The same flow runs automatically in AuthenticatedOrdersIT with a controlled Clock.
Use fresh idempotency keys for new actions; cancellation after pickup starts is rejected.
