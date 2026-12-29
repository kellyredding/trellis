#!/usr/bin/env bash
#
# check-disclosure.sh: refuse personal details in the repository.
#
# This repository is public. How Trellis works may be in it; anything about a
# particular person or account may not: email addresses, 1Password accounts,
# vaults, items and IDs, personal paths.
#
# Two layers, because they fail differently:
#
#   1. STRUCTURAL patterns, defined below. They describe the shape of a leak,
#      so they catch leaks nobody thought to list, and they can live in a
#      public repository because they name nothing.
#
#   2. A LITERAL denylist, deliberately kept outside the repository, since
#      committing it would be the leak it exists to prevent:
#
#        $TRELLIS_DENYLIST, else ~/.trellis/denylist.txt
#
#      One term per line, ignoring case, matched both as written and as a
#      regular expression; a line that is no valid expression refuses the
#      audit. Blank lines and lines starting with # are skipped. A missing or
#      empty list fails it unless TRELLIS_ALLOW_NO_DENYLIST=1 (a fresh clone).
#
# A finding prints only the file and line, never the text that matched: a
# denylist term or a leaked address printed here would land in a terminal's
# scrollback or an agent's transcript. A denylist finding names the
# denylist's line instead of its term.
#
# Scans git-tracked files only, so a new file must be staged first. Exits 1 on
# a finding, 2 on bad usage or a search that failed: only "searched, nothing
# found" is clean.
#
#   scripts/check-disclosure.sh --file PATH...
#
# scans those files instead, tracked or not, for generated text that will be
# published, such as release notes.

set -euo pipefail

# Says why nothing was proved. Never quote an argument, a term or a path from
# the environment here: any of them can hold the thing being kept out.
td_refuse() { echo "check-disclosure.sh: $1" >&2; exit 2; }

