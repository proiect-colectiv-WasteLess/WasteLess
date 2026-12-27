# Training, promotion and rollback

Run commands from ai/. Install uv 0.13.9 and Python 3.12.16. The project lock pins the dependencies for training and inference. The Makefile exposes lint, test, synthetic training and serve. To install the pre-commit hook from the repository root, run uv run --project ai --locked pre-commit install -c ai/.pre-commit-config.yaml.

```sh
uv sync --locked --python 3.12.16
make lint test train
```

For a real run, set DB_URL_READONLY to the provisioned ml_reader connection and run:

```sh
uv run --locked python -m wasteless_ml.dataset --database --synthetic 0
uv run --locked python -m wasteless_ml.train --version 0.2.0 --snapshot var/datasets/HASH.parquet --compare-promoted
uv run --locked python -m wasteless_ml.report var/candidates/0.2.0 var/datasets/HASH.parquet
```

Skip --compare-promoted for the first candidate. The dataset command reads only `ml.v_offer_publication_outcomes` in a read-only transaction. This view joins frozen publication inputs with the pickup-end labels from `ml.v_offer_outcomes`. Publication snapshots start when migration V9 runs. Existing offers contribute once a first publication is captured, and changes to either pickup time or total stock exclude the offer from this dataset. Provision the connection as described in the [database guide](../../backend/docs/database.md). The dataset builds a hash-named Parquet and JSON dataset card. Store both files under the same hash in private artifact storage for reproduction. S3 or MinIO can receive these snapshots with --upload-uri s3://bucket/prefix.

The synthetic generator covers seeded variation in discount, category, stock, pickup duration, weekday/hour and business size. Labels follow stock at end of pickup, and source is preserved. Use synthetic results for development and cold-start smoke checks.

## Review and promote

WAS-80 adopts the following promotion policy for WasteLess. Evaluate the candidate, M5 heuristic and currently promoted model on the same chronological test split.

| Check | Requirement |
| --- | --- |
| Leftover units | MAE ≤ 2 units |
| Unsold classification | ROC AUC ≥ 0.70, with both classes present |
| Calibration | Expected calibration error (ECE) ≤ 0.05 |
| Slices | MAE ≤ 4 units for each category, pickup hour, business size and price band with at least 30 test offers |
| M5 heuristic | Candidate MAE must be lower and candidate ROC AUC higher than M5 on test. On validation, M5 MAE must beat both predicting zero and predicting all available stock. |
| Currently promoted model | Candidate MAE may not increase and ROC AUC may not decrease. Ties are allowed. |
| Production test coverage | At least 100 completed real offers and zero synthetic offers in the test split |

Use the version's `evaluation.md` to review per-slice results, the calibration curve and all metric regressions, including RMSE, PR-AUC and Brier. The report command regenerates the evaluation from the same snapshot and candidate artifact. It uses the original comparison model even if the registry's current version has changed.

- Use `promote --production` for the registry serving production and keep synthetic development promotions in a separate registry. The registry recalculates the promotion checks from the report metrics and checks the comparison version before it updates the active model.
- Set MODEL_DIR for the local registry or ARTIFACT_URI=s3://bucket/prefix for S3/MinIO. S3_ENDPOINT_URL can point to MinIO. Supply credentials through the runtime's standard AWS identity chain. Only load joblib bundles from the trusted model registry.

```sh
uv run --locked python -m wasteless_ml.registry promote var/candidates/0.2.0 --production
uv run --locked python -m wasteless_ml.serve
uv run --locked python -m wasteless_ml.registry rollback
```

Each semantic version is immutable once registered. Promotion updates the registry pointer after verifying the evaluation and artifact. Rollback swaps it with the previous version. Restart the service to load the chosen artifact without rebuilding the image. If MODEL_VERSION is set, update it before restarting. Check /health and /model-info after restart.

The Java fallback uses fallback.json directly. Look up an exact (category, UTC pickup hour) pair in groups, or use default. Multiply current stock by leftoverShare and use unsold as the probability. Apply the same clipping, zero-stock rule and riskThresholds. The backend sets degraded=true when it falls back and owns counting complete network failures. The service exports only the in-process fallback-needed count and never logs offer identifiers in plaintext.

## Container and load smoke

```sh
docker build -t wasteless-ai:git-SHA .
docker run --rm -p 8000:8000 -v "$PWD/var/registry:/models:ro" wasteless-ai:git-SHA
k6 run tests/load.js
```

The CI image is tagged git-<full commit SHA>. Image size budget is 600 MiB. Model version is independent of the image tag. The container runs as UID 10001 and only needs the artifact mount or registry access. AI_WORKERS defaults to 4 independent CPU inference workers (one scoring thread each). The launcher pins the same validated version for every worker and combines Prometheus counters and histograms in /metrics. Set AI_WORKERS=1 for a small development machine. For reduced logging set LOG_LEVEL=WARNING. See [load-report.md](load-report.md) for the recorded run.

## Drift and retraining

Use the daily drift workflow after WAS-90 provides DB_URL_READONLY and the registry is configured. It scores the 14 most recent days of completed offers with the promoted model, writes aggregate reports under var/drift/<version>, and fails the check when alerts fire. GitHub Actions runs scheduled workflows from the default branch. Set AI_DRIFT_ENABLED=true, ARTIFACT_URI, AWS_DEFAULT_REGION and optional S3_ENDPOINT_URL as repository variables. Set DB_URL_READONLY as a secret and configure a runner role or the AI_AWS_ACCESS_KEY_ID and AI_AWS_SECRET_ACCESS_KEY secrets. A failed workflow can notify its owners through GitHub Actions. For downstream fallback cases that the inference service cannot observe, alert on WAS-87's backend metrics.

Drift thresholds are total variation distance ≥ 0.20, null-rate increase ≥ 10 percentage points, under 100 observations per window, or a leftover label outside [0, available stock]. Output distribution is based on recent offers replayed through the current model. Review drift, feature integrity and matured forecast quality before retraining. Re-evaluate after collecting at least 1,000 additional real outcomes, after a confirmed drift alert, or when observed MAE exceeds 2 on a representative recent sample. Promote only after the gate checks pass.


For matched live quality, export the service's structured JSON stdout events
from Platform's private logging storage as JSON Lines. Set `AI_FORECAST_LOG_URI`
to the private S3 object for the scheduled workflow and grant the runner read access.
For a local run, pass `--forecast-log forecasts.jsonl` to the drift command. The report matches
hashed offer IDs against completed real outcomes, filters the pinned model
version, ignores post-expiry forecasts and retains the latest forecast per
offer. The report contains aggregate metrics and match counts. A configured
export with fewer than 100 matched offers triggers a coverage alert. Refresh
the export before the daily workflow runs and include the full maturity window.
