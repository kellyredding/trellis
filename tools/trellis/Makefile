.PHONY: build install clean test lint format check dev

# A cache per checkout, so two spec runs at once can't swap spec programs.
export CRYSTAL_CACHE_DIR ?= $(CURDIR)/build/crystal-cache

TRELLIS_ROOT ?= $(HOME)/.trellis
BINDIR       ?= $(TRELLIS_ROOT)/bin
LINKDIR      ?= $(HOME)/.local/bin
BUILDDIR     ?= build

SPEC_PROCESSES ?= 4

# ReleaseKit's test marker, as in the root Makefile, for a make run here.
export RK_SANDBOX = 1

# The linker takes the binary's minimum macOS from this. Unset, it is the
# building Mac's own version, and older Macs refuse to start the CLI.
# bin/package sets it from RK_MIN_MACOS, and that wins.
export MACOSX_DEPLOYMENT_TARGET ?= 15.0

# The specs as several processes side by side, through ReleaseKit's runner. The
# integration specs run the built binary as a subprocess, so `dev` is built
# beside the specs' own build. One file alone: `make dev`, then
# `crystal spec spec/integration/live_spec.cr`, with a CRYSTAL_CACHE_DIR of its
# own if another run may be going, since `crystal spec` builds into the cache.
test:
	../../vendor/ReleaseKit/bin/spec-split --processes $(SPEC_PROCESSES) --beside dev --tmpdir /tmp

lint:
	crystal tool format --check src spec

format:
	crystal tool format src spec

check: lint test

dev:
	@mkdir -p $(BUILDDIR)
	crystal build -o $(BUILDDIR)/trellis src/trellis.cr

# Universal: Apple Silicon natively, then Intel cross-compiled. Crystal only
# compiles the Intel object and prints the link command, so it is run with
# `-arch x86_64` added; Crystal's bundled static libraries hold both.
build:
	@mkdir -p $(BUILDDIR)
	crystal build --release --no-debug -o $(BUILDDIR)/trellis-arm64 src/trellis.cr
	crystal build --release --no-debug --cross-compile --target x86_64-apple-macosx$(MACOSX_DEPLOYMENT_TARGET) \
	  -o $(BUILDDIR)/trellis-x86_64 src/trellis.cr > $(BUILDDIR)/link-x86_64.sh
	sh -c "$$(sed 's/^cc /cc -arch x86_64 /' $(BUILDDIR)/link-x86_64.sh)"
	lipo -create -output $(BUILDDIR)/trellis $(BUILDDIR)/trellis-arm64 $(BUILDDIR)/trellis-x86_64

# ReleaseKit's guard comes first, refusing an agent an install over the live
# one, with check and build as recipe lines after it, never prerequisites,
# which make -j would start beside it. Two compilations on purpose: `check`
# runs the specs against the dev binary, `build` produces the optimized one.
install:
	@../../vendor/ReleaseKit/scripts/install-guard --live '~/.trellis' trellis "$(BINDIR)" "$(LINKDIR)"
	$(MAKE) check
	$(MAKE) build
	install -d "$(BINDIR)" "$(LINKDIR)"
	install -m 755 $(BUILDDIR)/trellis "$(BINDIR)/.trellis.new"
	mv -f "$(BINDIR)/.trellis.new" "$(BINDIR)/trellis"
	ln -sfn "$(BINDIR)/trellis" "$(LINKDIR)/trellis"
	@echo "installed $(BINDIR)/trellis"
	@echo "linked    $(LINKDIR)/trellis"

clean:
	rm -rf $(BUILDDIR) lib .shards
