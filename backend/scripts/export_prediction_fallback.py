"""Export B15's cold-start table using the AI owner's unchanged locked M5 implementation.

Run with the AI checkout's uv environment; see docs/predictions.md. No model binaries,
application/customer data or dataset snapshots are committed by this script.
"""

import argparse
import hashlib
import json
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory


def write_json(path, value):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(value, indent=2, sort_keys=True) + "\n", encoding="utf-8", newline="\n")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--ai-root", type=Path, required=True)
    args = parser.parse_args()
    ai_root = args.ai_root.resolve()
    commit = subprocess.run(
        ["git", "rev-parse", "HEAD"], cwd=ai_root, check=True,
        capture_output=True, text=True,
    ).stdout.strip()
    sys.path.insert(0, str(ai_root))
    import pandas as pd
    from wasteless_ml import baseline
    from wasteless_ml.contract import risk_level
    from wasteless_ml.dataset import build
    from wasteless_ml.features import feature_frame

    backend = Path(__file__).resolve().parents[1]
    target = backend / "src/main/resources/prediction"
    with TemporaryDirectory(prefix="wasteless-m5-") as temporary:
        snapshot = build(Path(temporary), 6000)
        rows = pd.read_parquet(snapshot)
        training = rows[rows.split.eq("train")]
        table = baseline.fit(training, feature_frame(training))
        write_json(target / "fallback-v1.json", table)
        write_json(target / "fallback-v1-provenance.json", {
            "sourceCommit": commit, "syntheticSeed": 42, "syntheticOffers": 6000,
            "trainingRows": len(training), "datasetSha256": snapshot.stem,
            "tableSha256": hashlib.sha256((target / "fallback-v1.json").read_bytes()).hexdigest(),
            "usage": "Cold-start synthetic M5 fallback; replace after real-data promotion",
        })

    cases = []
    for category, stock, ended in [
        ("bakery", 10, False), ("meals", 15, False), ("groceries", 8, False),
        ("desserts", 2, False), ("fruit-and-veg", 12, False),
        ("drinks", 10, False), ("other", 7, False), ("bakery", 0, False),
        ("bakery", 9, True), ("meals", 0, True),
    ]:
        offer = {
            "offerId": f"00000000-0000-0000-0000-{len(cases) + 1:012d}",
            "category": category, "price": 4, "originalPrice": 12,
            "quantityTotal": max(10, stock), "quantityAvailable": stock,
            "createdAt": "2026-12-04T10:00:00Z", "pickupStart": "2026-12-04T17:00:00Z",
            "pickupEnd": "2026-12-04T19:00:00Z",
            "scoredAt": "2026-12-04T20:00:00Z" if ended else "2026-12-04T12:00:00Z",
        }
        units, probabilities = baseline.predict(table, feature_frame(pd.DataFrame([offer])))
        units, probability = float(units[0]), float(probabilities[0])
        if ended:
            units, probability = stock, float(stock > 0)
        cases.append({"offer": offer, "expectedLeftoverUnits": units,
                      "unsoldProbability": probability,
                      "riskLevel": str(risk_level(units, probability, stock))})
    write_json(backend / "src/test/resources/prediction/m5-parity.json", cases)


if __name__ == "__main__":
    main()
