# WasteLess backend foundation

Catalog/business/media implementation and remaining teammate dependencies: [catalog delivery](docs/catalog.md). Image storage and S3 configuration: [media](docs/media.md).

Java 21 LTS, Spring Boot 4.1.2, PostgreSQL 16 + PostGIS 3.4. Maven Wrapper is retained. Feature packages: auth, user, business, offer, order, payment, media; expose feature contracts through api and keep domain/infrastructure internal. common never depends on features (ArchUnit).

## Local start

At repository root, copy `.env.example` to `.env` and replace local credentials/JWT secret. Run `docker compose up -d --build`. Check `docker compose ps`, `docker compose logs -f backend` and http://localhost:8080/actuator/health/readiness. Database is healthy before backend starts; Flyway applies automatically. Only loopback ports are published. Run `docker compose down` to stop; `docker compose down -v` permanently resets local data.

To run on the host instead: `docker compose up -d db`, set DB_URL/DB_USER/DB_PASSWORD in the process environment, then from backend run `./mvnw spring-boot:run` (Windows: `.\mvnw.cmd spring-boot:run`). Maven does not automatically load root .env; Compose does. Default profile dev uses local database defaults. Startup automatically applies migrations; JPA validates mappings and never creates schema.

Profiles dev/test/prod: dev enables Swagger at /swagger-ui.html and /v3/api-docs; test is for isolated containers; prod requires explicit DB_URL, DB_USER, DB_PASSWORD, JWT_SECRET and disables docs. Set SPRING_PROFILES_ACTIVE=prod explicitly on deployment. CORS_ORIGINS is a comma-separated exact allowlist. STORAGE_PATH and PAYMENT_MODE are configuration hooks for feature owners. UTC Clock and JPA auditing are shared beans. ISO Instant values use the Boot Jackson defaults; money is BigDecimal.

## Verification

`./mvnw verify` runs formatting, unit/architecture tests and real PostGIS integration tests. By default tests start PostGIS with Testcontainers/Docker; alternatively set TEST_DB_URL, TEST_DB_USERNAME and TEST_DB_PASSWORD to an isolated real PostgreSQL database with PostGIS installed. Tests write fixtures and create/drop temporary migration schemas; never point them at production data. Failures are not silently skipped. `./mvnw verify -DskipITs` runs the reduced subset. `./mvnw spotless:apply` formats Java. CI runs full verification and builds an image on PRs; pushes a SHA-tagged GHCR image on main using GITHUB_TOKEN. Configure repository required check `Backend / verify` and package write access before first publish. No production deployment is performed by this workflow.

See [database contract](docs/database.md), [API contract](docs/api-contract.md), [catalog integration](docs/catalog.md) and [orders/payment integration](docs/orders.md). This branch combines the existing platform, account/security and catalog/media/predictions with WAS-42–WAS-55 orders and their real JWT integration tests. Deployment, model promotion, production credentials and team signoffs remain external handoffs. See [test support](docs/testing.md) and [development demo data](docs/demo-data.md). No Jira status is changed by these commits.
## Accounts and authentication

See [the account API and integration handoff](docs/auth-accounts.md) for WAS-15 through WAS-27, request examples, security behavior, SMTP configuration and teammate integration points.

## Orders integration

Existing local Compose settings continue to work: PAYMENT_MODE=stub selects the deterministic mock outside prod; PAYMENT_MODE=mock selects it explicitly. No real payment provider or bank connection is included. The order service uses the actual catalog OfferReservationPort in the same PostgreSQL transaction, with JWT identity from the existing security module. No frontend or root Compose change is required.

Flyway V6 changes pickup codes to four digits, including leading zeroes, and ensures active codes are unique within each business. Existing six-digit codes become their last four digits; consumers must refresh order details. Active suffix collisions abort migration and need resolution before rollout. V1–V5 remain unchanged.

CLIENT: POST/GET `/api/v1/orders`, GET `/api/v1/orders/{reference}`, POST `/api/v1/orders/{reference}/cancel`, GET `/api/v1/users/me/impact`. BUSINESS: GET `/api/v1/businesses/me/orders`, POST `/api/v1/businesses/me/orders/{reference}/validate`, GET `/api/v1/businesses/me/dashboard`. Create/cancel require an `Idempotency-Key`. Order JSON `id` is the WL reference; offer IDs remain UUIDs. Full examples and behavior are in [orders](docs/orders.md).

## Platform handover

[Operations and backups](docs/operations.md), [release checklist](docs/release.md), [security review](docs/security-review.md), [frontend integration](docs/frontend-integration.md), and [performance smoke](docs/performance.md).
