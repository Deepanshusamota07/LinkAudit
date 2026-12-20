CFLAGS ?= -O2 -Wall -Wextra -Wpedantic
build/engine: src/engine.c
	mkdir -p build
	$(CC) $(CPPFLAGS) $(CFLAGS) -std=c11 $< $(LDFLAGS) -o $@

.PHONY: test
test: build/engine
	@for file in bin/* lib/*.sh tests/*.sh; do bash -n "$$file" || exit 1; done
	@bash tests/run.sh
