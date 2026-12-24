# shellcheck shell=bash
# shellcheck disable=SC2034 # read by ReleaseKit's cores, sourced after this
# Trellis's names for ReleaseKit's cores (vendor/ReleaseKit/scripts), with its
# signing settings. Sourced by bin/package, bin/release and
# bin/signing-identity; each defines its own hooks. The names the installer
# shares, the pin among them, are install.app.sh's, where the cores read them.

# The CLI is signed as com.kellyredding.trellis and Trellis.app as
# com.kellyredding.Trellis, which its Accessibility permission hangs on.
RK_BINARY_ID_PREFIX="com.kellyredding"
# Runs on macOS 15, but builds only on 26, the machine that builds a release.
RK_BUILD_MIN_MACOS=26
# What trellis update's help says an update replaces.
RK_UPDATE_INSTALLS=$'Updates ~/.trellis/bin and ~/Applications/Trellis.app, never your config. A\nrunning Trellis is left running, and the install says to restart it.'

# shellcheck source-path=SCRIPTDIR source=signing-env.sh
. "$(dirname "${BASH_SOURCE[0]}")/signing-env.sh"
