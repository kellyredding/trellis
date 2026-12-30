# Trellis

A macOS menu-bar app (`TrellisApp/`, Swift) and a Crystal CLI
(`tools/trellis/`) for keyboard window layout. The app owns everything that
needs the Accessibility permission or the screen; the CLI is the only reader
and writer of the config and talks to the app over a Unix socket.

`docs/contract.md` is the CLI ↔ app contract — paths, key names, the config
export shape, geometry, socket events, exit codes. A change to either side
that touches it changes the contract and both sides in the same commit.

## Branches and releases

- Work lands on `development`. Feature branches
  (`kr/trellis-<feature>NN-<task>`) come off it. Land from one with
  `kr-cli git land`: it rebases if `development` moved, runs the checks, looks
  through every commit for private details, then fast-forwards `development`
  and pushes it. Never merge or push it by hand.
- `main` is the release branch and only ever fast-forwards to
  `development`. Never commit on `main`, not even a version bump.
- **No pull requests and no review loop** in this repository. That is a
  deliberate exception to the general git workflow; do not open PRs here.
- Kelly releases with `bin/release`; any agent may run it with `--dry-run` and
  show the description. It refuses an agent's real release without Kelly's word
  naming the app, or approval of that version's notes, relayed by the project's
  lead (see `bin/release --help`). **No other agent tags or publishes.**
- The version lives only in `VERSION`. The CLI reads it at compile time and
  `bin/package` stamps it into the app; never type a version anywhere else.

## Building and checking

```bash
make check         # audit, CLI lint + build + specs, the release scripts' checks
make audit         # the audit alone
make app-check     # app: build + smoke
make install-test  # package ad hoc, then install in a throwaway home
make full-check    # check, app-check and install-test
```

- **This repository is public,** so the audit (`scripts/check-disclosure.sh`)
  refuses personal details in every file git doesn't ignore: audit, then
  commit. Private terms go in `~/.trellis/denylist.txt`, never in a file here;
  on a machine without that list, `RK_NO_PRIVATE_LIST=1 make check` goes on
  without it. The shapes it refuses, and what is fine, are in
  `scripts/check-disclosure.app.sh`.
- **Run `make hooks` once in each checkout.** The audit then reads what each
  commit stages, its message, and every commit, branch and tag a push sends.
- **`make check` does not build the app.** A change touching both sides
  needs both commands.
- `TrellisApp/project.yml` is the source of truth for the Xcode project,
  which `xcodegen` regenerates on every build and which is not tracked.
  Never run `xcodebuild` directly; never hand-edit the `.xcodeproj`.
- **`TrellisApp/TrellisApp/Models/` is Foundation-only.** The `TrellisSmoke`
  target compiles exactly that directory, which is how geometry, chord
  resolution, key parsing and the config decoding are checked without a
  window server. Anything needing AppKit, Carbon or the Accessibility API
  belongs in `Services/` or `Views/`.
- `fixtures/config.json` and `fixtures/export.json` pin the config export for
  both sides. Never edit them to make one side's check pass.

## ReleaseKit

Packaging, signing, releasing, installing, updating and the audit are
ReleaseKit's, vendored in `vendor/ReleaseKit/`, whose README is its
documentation. Trellis keeps only its names and hooks: `install.app.sh`,
`scripts/check-disclosure.app.sh`, `releasekit.conf`, `bin/lib/app.sh`,
`bin/lib/signing-env.sh`, the build in `bin/package` and the checks a release
runs in `bin/release`.

- **Never edit `vendor/ReleaseKit/`, `install.sh` or
  `scripts/check-disclosure.sh`.** Take a newer kit with its own `bin/vendor`;
  after an edit to `install.app.sh` or `scripts/check-disclosure.app.sh`, run
  `vendor/ReleaseKit/bin/assemble`. `make check` fails when any of them differs.
- **`trellis update` and the install half of `trellis doctor` are the kit's
  `releasekit-update`,** reached through its forwarder. Never copy its lines or
  add a check of the install; `doctor.cr` checks only the config and the app.
- **Every `xcodebuild` starts behind `vendor/ReleaseKit/bin/clean-env`,** or
  `make check` names the line: Xcode saves the environment it is given.
- **Every run of `bin/release` audits,** a dry run too, with
  `~/.trellis/denylist.txt`, and nothing waives it. It won't check or package
  with a variable set that `RK_GATE_VARIABLES` in the `Makefile` names.
- **`install.sh` is read from `main`** by every installed Trellis, and refuses
  a release without `releasekit-update`. So a change to it goes live when
  `main` moves, before the release that move is for.

## Signing and the Accessibility permission

macOS ties the Accessibility grant to the app's signature. **Never sign ad
hoc** for anything installed. Development installs go through the signed
package path (`trellis update --local`), not a symlink
to an Xcode build, or each rebuild can silently revoke the grant and ⌃S stops
working with no error. Releases are signed with one self-signed identity (its
certificate's common name is `Trellis Release Signing`) kept in 1Password,
whose use the maintainer approves, and `certificates/release.der` is its public
certificate, which pins every package, release and install to it. **Never
change the pin, the bundle identifier or the install path:** each costs every
installed Trellis its permission. Agents never run
`bin/signing-identity create`.

Signing reads the identity's 1Password account and item from
`TRELLIS_SIGNING_OP_ACCOUNT` and `TRELLIS_SIGNING_OP_ITEM` (`op://VAULT/ITEM`),
which a maintainer sets in their own shell profile. **Neither has a default,
and none may be added**: this public repository names no account, vault or
item. Without them `bin/package` (signing with op), `bin/release` and
`bin/signing-identity` refuse with exit 2 before doing any work.

## When something's wrong

- The app logs to `~/.trellis/runtime/logs/trellis.log`: leader registration,
  reloads, each typed chord and where it placed the window. Read it when
  diagnosing.
- A missing Accessibility grant shows as a dimmed menu-bar icon with a "!"
  badge.

## Do not

- Launch Trellis.app or move windows unless asked. Reading (`trellis
  windows`, `screens`, `status`) is always fine.
- Touch `~/.trellis` from specs or checks, but for the audit reading its
  denylist: every path has an environment override (`TRELLIS_ROOT`,
  `TRELLIS_CONFIG`, `TRELLIS_RUNTIME_DIR`, `TRELLIS_SOCKET`,
  `TRELLIS_BINARY`).
- Commit anyone's personal layouts. The repository ships only
  `config/starter.json`; personal configs live outside it.
