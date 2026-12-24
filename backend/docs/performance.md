# Platform performance baseline (WAS-61, WAS-70, WAS-72, WAS-120, WAS-125)

The 2026-12-18 run used an isolated PostGIS 16.4 database, Java 21,
Windows 11/Docker Desktop and local stub payments. The seed generated 50,000
users, 10,000 offers and 100,000 orders in addition to the dev seed.
No production data or credentials were used. All times are milliseconds.

## Query plans

| Query | Before (V7) | After (V8 + location CTE) |
| --- | ---: | ---: |
| Nearby discovery, 10k offers | 113.704 | 47.476 |
| Customer history (all statuses) | 0.567 | 0.965 |
| Business history (all statuses) | 0.310 | 0.161 |
| Business dashboard aggregate | 25.264 | 27.347 |

EXPLAIN (ANALYZE, BUFFERS) showed 10,001 location index lookups before,
versus one GiST ix_location_geo scan after materializing nearby locations
and computing distance once per location. Customer history used
ix_orders_customer_created after migration; business history used
ix_orders_business_created with the requested sort. The all-rows demo
business aggregate still uses a parallel sequential scan; most rows
belong to it, so forcing an index would not help. Retained existing V5
status-specific and integrity indexes; no index was dropped without evidence.
The partial live location/category/end index supports selective locations
and the failed-refund index makes the alert query selective.
Single query times are not p95 and do not establish write throughput.

## k6 mixed workload

50 discovery requests/s and 10 place+cancel flows/s for 60 seconds.

| Measurement | Cold initial run | Warm repeated run | Target |
| --- | ---: | ---: | ---: |
| Discovery p50 | 55.51 | 26.60 | — |
| Discovery p95 | 1178.64 | **38.17** | <300 |
| Discovery p99 | 1694.22 | 67.37 | — |
| Order/cancel p50 | 204.77 | 24.87 | — |
| Order/cancel p95 | 2137.91 | **375.78** | <500 |
| Order/cancel p99 | 2670.74 | 760.24 | — |
| HTTP error rate | 0% | 0% | <1% |
| Dropped iterations | 78 | 0 | 0 |

Warm run: 3,602 scenario iterations, 4,203 successful response checks,
0 failed. All configured k6 thresholds passed. Initial cold run failed the
latency/arrival gates; this is retained as a separate observation. Future
nightly runs explicitly warm the HTTP stack, DB and JVM before the measured
scenarios. Do not ignore a cold-start issue when sizing readiness and startup
grace periods. Local payments are deterministic; a real provider needs a new baseline.

## Reproduce

Use a fresh dedicated PostGIS database named wasteless_perf (the seed script
rejects other databases), run the backend in dev against it, wait for
Flyway and demo data, then run:

```sh
psql --dbname=wasteless_perf -f backend/scripts/performance_seed.sql
psql --dbname=wasteless_perf -f backend/scripts/explain_performance.sql
ALLOW_SYNTHETIC_LOAD=yes BASE_URL=http://127.0.0.1:18080 k6 run backend/scripts/load.js
```

The scripted requests create and cancel orders; use only the disposable
performance environment. The nightly GitHub Actions workflow provisions
its own PostGIS and backend, records aggregate results, and fails on
threshold regressions. The first remote scheduled run is pending.
The initial Hikari pool default of 10 was sufficient after warm-up; monitor
pending connections before increasing it. Repeat with production-like
location distribution, data skew, CPU limits and a real payment sandbox.
