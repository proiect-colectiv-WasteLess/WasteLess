# Platform operations (WAS-12, WAS-14, WAS-66, WAS-91, WAS-119, WAS-123, WAS-124)

## Deployment

The private [reference Compose template](../../deploy/compose.production.example.yml) declares no host ports. The public HTTPS gateway and production activation require an approved target.

Deploy only immutable SHA-tagged backend and prediction images from GHCR after
the required checks pass. The backend image uses JRE 21 and a non-root
account. PostgreSQL 16/PostGIS 3.4 is the supported store. Supply the production
profile, validated DB_URL/DB_USER/DB_PASSWORD, JWT_SECRET, exact CORS_ORIGINS,
SMTP credentials, MAIL_FROM, S3 configuration and supported PAYMENT_MODE via
the approved deployment secret store. Use HTTPS at the reverse proxy; do not
publish PostgreSQL or Prometheus directly. The prediction service requires
read-only model registry access and an exact version matching
PREDICTION_MODEL_VERSION. The API starts even when the prediction service is
unavailable and falls back to M5. Start the database, validate Flyway, start
backend, then prediction and check /health, /model-info and an authenticated
forecast. See [AI runbook](../../ai/docs/runbook.md).

Use a separate runtime application role and a migration role allowed to create
schemas/extensions/roles. Existing local Compose uses one development owner;
production should supply a separate Flyway user when provisioned. Grant only
the application permissions it needs. Never run the app with dev seeds in prod.

Suggested initial limits for a small deployment: 2 CPU/2 GiB PostGIS,
2 CPU/1 GiB backend, 2 CPU/2 GiB prediction. For three or more tasks/replicas,
calculate Hikari maximum-pool-size per replica from database max_connections
minus administration and migration reserves. Start locally with 10 connections
and monitor active, idle, pending, timeout and query latency; scale only when
measured. Use /actuator/health/liveness and /actuator/health/readiness for
probes. Keep Swagger disabled in prod.

## Local monitoring

Create two local secret files outside Git, with a unique random 32+ character
monitor password and Grafana admin password. Set MONITOR_PASSWORD_FILE and
GRAFANA_PASSWORD_FILE to the absolute paths. Start the optional local overlay:

```sh
docker compose -f docker-compose.yml -f docker-compose.monitoring.yml --profile ai up -d
```

Prometheus is available at 127.0.0.1:9090 and Grafana at 127.0.0.1:3001.
The provisioned WasteLess dashboard is backed by Prometheus. Backend scrape uses
dedicated HTTP Basic credentials on /actuator/prometheus. Other actuator
metrics require ADMIN and health/info are public. Keep monitoring network
private. Use TLS if the scrape crosses a trust boundary. No metric label uses
customer IDs, order IDs, coordinates or secrets. Production JSON logs carry
requestId and traceId, with authenticated user UUID in scoped logs; restrict log
access and do not send bodies, passwords, bearer tokens or precise coordinates.
Retain aggregate metrics for 15 days by default, operational logs for 30 days
pending team retention approval, and access/incident audit per team policy.

## Alerts

| Alert | Threshold | First response |
| --- | --- | --- |
| BackendErrorRate | 5xx >5% for 5 min | Check traceId, recent deploy, DB connectivity; pause affected traffic if needed |
| DiscoveryLatency | p95 >300 ms for 5 min | Inspect query plan, spatial selectivity, DB pool and CPU |
| OrdersLatency | p95 >500 ms for 5 min | Inspect payment latency, stock locking and idempotency; avoid duplicate payments |
| RefundFailed | outstanding FAILED refund >0 | Investigate refunds and reconcile with payment provider; never retry with a different provider idempotency key |
| PredictionDegraded | >10% remote batches degraded for 5 min | Check model health, version, circuit and network; keep fallback available |
| BackendUnavailable | scrape down 1 min | Check readiness, container logs and database |
| DatabaseUnavailable | Hikari pool saturated with pending connections | Check pg_stat_activity, connection budget and locks |
| DiskHigh | >80% disk used for 5 min | Check WAL, backups and table/index growth; provision capacity |

