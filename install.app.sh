# shellcheck shell=bash
# shellcheck disable=SC2034 # read by ReleaseKit's install-core.sh and cores
# Trellis's names and hook for ReleaseKit's installer: vendor/ReleaseKit/bin/assemble
# writes install.sh from this file and install-core.sh. ReleaseKit's cores read
# the names it shares from here too, so the packaging and the release agree.

RK_TOOL="trellis"
RK_DISPLAY_NAME="Trellis"
RK_REPO="kellyredding/trellis"
RK_ASSET="trellis-darwin.tar.gz"
RK_ROOT_DIR="$HOME/.trellis"
RK_MIN_MACOS=15
RK_ARCHS="arm64 x86_64"
RK_HELPERS="releasekit-update"
RK_LAUNCH_SERVICES=true
RK_CERTIFICATE="certificates/release.der"
RK_IDENTITY="Trellis Release Signing"
# The CLI and the app read their root from TRELLIS_ROOT, which the specs point
# at a sandbox.
RK_ROOT_VAR="TRELLIS_ROOT"

# shellcheck disable=SC2329 # ReleaseKit's hook, called by install-core.sh
rk_next_step() {
  $RK_FIRST_INSTALL || return 0
  rk_say "Trellis asks for the Accessibility permission when it first opens; grant it in System Settings › Privacy & Security."
}
