.PHONY: all build test lint clean dist

SHELL := /usr/bin/env bash

all: lint test build

lint:
	shellcheck ventoy-manager.sh scripts/build.sh

test:
	bats tests/

build dist:
	./scripts/build.sh

clean:
	rm -rf dist/
