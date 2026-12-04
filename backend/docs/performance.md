# Performance checks

Run `./mvnw verify` with Docker available. SearchIndexesIT collects geo and
trigram plans at 10,000 rows. OrderIndexesIT loads 100,000 synthetic orders into
a disposable PostGIS container, runs ANALYZE, and checks both active-order list
plans and their composite indexes. It prints p50/p95 for 50 warm JDBC reads
per list and enforces a 200 ms p95. See the backend Failsafe report for the
measured values and plans.

The database checks measure the representative queries in isolation. Record
HTTP discovery at 50 requests/s and placement/cancellation at 10 requests/s
once all corresponding endpoints run in one deployment. These checks also
need the agreed pool settings, the 50,000-user load fixture, and both test
account and payment stub configuration.

The HTTP workload is in scripts/performance/smoke.js. It runs discovery at
50 requests per second and five order-and-cancel cycles per second. Set the
client token, stock fixture offer ID and a fresh unique run ID in the process
environment. Run k6 against a disposable deployment with the stub payment
provider. The script enforces the p95 and error-rate thresholds. A measured
baseline and nightly run still need the integrated backend and scale fixtures.
