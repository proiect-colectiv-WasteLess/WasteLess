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
