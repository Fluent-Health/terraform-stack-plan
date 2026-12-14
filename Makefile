.PHONY: demo test

test:
	cd rust && cargo test --workspace --locked

demo:
	cd rust && cargo run -p tfstackplan -- serve --demo --addr :8080
