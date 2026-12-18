"""Container entry point for independent inference workers."""

import os
from tempfile import TemporaryDirectory


def main():
    import uvicorn

    from .registry import load

    workers = int(os.getenv("AI_WORKERS", "4"))
    if workers < 1:
        raise ValueError("AI_WORKERS must be positive")
    options = dict(
        host="0.0.0.0", port=int(os.getenv("PORT", "8000")), access_log=False
    )
    if workers == 1:
        uvicorn.run("wasteless_ml.serve:app", **options)
    else:
        # Validate before launching the supervisor so a missing artifact fails fast.
        _, metadata = load()
        os.environ["MODEL_VERSION"] = metadata["version"]
        with TemporaryDirectory(prefix="wasteless-metrics-") as directory:
            os.environ["PROMETHEUS_MULTIPROC_DIR"] = directory
            uvicorn.run("wasteless_ml.serve:app", workers=workers, **options)


if __name__ == "__main__":
    main()
