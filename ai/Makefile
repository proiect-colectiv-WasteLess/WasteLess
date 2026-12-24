lint:
	uv run --locked ruff check wasteless_ml tests
	uv run --locked black --check wasteless_ml tests

test:
	uv run --locked pytest

train:
	snapshot=$$(uv run --locked python -m wasteless_ml.dataset) && \
		uv run --locked python -m wasteless_ml.train --version 0.1.0 --snapshot "$$snapshot"

serve:
	uv run --locked python -m wasteless_ml.serve
