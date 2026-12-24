# trellis

The command-line half of Trellis. It is the only reader and writer of the
layout config, and the client agents use to list and place windows through
the Trellis app. `docs/contract.md` at the repository root is the contract
between the two.

## Building

```bash
make check   # lint + dev build + specs (the specs run the dev binary)
make dev     # build/trellis, unoptimized
make build   # build/trellis, release
make install # check, build, copy to ~/.trellis/bin/trellis, link onto ~/.local/bin
```

The version comes from the repository's `VERSION` file and the starter
config from `config/starter.json`, both read at compile time.

## Commands

Every command except `update` takes `--json`. On failure the message goes to
stderr, and with `--json` the failure is also printed on stdout as
`{"ok": false, "error", "code", …}`.

**Live** (need the app): `status`, `screens`, `windows`, `place`,
`screen east|west`, `chord`, `reload`. A window target is nothing (the
focused window), `--window ID`, or `--app NAME [--title REGEX]`.

**Config** (no app needed): `config path|show|validate|export|init`,
`groups`, `placements`, `actions`, `regions`, `bindings`, `bind`, `unbind`,
`resolve`, `settings`.

Every placement belongs to a group (`placements add NAME --rect … --group G`),
and a built-in action needs one (`actions set screen-east --group G`) before a
chord can be bound to it. `groups list|add|rename|remove|move` manages the
ordered list; `bindings list` prints the bindings under their groups.
`regions add|set` take margins as fractions of the visible frame
(`--margin-right 0.05`) and gaps in points (`--gap 10`, or `--gap-x` and
`--gap-y`); `regions list|show` print gaps with their unit (`10 pt`).

**Health:** `doctor`, `version`, `update`. `doctor` first runs ReleaseKit's
check of the install against the record `install.sh` leaves at
`~/.trellis/installed-manifest.json`, then its own checks of the config and
the running app. `doctor --json` prints the same checks as one JSON object,
with the same exit code, and `ok` is true exactly when that is 0:

```json
{"schema": 1, "app": "Trellis", "ok": false, "checks": [
  {"part": "install", "level": "ok", "detail": "…"},
  {"part": "app", "level": "off", "detail": "…"}]}
```

`part` is `install` for ReleaseKit's check and `app` for Trellis's own, and
`level` is `ok`, `info`, `warn` or `off`. A check that couldn't be made is
`off` and carries `"checked": false`.

Run `trellis <command> --help` for each command's options.

## Updating

`trellis update` hands every word after it to `releasekit-update`, a helper
each release installs beside `trellis` in `~/.trellis/bin`, and exits with its
status; `trellis update help` prints its options. `doctor` starts the same
way. Both go through ReleaseKit's forwarder
(`vendor/ReleaseKit/scripts/update-forward.sh`), embedded when `trellis` is
built, so a build in a checkout, with no helper beside it, says so and exits 1.
`make forwarder-test` at the repository's root holds both to it.

## Exit codes

| Code | Meaning |
|---|---|
| 0 | Success |
| 1 | Failed, including a refused config change |
| 2 | Usage error |
| 3 | The Trellis app is not running |
| 4 | Accessibility permission not granted |
| 5 | Window or screen target not found, or ambiguous |

## Config changes

The config is a JSON file. Commands that change it load it (the built-in
starter when no file exists), apply the change, validate the whole result,
and refuse an invalid one without writing anything. A valid result is
written back as JSON: two-space indent, the sections in canonical order
(`version`, `settings`, `groups`, `regions`, `placements`, `actions`,
`bindings`), every other key
in its existing order. After editing the file by hand, run
`trellis config validate`.

Writes are symlink-safe: when the config path is a symlink, the file it
points to is replaced (temp file beside it, then a rename), and the link
stays a link.

After a write the CLI asks the app to reload. If the app isn't running, it
picks the change up at launch. If it takes the request but doesn't answer,
the CLI says so rather than calling it not running; the app also reloads
when it sees the file change.

## Paths

| Path | Default | Override |
|---|---|---|
| Root | `~/.trellis` | `TRELLIS_ROOT` |
| Config | `<root>/config.json` | `TRELLIS_CONFIG` |
| Runtime dir | `<root>/runtime` | `TRELLIS_RUNTIME_DIR` |
| Socket | `<runtime>/trellis.sock` | `TRELLIS_SOCKET` |

Specs point all of these at a temporary directory and never touch
`~/.trellis`.
