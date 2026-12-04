# Performance checks

Run `./mvnw verify` with Docker available. SearchIndexesIT collects geo and
trigram plans at 10,000 rows. OrderIndexesIT loads 100,000 synthetic orders into
a disposable PostGIS container, runs ANALYZE, and checks both active-order list
plans and their composite indexes. It prints p50/p95 for 50 warm JDBC reads
per list and enforces a 200 ms p95. See the backend Failsafe report for the
measured values and plans.

## Integrated API baseline

A temporary checkout combined the platform branch and the auth, catalog and
order implementations. The Windows benchmark ran the API and PostgreSQL
16.16/PostGIS 3.7 on the same host over loopback, with the dev profile and mock
payment gateway. The database had 50,002 users, 10,006 offers and 100,009
orders at the start of the run. The two k6 workloads ran concurrently for
60 seconds.

| Workload | Target | p50 | p95 |
| --- | --- | --- | --- |
| Nearby discovery with bakery filter | 50 requests/s | 2.52 ms | 3.78 ms |
| Place and cancel | 5 cycles/s, 10 requests/s | 5.85 ms | 10.08 ms |

All 3,603 response checks passed and no iterations were dropped. This is a
local baseline with a mock payments provider. Repeat on the team's integrated
release deployment to establish the nightly CI baseline.

## Repeat the baseline

1. Start the integrated backend under the dev profile on a disposable PostGIS
   database with demo data and `PAYMENT_MODE=mock`.
2. Run `psql "$SCRATCH_DATABASE" -f backend/scripts/performance/seed.sql` once
   to load the scale fixtures. The script expects the four-digit pickup-code
   migration from the order implementation.
3. Run `python backend/scripts/integration_smoke.py`. It defaults to a backend
   on loopback port 18080. Set SMOKE_PORT for a different local port. It
   exercises both customer and merchant flows and prints the workload offer ID.
4. Sign in as the seeded client. Provide that access token as CLIENT_TOKEN,
   the printed OFFER_ID, a fresh RUN_ID and the local BASE_URL in the k6
   process environment. Run `k6 run backend/scripts/performance/smoke.js`.
