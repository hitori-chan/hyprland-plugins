# `make` builds both plugins, `make test` runs both plugins' unit tests,
# `make gate` runs awesome's nested gate (ARGS passes through), `make
# click-check` click's nested check.

all:
	$(MAKE) -C awesome
	$(MAKE) -C click

test:
	$(MAKE) -C awesome test
	$(MAKE) -C click test

gate:
	$(MAKE) -C awesome gate ARGS='$(ARGS)'

click-check:
	$(MAKE) -C click
	bash click/check.sh

clean:
	$(MAKE) -C awesome clean
	$(MAKE) -C click clean

.PHONY: all test gate click-check clean
