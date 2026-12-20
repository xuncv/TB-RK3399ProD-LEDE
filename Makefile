.DEFAULT_GOAL := help
.PHONY: help check sources prepare build test-upgrade

help:
	@echo 'check | sources | prepare | build | test-upgrade (see docs/BUILD.md)'

check:
	python3 -B scripts/check.py

sources:
	bash scripts/fetch.sh list

prepare: check
	bash prepare.sh

build:
	bash build.sh

test-upgrade:
	python3 -B upgrade/test.py verified-lean-sysupgrade
