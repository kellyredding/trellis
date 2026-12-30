<h1 align="center">
  <img src="TrellisApp/TrellisApp/Assets.xcassets/AppIcon.appiconset/icon_256.png" width="128" height="128" alt=""><br>
  Trellis
</h1>

Keyboard window layout for macOS, with a CLI built for agents.

Press ⌃S and Trellis enters layout mode: a label appears on every screen, and
the next chord places the focused window — `h` for the left half, `l l` for
the right half without a gutter, `return` to fill the screen. Chords are any
sequence of keys typed within a short wait; each key restarts the wait, so
`l` and `l l` can both be bindings.

Layouts are data, not code. A placement is a rect in fractions of the
screen's visible frame, optionally inside a named region that keeps margins
clear and leaves gaps between neighbouring windows. Bindings map chords to
placements. All of it lives in one JSON file that the `trellis` CLI reads,
validates and edits, so an agent can list your windows, try a shape on one,
and add the binding you liked.

## Parts

- **Trellis.app** (`TrellisApp/`) — a menu-bar app. It holds the macOS
  Accessibility permission, owns the ⌃S leader and layout mode, and moves
  windows.
- **`trellis`** (`tools/trellis/`) — the CLI. It is the only reader and
  writer of the config, and talks to the app over a Unix socket for anything
  that touches windows.

`docs/contract.md` is everything the two must agree on.

## Install

```bash
curl -fsSL https://raw.githubusercontent.com/kellyredding/trellis/HEAD/install.sh | bash
```

macOS 15 or later, on Apple Silicon or Intel. On first launch, grant Trellis
Accessibility permission in System Settings → Privacy & Security.

Then `trellis doctor` checks the install, the config and the running app.

## Update

```bash
trellis update                   # the latest release
trellis update --version X.Y.Z   # a particular release, later than 0.2.3
trellis update --preview         # what would change, changing nothing
```

An update replaces `~/.trellis/bin` and `~/Applications/Trellis.app`, leaves
your config alone, and never restarts the app: a running Trellis keeps the old
build, and the update ends by telling you to restart it. The Accessibility
permission and launch at login carry over, because every release has the same
identifier, place and signing identity. If `trellis update` can't run, the
install command above mends it.

## Using the CLI

```bash
trellis windows                      # every window, with IDs
trellis place left-half              # the focused window
trellis place --rect 0.1,0.1,0.8,0.8 --app Safari   # try a shape unsaved
trellis placements add centred --rect 0.1,0.1,0.8,0.8 --group "Full screen"
trellis bind c centred               # ⌃S c now centres the focused window
trellis resolve "l l"                # what a chord does, and whether it waits
```

Every command except `update` takes `--json`.

## Config

`~/.trellis/config.json`, or `TRELLIS_CONFIG`. It may be a symlink — for
example into a private dotfiles repository — and edits replace the file it
points to, never the link. Without a config file Trellis uses
`config/starter.json`; `trellis config init --starter` writes it out to edit.

Press ⌃S for layout mode, then a chord. Each placement's `rect` is
`[x, y, width, height]` in fractions of the screen's visible frame (below the
menu bar, beside the Dock), so `"rect": [0, 0, 0.5, 1]` is the left half.
Bindings map a chord to a placement, or to `screen-east` / `screen-west` to
move the window to the next display. The starter binds `h` `l` `k` `j` to the
halves, `i` `o` `,` `.` to the quarters, `ctrl+h` / `ctrl+l` to 60/40,
`cmd+h` / `cmd+l` to 40/60, `return` to the whole screen, and the arrow keys
to the next display.

`groups` names the groups in display order, and every placement names its
`group`; so does each built-in action you bind, under `actions`
(`"actions": {"screen-east": {"group": "Displays"}}`). The app's Bindings tab
shows one section per group, in that order. The starter's groups are Halves,
Corners, 60/40, Full screen and Displays. `trellis groups` adds, renames,
reorders and removes them; `trellis actions set` gives an action its group.

A placement can name a `region` that keeps margins clear and gaps between
windows: `"regions": {"gutter": {"margins": {"right": 0.05}, "gap": 10}}`
leaves the right 5% of the screen free and 10 points between neighbouring
windows. Margins are fractions of the visible frame, so they scale with the
screen; a gap is points, one number or `{"x": 10, "y": 4}`, so windows sit
the same distance apart across and down on any display. `trellis regions`
adds and changes them (`trellis regions set gutter --gap 10`).

The file is strict JSON. Edit it with the CLI, or by hand followed by
`trellis config validate`; `docs/contract.md` has every key.

## Development

```bash
make check         # CLI gate: lint, build, specs, the release scripts' checks
make app-check     # app gate: build and the sandboxed smoke check
make install-test  # package the checkout and install it in a throwaway home
make full-check    # all three
make icon          # redraw the app icon
make hooks         # optional: check each commit and push for private details
```

`make check` does not build the app; a change touching both needs both.

`make check` and the hooks look for the maintainer's private words too, on a
list at `~/.trellis/denylist.txt`. You need no list to build Trellis, and the
hooks are optional: with none, `RK_NO_PRIVATE_LIST=1` in front of `make check`
or `git commit` goes on without it. A push through the hooks always needs a
list, so leave them off if you have none.

Packaging, signing, releasing, installing and updating are
[ReleaseKit](https://github.com/kellyredding/ReleaseKit)'s, vendored in
`vendor/ReleaseKit/` and never edited there. Trellis keeps its names and hooks:

| File | What it holds |
|---|---|
| `install.app.sh` | the names the installer shares, and its last line; run `vendor/ReleaseKit/bin/assemble` after an edit, which writes `install.sh` |
| `scripts/check-disclosure.app.sh` | the private details `make audit` refuses, and what is fine; run `vendor/ReleaseKit/bin/assemble` after an edit, which writes `scripts/check-disclosure.sh` |
| `releasekit.conf` | the choices that differ from the kit's defaults |
| `bin/lib/app.sh`, `bin/lib/signing-env.sh` | the names packaging and signing need |
| `bin/package`, `bin/release` | the build, and the checks a release runs |
| `certificates/release.der` | the public certificate every release is signed with, which `install.sh` holds an archive to |

`trellis update --local [PATH]` installs a checkout, uncommitted changes
included: it runs that checkout's `bin/package --local`, then its
`install.sh --from` on the archive. Packaging signs with the release
identity from 1Password, and `install.sh` refuses anything signed otherwise,
so an ad-hoc build never replaces an installed Trellis.

Signing reads the identity from 1Password through two variables you set in
your own shell profile, `TRELLIS_SIGNING_OP_ACCOUNT` (the account's sign-in
address or ID) and `TRELLIS_SIGNING_OP_ITEM` (`op://<vault>/<item>`). Trellis
has no defaults for them and the repository names no account, vault or item;
without them packaging refuses (exit 2) before it builds anything.
`bin/package --local --sign adhoc` needs neither.

Releases are built and published from a Mac with `bin/release`; see
`release-notes/`.

## License

MIT
