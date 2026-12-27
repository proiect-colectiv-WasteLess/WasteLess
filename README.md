# WasteLess

WasteLess helps people rescue delicious surplus food from local businesses —
and helps those businesses waste less.

## Repository layout

```
WasteLess/
├── README.md
└── frontend/                 # Flutter application
    ├── assets/
    │   ├── fonts/            # Plus Jakarta Sans (variable)
    │   └── images/           # Brand photography
    ├── lib/
    │   ├── main.dart         # Entry point + system chrome
    │   ├── app.dart          # MaterialApp + theme + routing
    │   ├── core/             # Cross-feature foundations
    │   │   ├── auth/         # Shared logout flow
    │   │   ├── constants/    # Asset paths
    │   │   ├── router/       # Named routes + page transitions
    │   │   ├── store/        # Shared in-memory AppStore
    │   │   ├── theme/        # Colors, typography, spacing, ThemeData
    │   │   └── widgets/      # Shared UI (logo, buttons, feedback)
    │   └── features/
    │       ├── onboarding/
    │       │   └── presentation/
    │       │       ├── pages/    # Welcome, role selection
    │       │       └── widgets/  # Onboarding-specific components
    │       ├── customer/
    │       │   ├── domain/       # Customer-facing Deal model
    │       │   └── presentation/ # Home, Explore, Product, Basket, Payment...
    │       └── business/
    │           ├── data/         # Backend business client + AI predictions
    │           ├── domain/       # Shared offer + order models, draft, prediction
    │           └── presentation/ # Dashboard, insights, orders, offer form
    └── test/                 # Widget tests
```

The `core/` layer holds anything reused across features; each feature owns its
own `presentation` layer and can later grow `domain/` and `data/` siblings
without disturbing the rest of the app.

## Shared in-memory store

The demo ships one hardcoded customer (**Noa Martins**) and one hardcoded
business (**Fresh Bakery**). `AppStore` in `lib/core/store/` is the single
source of truth for offers, orders and the customer basket, and is created once
above `MaterialApp` so it survives logout and role switching.

- Without a session, the business and customer areas run entirely on seed data,
  so the demo works offline.
- Signing in with a business account loads the profile, dashboard, locations,
  offers and orders from the backend. Business pages then read and write the
  real API; the customer demo catalogue is untouched.
- Signing in with a customer account loads nearby deals
  (`GET /offers/nearby`), order history (`GET /orders`) and rescue impact
  (`GET /users/me/impact`). Checkout pays through `POST /orders` with an
  `Idempotency-Key` reused across retries, and active orders can be canceled
  (refunded) before their pickup window opens. Discovery is centred on
  Bucharest, where the development seed lives; override it with
  `--dart-define=DISCOVERY_LAT=… --dart-define=DISCOVERY_LNG=…`.
- Access tokens last 15 minutes. On a 401 the app renews the session once with
  the refresh token and retries; logging out revokes the refresh token.
- Demo offer changes (create, edit, pause, delete) are reflected instantly in
  the business dashboard and in the customer’s deal feed.
- A demo customer order decrements the offer’s remaining stock and appears in
  both the customer’s Orders tab and the business Orders tab.
- Validating a pickup moves the order to Completed; through the API it calls
  `POST /businesses/me/orders/{id}/validate-pickup`.
- Logging out clears the backend session and returns to the welcome screen.

## Screens

1. **Welcome** — full-bleed food photography, brand lockup, value proposition,
   and the “Let’s get started” call to action, which opens account creation.
   “Explore the demo” opens role selection for a no-sign-in tour.
2. **Create account / Log in** — role-aware sign-up against the backend, with
   business name fields for partners and an automatic login after registration.
3. **Role selection** — choose between the client (“I’m hungry”) and business
   paths for the demo. Reached from “Explore the demo”.
4. **Business dashboard** — revenue snapshot, performance stats, and the
   published offers list with view, edit, pause and delete actions. With a
   business session everything is loaded from the API; otherwise the seed data
   is shown. Entering it from “I’m a business” makes the business tab shell the
   app root, so the footer navigation stays fixed across Dashboard, AI Insights,
   Orders and Profile.
5. **AI Insights** — the assistant’s greeting, predicted surplus, potential
   loss and savings, plus item-level predictions with discount
   recommendations and a create-offer shortcut. Uses the local demo predictor.
6. **Create offer** — a form for product details, pricing and pickup windows
   with a live savings breakdown. Publishes through the API when signed in,
   requires a complete pickup address, and opens empty from the dashboard or
   prefilled from an AI prediction.
7. **Orders** — active and archived tabs. Active orders show their pickup
   window, code, price and a validation action; validating a code confirms the
   pickup and moves the order to the archive. Customer orders placed in the
   other role show up here immediately.
8. **Business profile** — account identity, live offer/order stats, and
   settings shortcuts for business details, pickup locations, account and
   security, with logout. Backend-backed editors cover the public business
   profile (name, contact details, VAT, description, logo and cover URLs),
   the full pickup-location list (add, edit, promote primary, delete), and the
   owner’s personal account, password and session sign-out.
9. **Customer home** — greeting, search, promo banner, categories and the
   closest / almost-gone deals, generated from the demo offers.
   Entered from "I'm hungry"; the footer (Home, Explore, Orders, Profile)
   stays fixed and a floating basket appears once something is added.
10. **Explore** — radius, category, discount, sort and quick filters over the
    nearby deals.
11. **Product → Basket → Payment → Success** — deal detail with pickup info,
    quantity stepper and savings summary, a (mock) card checkout, and the
    pickup ticket with code. Paying creates the order for both roles.
12. **Notifications, Orders and Profile** — alerts that deep-link to deals,
    active/completed orders with pickup code, and the impact card with account
    menu and logout.

## Running

```bash
cd frontend
flutter pub get
flutter run
```

Requires Flutter 3.44+ (Dart 3.12+).

The app expects the backend at `http://localhost:8080` (Android emulators use
`http://10.0.2.2:8080`). Override it with
`--dart-define=API_BASE_URL=https://your-api.example`. Without a backend the
demo flows still work from seed data; signing in with a business account loads
that business from the API.

To run the Flutter web build against the local backend, serve it on port 3000:

```bash
flutter run -d chrome --web-port 3000 \
  --dart-define=API_BASE_URL=http://localhost:8080
```

The `dev` profile allows `http://localhost:3000` and `http://127.0.0.1:3000`
by default; set `CORS_ORIGINS` (comma-separated) to allow other origins in
Docker or deployed environments. Native builds are not affected by CORS.

## Quality checks

```bash
cd frontend
flutter analyze
flutter test
```

`test/live/` holds integration tests that drive the real store against a
running backend with the development seed (`docker compose up -d db backend`).
They are skipped unless enabled:

```bash
LIVE_API=1 flutter test test/live --dart-define=API_BASE_URL=http://localhost:8080
```

`API_BASE_URL` is required because `flutter test` reports Android as the
platform, so the app would otherwise call the emulator host `10.0.2.2`. The
suite logs in three times per run; the backend allows 20 logins per account
every 15 minutes.

## Continuous integration

Use the [release checklist and versioning policy](backend/docs/release.md)
when preparing a WasteLess release.

`.github/workflows/frontend.yml` runs on every push and pull request that
touches `frontend/`: it verifies `dart format`, runs `flutter analyze` with
warnings and infos treated as errors, executes the test suite with coverage,
and builds the release web bundle. Reports and the bundle are kept as build
artifacts.