The [daily AI report](../../ai/docs/runbook.md#drift-and-retraining) records
drift, parity against the heuristic and matched live quality when the private
forecast export is configured. An alert threshold breach fails the workflow and
the report remains available by model version in its artifacts.

Set `PROMETHEUS_ALERTMANAGER_TARGETS` to a Prometheus file discovery YAML file
listing the team's Alertmanager addresses, and `PROMETHEUS_NODE_EXPORTER_TARGETS`
to a separate file listing the host exporters used by the disk alert. Use
addresses reachable from the Prometheus container. The local overlay defaults
to empty target lists.

```yaml
- targets:
    - "alertmanager.monitoring.internal:9093"
```

In the deployed Alertmanager, route the WasteLess alerts to the team's approved
on-call receiver. Check the discovered Alertmanager and exporter targets in
Prometheus. Trigger a test alert in staging, then record receipt and resolution
with the on-call owner. Keep receiver credentials in Alertmanager's secret
store. Rule simulations in CI verify when alerts fire.

## Backups and restore

Schedule a nightly encrypted pg_dump custom-format backup or a managed
database snapshot. Keep 7 daily, 4 weekly and 3 monthly copies as a proposed
retention policy for team approval. Store in a separate access-controlled
backup location. Monitor completion and verify integrity. Include role/grant
definitions in the approved infrastructure repository and keep secrets
outside dumps and Git. Backup operator privileges must be scoped separately.

Example for an isolated development or scratch database:

```sh
pg_dump --format=custom --file=backup.dump --dbname=wasteless_perf
createdb wasteless_perf_restore
pg_restore --exit-on-error --no-owner --dbname=wasteless_perf_restore backup.dump
psql --dbname=wasteless_perf_restore -c "select count(*) from orders;"
```

A production restoration requires an explicit incident authorization and an
empty isolated restore target. Verify schema version/Flyway checksums, row
counts, representative read queries, constraints and application health.
Only switch traffic after validation. Never restore over a live database for
an experiment. Record backup and restore duration and recovery point.

## Migration and database health

Only Platform authors migrations. Review SQL and query plans, take a backup,
check capacity, apply Flyway once with the approved migration credentials,
validate checksums, then deploy the compatible backend. Stop rollout on error.
A transactional migration should roll back automatically; inspect
flyway_schema_history and the error before issuing a corrected migration.
Do not edit applied migrations or run flyway clean against production.
For a committed change, release a new forward-fix migration. App rollback
uses a previously compatible image; if schema compatibility is lost, use
the reviewed restore procedure. Maintain expand/contract compatibility.

Inspect active locks with pg_stat_activity and pg_locks. Provision
pg_stat_statements via shared_preload_libraries and CREATE EXTENSION during
a scheduled approved maintenance window; inspect aggregate query statistics
without storing user input. Use EXPLAIN (ANALYZE, BUFFERS) for read-only
queries on scratch data. Review pg_stat_user_tables and pg_stat_user_indexes
for dead tuples, index scans and sizes; never drop indexes merely because a
short observation reports zero. Compare pg_database_size and volume growth.

JWT secret rotation invalidates existing access tokens; prepare a compatible
multi-key verification strategy or a coordinated session reset before rotating.
Refresh secrets and service credentials through the secret store, then validate
service health and authentication. Never export credentials in release reports.


### Scratch restore and alert drill evidence (2026-12-18)

A custom-format pg_dump from the isolated wasteless_perf database completed
in 1.78 seconds. pg_restore into the new wasteless_perf_restore database
completed in 4.09 seconds. Both databases returned 50,002 users, 10,004 offers,
101,186 orders, 1,186 payments and Flyway V8 at the time of the drill. No live
data was read or restored. MigrationFailureIT used a separate PostGIS container,
upgraded from V2, then verified transactional rollback of an invalid migration.

Promtool validated all eight alert definitions and simulated the refund and
prediction-degradation alerts successfully. Local backend verification returned
401 for anonymous Prometheus, 200 for dedicated monitoring credentials, and
200 for public info. The full operational paging path awaits Platform setup.
