# Flutter API integration checklist

Use /api/v1 on the backend. In local development the Android emulator uses
http://10.0.2.2:8080 and the host uses http://localhost:8080. Device and
deployed URLs are environment settings. Send the bearer access token on
authenticated requests. Store refresh tokens in platform secure storage,
serialize concurrent refresh attempts, rotate both tokens together, and
clear the session when refresh fails. Handle ProblemDetail by code and
fieldErrors. Include the response request ID in support reports.

| Flutter screen | Data source / action |
| --- | --- |
| Welcome / role selection | POST /auth/register or /auth/login and GET /users/me |
| Customer home and explore | GET /categories and /offers/nearby; read content for the Deal list |
| Product | GET /offers/{id} |
| Cart | Local selection, with GET /offers/{id} for price and availability |
| Checkout / success | POST /orders then GET /orders/{id} |
| Customer orders | GET /orders with status/page/size; POST /orders/{id}/cancel |
| Notifications | Existing screen has static notices. The current backend contract has no notifications endpoint. |
| Customer profile | GET/PATCH/DELETE /users/me and GET /users/me/impact |
| Business dashboard | GET /businesses/me/dashboard and /businesses/me/offers |
| Create/edit offer | GET /categories and /businesses/me/locations; POST /media for image; POST/PATCH /businesses/me/offers |
| Business orders | GET /businesses/me/orders with status/page/size; POST /businesses/me/orders/{id}/validate-pickup |
| Business profile | GET/PATCH /businesses/me and GET /businesses/me/locations |
| AI insights | Existing Flutter repository is in-memory. Business-facing prediction endpoints are tracked separately. |

Preserve the fields and display formats in [the API contract](api-contract.md).
Map a Deal from the returned id, name, shop, oldPrice, price, distanceKm,
pickupStart, pickupEnd, left, rating, imageAsset, category and description.
Map BusinessOffer from id, title, imageAsset, available, price, originalPrice,
stockLevel, category, description, pickupWindow and isPaused. Map BusinessOrder
from id, quantity, itemName, shop, imageAsset, pickupWindow, code, price,
timeAgo and isCompleted, with the additive status, createdAt and canceledAt.
Use status for the canceled tab and keep isCompleted true only for COMPLETED.
The frontend owners still need to agree on remote image rendering and the
unsupported category value identified in the contract.

1. Log in using the documented dev account for the selected role. After
   explicit location consent, submit the current coordinates with PUT
   /users/me/location. Nearby search takes latitude, longitude and radiusKm
   on the catalog branch. Deleting the location must clear persisted coordinates.
2. Place an order with offerId, quantity and paymentMethod, using a fresh
   Idempotency-Key per logical action. Reuse that key for retries. Confirm
   the order appears in Active. Cancel it with a separate stable key and
   confirm the canceled tab, successful stub refund and restored stock.
3. As a business, create an offer, pause it and confirm it is absent from
   discovery. Resume it and place an order as the client. As the business,
   validate the returned pickup code and confirm the order moves to completed.
4. Keep HTTP wiring to the client, secure token persistence, replacing
   AppStore data access, and login/register screens. Confirm server response
   fields before changing any model.

The complete Flutter pass requires one deployment containing the auth,
catalog and order implementations together. As of this review those changes
are on separate branches. The contract still needs owner sign-off. The
catalog branch currently uses latitude/longitude while the proposal lists
lat/lng. The order branch requires an Idempotency-Key for cancel as well as
placement. Confirm both points with the owners before freezing the contract.

## Temporary integration verification

A local checkout combined the platform branch with auth 160a747, catalog and
prediction consumer daa37c6, and the order changes through 2ba1b4d. The
four-digit order pickup migration and the ML migration both had version V6.
The local checkout adapted the order migration to V9 and updated the test
fixtures for the four-digit constraint.

The API smoke ran through two seeded accounts: order, cancel, successful
refund and restock; create offer, pause, resume, order, validate pickup and
complete. Run scripts/integration_smoke.py against the integrated dev API to
repeat these checks. This covers the HTTP flows. The Flutter screens still
use AppStore data and need a separate device walkthrough after HTTP wiring.

The first integrated suite also found differences in the expiry timestamp
used by the catalog and order code, and in the expected behavior at repeated
account deletion and reuse of the anonymized email. These belong in the
integration review before merging the feature branches.

In a targeted rerun, applying expires_at consistently made the order contract
tests pass. Returning the already-deleted result before checking the erased
password also made repeated deletion return 202 again. The remaining account
test expects the old email to be rejected on new registration. The anonymized
record no longer reserves it and registration returned 201. Align this policy
with the auth owner before carrying the local fixes into the integration
branch.
