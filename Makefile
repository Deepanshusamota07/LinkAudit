.PHONY: build test
build:
	bash linkaudit.sh --build

test: build
	bash -n linkaudit.sh
	bash -n tests/run.sh
	bash tests/run.sh
