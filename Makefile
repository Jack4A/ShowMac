SHELL := /bin/bash
APP ?= $(CURDIR)/build/showmac.app
PERF_OUT ?= $(CURDIR)/performance-results/$(shell TZ=Asia/Shanghai date +%Y%m%d-%H%M%S)

.PHONY: build check release-prepare release-sign release-verify release perf-smoke perf-standard perf-soak

build:
	bash scripts/build.sh "$(APP)"

check:
	bash scripts/check.sh

release-prepare:
	python3 scripts/release_local.py prepare

release-sign:
	python3 scripts/release_local.py sign

release-verify:
	python3 scripts/release_local.py verify

release: release-sign
	python3 scripts/publish_signed.py --publish

perf-smoke:
	python3 scripts/perf_suite.py --profile smoke --out "$(PERF_OUT)-smoke"

perf-standard:
	python3 scripts/perf_suite.py --profile standard --out "$(PERF_OUT)-standard"

perf-soak:
	python3 scripts/perf_suite.py --profile soak --out "$(PERF_OUT)-soak"
