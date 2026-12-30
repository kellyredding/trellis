.PHONY: all audit hooks check build dev test lint format clean icon wiring-check \
        cli-build cli-check cli-dev cli-test cli-lint cli-format cli-install cli-clean \
        app-build app-smoke app-check app-release app-clean

# ReleaseKit's test marker, for every target: an install a test reaches goes
# only into a sandboxed HOME, or is refused.
export RK_SANDBOX := 1

all: cli-build

# --- Disclosure audit ---

# Refuses personal details in every file git doesn't ignore. A later commit
# can't undo a leak, so run it before committing.
audit:
	./scripts/check-disclosure.sh

# Turns on the hooks in .githooks/, which audit each commit and push. Once in
# each checkout.
hooks:
	git config core.hooksPath .githooks

# --- Crystal CLI ---

cli-build:   ; $(MAKE) -C tools/trellis build
cli-check:   ; $(MAKE) -C tools/trellis check
cli-dev:     ; $(MAKE) -C tools/trellis dev
cli-test:    ; $(MAKE) -C tools/trellis test
cli-lint:    ; $(MAKE) -C tools/trellis lint
cli-format:  ; $(MAKE) -C tools/trellis format
cli-install: ; $(MAKE) -C tools/trellis install
cli-clean:   ; $(MAKE) -C tools/trellis clean

# --- Swift app ---

app-build:   ; $(MAKE) -C TrellisApp build
app-smoke:   ; $(MAKE) -C TrellisApp smoke
app-release: ; $(MAKE) -C TrellisApp release
app-clean:   ; $(MAKE) -C TrellisApp clean
icon:        ; $(MAKE) -C TrellisApp icon

# --- ReleaseKit ---

# releasekit-check, install-test, forwarder-test and full-check, as in every app.
include vendor/ReleaseKit/releasekit.mk
RK_INSTALL_TEST_ARGS = --expect .trellis/bin/trellis --expect Applications/Trellis.app \
  --expect .trellis/installed-manifest.json --version-cmd .local/bin/trellis \
  --helper .trellis/bin/releasekit-update --keep .trellis/config.json
RK_FORWARDER_TEST_ARGS = --app Trellis --doctor tools/trellis/build/trellis
RK_FULL_CHECK_UNIT = check
RK_FULL_CHECK_APP = app-check
RK_FULL_CHECK_INSTALL = install-test
# Set outside, each has a gate check less than it says: the CLI's build folder,
# one slice of its specs, what the app's build is given.
RK_GATE_VARIABLES = BUILDDIR SPEC_SPLIT RK_CLEAN_KEEP

# bin/package and bin/release source this copy's cores, load no key or approval
# source of Trellis's own, and take only words that name Trellis.
wiring-check:
	env -u RK_KEY_SOURCE_PATH -u RK_APPROVAL_SOURCE_PATH vendor/ReleaseKit/scripts/wiring-check --sandbox \
	    --key-source none --approval-source none --names "Trellis, trellis" --other-apps "" \
	    --approves "release Trellis" --refuses "release it now"

# --- Aggregates ---

build: cli-build app-build
clean: cli-clean app-clean
dev:    cli-dev
test:   cli-test
lint:   cli-lint
format: cli-format

# `check` is the audit, then the CLI's gate with the release scripts' own
# checks, and `app-check` the app's; a change touching both sides needs both.
# Each records a pass on a clean tree, which a release of that tree then trusts.
#
# forwarder-test runs the dev binary cli-test builds beside the specs, so it is
# a recipe line after them and never a prerequisite, which make -j would start
# beside that build.
check: audit
	@vendor/ReleaseKit/bin/side-by-side cli-lint cli-test releasekit-check wiring-check
	@$(MAKE) --no-print-directory forwarder-test
	@$(RK_GATE_PASSED) cli-check releasekit-check wiring-check forwarder-test

app-check:
	$(MAKE) -C TrellisApp check
	@$(RK_GATE_PASSED)
