.PHONY: run test lint fmt check-layers

run:
	cargo run

test:
	cargo test

lint:
	cargo fmt --check
	./scripts/check-layers.sh
	cargo clippy --all-targets -- -D warnings

fmt:
	cargo fmt

check-layers:
	./scripts/check-layers.sh
	./scripts/test-check-layers.sh