files=()
if [[ "${1:-}" == "--file" ]]; then
  shift
  (( $# > 0 )) || td_refuse "--file needs at least one path"
  for path in "$@"; do
    [[ -f "$path" ]] || td_refuse "--file path $((${#files[@]} + 1)) is not a file"
    files+=("$(cd "$(dirname "$path")" && pwd)/$(basename "$path")")
  done
elif (( $# > 0 )); then
  td_refuse "usage: scripts/check-disclosure.sh [--file PATH...]"
fi
command -v rg >/dev/null || td_refuse "ripgrep (rg) is not installed"

cd "$(git rev-parse --show-toplevel)"

SELF="scripts/check-disclosure.sh"
found=0
work="$(mktemp -d)"
trap 'rm -rf "${work:?}"' EXIT

td_files() {
  if (( ${#files[@]} > 0 )); then
    printf '%s\0' "${files[@]}"
  else
    git ls-files -z
  fi
}

td_search_failed() {
  td_refuse "the search for \"$1\" failed, so nothing is proved clean. Is a tracked file missing or unreadable?"
}

# Every match as PATH, LINE and TEXT with \x1f between, ignoring case. rg exits
# 1 for no match and higher for a failure, which xargs would blur, so only a
# failure is passed on. rg's own message is dropped: it can quote a term.
td_matches() {
  td_files | xargs -0 sh -c 'rg "$@" || [ "$?" -eq 1 ]' sh \
    --no-config --no-heading --with-filename --line-number --only-matching \
    --field-match-separator '\x1f' --ignore-case --color never "$@" -- 2>/dev/null
}

# rg over stdin, where no line left is a fine result and a failure is not.
td_filter() { rg --no-config --color never "$@" - 2>/dev/null || [[ "$?" == 1 ]]; }

# td_matches lines down to PATH:LINE, once each.
td_locations() {
  LC_ALL=C awk -F '\037' 'NF > 1 { print $1 ":" $2; next } NF' | LC_ALL=C sort -u
}

td_report() {
  local label="$1" hits="$2"
  [[ -z "$hits" ]] && return 0
  found=1
  printf '\n  %s\n' "$label"
  printf '%s\n' "$hits" | sed 's/^/    /'
}

# td_scan LABEL PATTERN SCOPE [ALLOW...]
#
# SCOPE, when not empty, limits the rule to paths it matches. Each ALLOW is a
# regular expression for a match that is fine; it must match the whole of
# the matched text (case-sensitive unless it starts with (?i)). The script
# itself is skipped: its patterns would match themselves.
td_scan() {
  local label="$1" pattern="$2" scope="$3"
  shift 3
  local hits allow
  hits="$(td_matches --regexp "$pattern" | td_filter -v "^$SELF\x1f")" \
    || td_search_failed "$label"
  if [[ -n "$scope" ]]; then
    hits="$(printf '%s\n' "$hits" | td_filter "^([^\x1f]*/)?(${scope})[^\x1f]*(\x1f|\$)")" \
      || td_search_failed "$label"
  fi
  for allow in "$@"; do
    hits="$(printf '%s\n' "$hits" | td_filter -v "^[^\x1f]*\x1f[0-9]+\x1f(?:${allow})\$")" \
      || td_search_failed "$label"
  done
  hits="$(printf '%s\n' "$hits" | td_locations)" || td_search_failed "$label"
  td_report "$label" "$hits"
}

if (( ${#files[@]} > 0 )); then
  echo "disclosure audit: ${#files[@]} file(s)"
else
  echo "disclosure audit: tracked files"
fi

# Layer 1: structural patterns.

# example.com, .org and .net are reserved for examples (RFC 2606). A
# retina image name (icon_16x16@2x.png) has the same shape.
td_scan "email address not on example.com, .org or .net" \
  '[a-z0-9._%+-]+@[a-z0-9.-]+\.[a-z]{2,}' "" \
  '(?i)[^@]*@([a-z0-9-]+\.)*example\.(com|org|net)' \
  '(?i)[^@]*@[0-9]+x\.(png|jpe?g|gif|tiff?|pdf)'

# The match stops at the vault. A placeholder vault is an all-capitals word
# (V, VAULT), <anything>, an ellipsis, Vault, Example..., or Work or Personal,
# two generic vault names for examples. Any other vault reads as someone's
# own, so a new example uses one of these. A vault starting with [ or ( is a
# regular expression matching references, not a name. The three variables are
# ReleaseKit's, filled when its scripts run, and allowed by their exact names.
td_scan "1Password reference to a vault that is not a placeholder" \
  'op://([^/\s"'"'"'`)\]},][^/"'"'"'`)\]},]*)?' "" \
  'op://([A-Z]+|<[^>]*>|…|Vault|Example[^/]*|Work|Personal|[\[(].*|\$(rkkn_vault_id|rkkn_vault_name|rksi_vault))?'

# A 1Password sign-in address names an account, even the common one that
# starts with my. The placeholders are example and an <account>.
td_scan "1Password account address that is not a placeholder" \
  '(<[^>[:space:]]*>|[a-z0-9][a-z0-9_-]*)\.1password\.(com|eu|ca)' "" \
  '(?i)(example|<[^>]*>)\.1password\.(com|eu|ca)'

# 1Password item, vault and account IDs are 26 letters and digits. One with
# no digit, or no letter, is a word or a number, such as a made-up account
# ID, ABCDEFGHIJKLMNOPQRSTUVWXYZ. The two others allowed are pieces of the
# base64 program in ReleaseKit's forwarder test, by their exact text.
td_scan "26-character 1Password-style ID" \
  '\b[a-z0-9]{26}\b' "" \
  '[A-Za-z]+' '[0-9]+' \
  '[a]gIqPP72ciiDIufa8k2Vtaklxs' '[3]5ps3VFspWUdm8P1VtdHx7JFe0'

# [U] matches just what U does, and keeps the rule from finding itself when
# --file reads this script.
td_scan "personal path under /Users" \
  '/[U]sers/[^/\s"'"'"'`)]+' "" \
  '/[U]sers/(me|you|someone|Shared|<[^>]*>)'

# Hosts in URLs and quoted host values in the shipped config and the
# contract's fixtures, which may name only reserved example domains. The
# project's own bundle identifiers have the same shape.
td_scan "host on a real domain in a fixture or the starter config" \
  '(://|")(\*\.)?([a-z0-9-]+\.)+[a-z][a-z0-9-]*' \
  'fixtures/|config/starter\.json' \
  '(?i)(://|")(\*\.)?([a-z0-9-]+\.)*(example\.(com|org|net)|[a-z0-9-]+\.(test|example|invalid|localhost))' \
  '(?i)"example\.1password\.com' \
  '"com\.kellyredding\.trellis(\.[a-z0-9-]+)?'

# Layer 2: the literal denylist, outside the repository.

# The places of the term in $work/term, as written and as a regular expression.
td_term() {
  td_matches --fixed-strings --file "$work/term" && td_matches --file "$work/term"
}

denylist="${TRELLIS_DENYLIST:-$HOME/.trellis/denylist.txt}"
shown=\~/.trellis/denylist.txt
[[ -z "${TRELLIS_DENYLIST:-}" ]] || shown="\$TRELLIS_DENYLIST"
missing=""
if [[ ! -f "$denylist" ]]; then
  missing="no denylist at $shown"
else
  [[ -r "$denylist" ]] || td_refuse "could not read the denylist, $shown"
  terms=0
  number=0
  while IFS= read -r -u 3 line || [[ -n "$line" ]]; do
    number=$((number + 1))
    line="${line#"${line%%[![:space:]]*}"}"
    line="${line%"${line##*[![:space:]]}"}"
    [[ -z "$line" || "$line" == \#* ]] && continue
    terms=$((terms + 1))
    # Through a file, so the term never appears in a process's arguments.
    printf '%s\n' "$line" > "$work/term"
    label="denylisted term (denylist line $number)"
    # Tried on no input first: rg exits 2 for a term that is no expression.
    trial=0
    rg --no-config --quiet --ignore-case --file "$work/term" - </dev/null 2>/dev/null || trial=$?
    (( trial != 2 )) || td_refuse "a line of the denylist is not a valid regular expression, so nothing is proved clean. Put a backslash before a character meant as itself."
    (( trial < 2 )) || td_search_failed "$label"
    hits="$(td_term | td_locations)" \
      || td_search_failed "$label"
    td_report "$label" "$hits"
  done 3< "$denylist"
  : > "$work/term"
  (( terms > 0 )) || missing="the denylist at $shown has no terms"
fi

if [[ -n "$missing" ]]; then
  # Refused rather than warned: the structural layer alone would print
  # "clean" and let a commit through while covering less than it claims.
  cat <<EOF

FAILED: $missing.

The terms that must never appear here live outside the repository, one per
line, in \$TRELLIS_DENYLIST or ~/.trellis/denylist.txt. Create it with the names
of your own accounts, vaults, items and anything else private to you.

On a fresh clone with no list, accepting the structural checks alone:
  TRELLIS_ALLOW_NO_DENYLIST=1 make check
EOF
  [[ "${TRELLIS_ALLOW_NO_DENYLIST:-}" == "1" ]] || exit 1
  echo
  echo "  denylist: none; proceeding on TRELLIS_ALLOW_NO_DENYLIST"
else
  echo "  denylist: $shown ($terms terms)"
fi

if (( found )); then
  cat <<'EOF'

FAILED: the lines above look personal.

This repository is public. Anything about a particular person or account
belongs in their own config and environment, not here. If a match is a false
positive, add a narrow allowance in scripts/check-disclosure.sh and say in
the commit why it is safe.
EOF
  exit 1
fi

echo "  clean"
