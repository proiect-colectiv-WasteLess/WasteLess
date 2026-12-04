# Release checklist

- Confirm the backend verification job is green, including PostGIS migrations, integration tests, container build, and the vulnerability scan. Confirm frontend and prediction checks for changes in their components.
- Verify OpenAPI and the smoke collection against the exact release candidate on a disposable seeded deployment. Record contract sign-off from the feature owners and Flutter owner.
- Have the platform owner review the schema diff. Record the previous Flyway version, pending migrations, backup location, restore time, and expand/contract compatibility.
- Confirm production uses the prod profile and the versioned migration directory. Verify no demo accounts or Swagger UI appear in a production smoke check.
- Confirm remediation of high and critical findings before release. Record evidence with the release.
- Record the Git tag, image digests, API version, Flyway versions, model version, and any frontend action in release notes. Tag the exact verified commit after approval.
- Test readiness, liveness and the previous image against the upgraded scratch schema. Document the result and the rollback decision before deploying.

## API and schema compatibility

Keep additive, backward-compatible API fields under /api/v1. Move breaking changes to /api/v2 and keep the supported v1 routes available through the Flutter migration. Record the API base URL or contract changes in the release notes.

The platform owner authors migrations in one forward-only Flyway stream. Add a new version for corrections. For incompatible changes, introduce the new structure, migrate readers/writers and data, then remove the obsolete structure in a later release. The runtime starts with Hibernate validation and Flyway limits migration discovery to the configured path.

## Deploy and roll back

Set the image by immutable digest and supply the variables required by the production Compose file through the deployment secret store. Use `docker compose -f docker-compose.prod.yml up -d --wait db backend` on the deployment host. Put a TLS proxy in front of the loopback API port. The production database and prediction service are on the Compose network.

Verify `/actuator/health/liveness`, `/actuator/health/readiness`, and the approved release smoke flows. Roll back to the previous backend image only if its compatibility with the upgraded schema was verified. Otherwise prepare a forward fix or follow the recovery decision in [the database runbook](database-operations.md).

Enable the prediction service explicitly with `--profile prediction` after staging a verified promoted model. Roll back by restoring the previous image digest and promoted registry contents together, then verify the version from `/health`. The backend Compose service depends only on the database.

### Prediction monitoring

Start the production Compose monitoring profile alongside prediction. Use the
Prometheus expression browser or the team dashboard with these queries:

| Panel | PromQL |
| --- | --- |
| p95 latency | histogram_quantile(0.95, sum by (le) (rate(wasteless_prediction_latency_seconds_bucket[5m]))) |
| 5xx per second | sum(rate(wasteless_prediction_requests_total{outcome=~"5.."}[5m])) |
| Inference failures requiring fallback | sum(rate(wasteless_prediction_fallback_requests_total[5m])) / sum(rate(wasteless_prediction_requests_total[5m])) |
| Current model | wasteless_prediction_model_info |

The fallback metric counts requests rejected by the inference process.
When the process is unreachable, use the separate scrape health alert.
Connect Prometheus to the team's approved Alertmanager and on-call route in
the deployment environment.

Review the [security evidence checklist](security-review.md) before approving
the release candidate.

### Backend monitoring

Set METRICS_ENABLED=true, inject METRICS_PASSWORD from the secret store, and
set METRICS_PASSWORD_FILE to the matching secret file readable by Prometheus.
Use a random password of at least 24 characters. Start the monitoring profile
after these settings are in place. Keep the scrape path off the public TLS
proxy. The application authenticates the scraper separately from API users.

Use HTTP p95, 5xx rate and disk alerts from the provisioned rules. Dashboard
queries can track hikaricp_connections_active, hikaricp_connections_pending
and wasteless_retention_runs_total. Authentication, discovery, order and
refund-specific alerting still needs instrumentation from the feature owners.
