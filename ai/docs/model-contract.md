# Unsold offer scoring contract

WasteLess adopts this as the v1 scoring contract for AI inference, Backend integration and Platform deployment. WAS-74 records the API and risk thresholds used by WAS-82, WAS-87 and WAS-88. The machine-readable contract is [openapi.json](openapi.json). Model promotion follows the separate [evaluation gates](runbook.md#review-and-promote) in WAS-80.

## Target and data cutoff

Predict the number of sellable units remaining at `pickupEnd` and the probability that this count is greater than zero. The first publication defines `scoredAt` for the canonical training snapshot, with `createdAt` as its lower bound. [Migration V9](../../backend/src/main/resources/db/migration/V9__ml_publication_snapshots.sql) captures the inputs at publication and joins them to labels once the pickup window has ended. The dataset includes mature offers with a stable pickup window and total stock allocation.

At inference, `scoredAt` is the reference time for the submitted offer snapshot. Use only inputs known by that time. All times contain an offset and calendar transformations use UTC. Optional historical aggregates use only offers ending strictly before `scoredAt`. Labels are used for training and evaluation. The request excludes customer data, titles and free-text notes.

## Endpoints

- POST /predict accepts an object with an offers array of 0–50 offers in the [request format](../tests/fixtures/offer.json). Response is an object with a predictions array in input order. Each prediction contains offerId, expectedLeftoverUnits, unsoldProbability, riskLevel, modelVersion and generatedAt (UTC).
- Expected leftovers are bounded by zero and the submitted `quantityAvailable`. Unsold probability is between zero and one. Zero stock yields zero for both. At or after pickup end, inference returns the submitted stock and a probability of zero or one. Forecasts from later snapshots require separate accuracy validation with matched live outcomes.
- GET /health returns readiness and the pinned version after a successful load. GET /model-info returns version, trainedAt, features and evaluation metrics.
- All optional inputs support null. For validation failures the service returns 422 with field locations. A request over 128 KiB receives 413. Saturation receives 503 and a timed-out request receives 504. The service budgets 500 ms and echoes a supplied 16–64 character hex or UUID request ID, or generates one. The backend should fall back on any scoring failure.
- Risk is HIGH when probability reaches 0.60 or expected leftovers reach 50% of available stock. Otherwise it is MEDIUM when either threshold reaches 0.30 or 25%. All other cases, including zero stock, are LOW.

The service only forecasts unsold products. See the [model card](model-card.md), [feature audit](features.md) and [runbook](runbook.md).
