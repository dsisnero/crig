CRYSTAL_CACHE_DIR ?= $(PWD)/temp/crystal-cache
install:
	shards install

update:
	shards update

# This checkout can live on an exFAT/network volume, where macOS writes
# AppleDouble `._*` sidecars next to every file (including `._*_spec.cr` under
# `spec/`). Crystal, ameba and `crystal tool format` hide dotfiles, so the gates
# below already skip them; this target is for the times a tool does notice, and
# for `make clean`. It never walks `lib/`, `vendor/` or `.git` — pruning those
# matters on this volume, where a full-tree `find` takes minutes.
scrub-sidecars:
	@find src spec docs plans examples benchmarks -name '._*' -type f -delete
	@find . -maxdepth 1 -name '._*' -type f -delete
	@echo "scrubbed AppleDouble sidecars"

format:
	crystal tool format --check src spec

lint:
	ameba src spec

test:
	CRYSTAL_CACHE_DIR=$(CRYSTAL_CACHE_DIR) crystal spec

# The curated ledger joins two trees that both churn (the pinned upstream and
# this repo's own files), so it rots silently unless something checks it. This
# verifies every ledger row still names an upstream symbol AND that each
# `crystal_refs` file exists. `PORT_SOURCE_DIR` overrides the pinned tree.
PORT_SOURCE_DIR ?= vendor/rig/crates/rig-core
inventory:
	PORT_VERBOSE=1 ./scripts/check_port_inventory.sh . "" $(PORT_SOURCE_DIR) rust

# Scratch: the build temp, the Crystal cache, built examples, and the probe
# harness's root-level scratch files.
clean:
	rm -rf ./temp/* .crystal-cache bin/examples
	rm -f ./.crig_probe_*.cr
	@$(MAKE) --no-print-directory scrub-sidecars

bench-parallel:
	CRYSTAL_CACHE_DIR=$(CRYSTAL_CACHE_DIR) crystal run --release -Dpreview_mt -Dexecution_context benchmarks/parallel_runtime_bench.cr

bench-mcp-dispatch:
	CRYSTAL_CACHE_DIR=$(CRYSTAL_CACHE_DIR) crystal run --release -Dpreview_mt -Dexecution_context benchmarks/mcp_dispatch_bench.cr

# Find all source files that examples might depend on
SRC_FILES := $(shell find src -name "*.cr")
EXAMPLE_SRC_FILES := $(wildcard examples/*.cr)
EXAMPLE_BINARIES := $(patsubst examples/%.cr,bin/examples/%,$(EXAMPLE_SRC_FILES))

# Helper function to check if an example needs rebuilding
define check_rebuild
	@mkdir -p bin/examples
	@if [ ! -f "bin/examples/$(1)" ] || [ "examples/$(1).cr" -nt "bin/examples/$(1)" ] || [ -n "$$(find src -name "*.cr" -newer "bin/examples/$(1)" 2>/dev/null | head -1)" ]; then \
		echo "Building $(1)..."; \
		crystal build "examples/$(1).cr" -o "bin/examples/$(1)" || exit 1; \
	else \
		echo "$(1) is up to date"; \
	fi
endef

# Individual example targets
$(foreach example,$(patsubst examples/%.cr,%,$(EXAMPLE_SRC_FILES)),\
	$(eval .PHONY: build-$(example))\
	$(eval build-$(example): ; $(call check_rebuild,$(example)))\
)

# Build all examples
build-examples:
	@for example in $(patsubst examples/%.cr,%,$(EXAMPLE_SRC_FILES)); do \
		$(MAKE) build-$$example; \
	done

.PHONY: install update scrub-sidecars format lint test inventory clean build-examples bench-parallel bench-mcp-dispatch
