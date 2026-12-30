# shellcheck shell=bash
# What Trellis keeps out of this public repository, in the form ReleaseKit's
# README.md, "Private details", gives.

# shellcheck disable=SC2034 # read by ReleaseKit's disclosure-core.sh
RK_PRIVATE_LISTS=("denylisted term|TRELLIS_DENYLIST|~/.trellis/denylist.txt|patterns|any-case")

rk_disclosure_kinds() {
  rk_disclosure_emails "email address" '(?i)[^@]*@([a-z0-9-]+\.)*example\.(com|org|net)'
  # A vault starting with [ or ( is a regular expression matching references.
  # The three variables are ReleaseKit's, filled in when its scripts run.
  rk_disclosure_references "1Password reference" '[A-Z]+' '<[^>]*>' '…' 'Vault' 'Example[^/]*' 'Work' 'Personal' \
    '[\[(].*' '[$](rkkn_vault_id|rkkn_vault_name|rksi_vault)'
  rk_disclosure_kind "1Password account" "" \
    '(<[^>[:space:]]*>|[a-z0-9][a-z0-9_-]*)\.1password\.(com|eu|ca)' \
    '(?i)(example|<[^>]*>)\.1password\.(com|eu|ca)'
  # The shape of a 1Password ID. The last two allowed are pieces of the base64
  # program in ReleaseKit's forwarder test.
  rk_disclosure_kind "26-character ID" "" '\b[a-z0-9]{26}\b' \
    '[A-Za-z]+' '[0-9]+' '[a]gIqPP72ciiDIufa8k2Vtaklxs' '[3]5ps3VFspWUdm8P1VtdHx7JFe0'
  rk_disclosure_homes "home folder" 'me' 'you' 'someone' 'Shared'
  # ReleaseKit's rule takes /Users only in that case, and macOS takes any.
  rk_disclosure_kind "home folder" "" '/[U]sers/[^/\s"'"'"'`)]+' '/[U]sers/(me|you|someone|Shared|<[^>]*>)'
  # Trellis's own bundle identifiers have the shape of a host.
  rk_disclosure_kind "host in a fixture or the starter config" 'fixtures/|config/starter\.json' \
    '(://|")(\*\.)?([a-z0-9-]+\.)+[a-z][a-z0-9-]*' \
    '(?i)(://|")(\*\.)?([a-z0-9-]+\.)*(example\.(com|org|net)|[a-z0-9-]+\.(test|example|invalid|localhost))' \
    '(?i)"example\.1password\.com' \
    '"com\.kellyredding\.trellis(\.[a-z0-9-]+)?'
}

rk_disclosure_advice() {
  cat <<'EOF'

This repository is public. Anything about a particular person or account
belongs in their own config and environment, not here.

A denylisted term: take it out, and never add it to any file in this
repository. Only an "allowed:" line in the private list itself excuses one.

Any other kind is found by its shape alone. If a match is a false positive,
add a narrow allowance in scripts/check-disclosure.app.sh, run
vendor/ReleaseKit/bin/assemble, and say in the commit why it is safe.
EOF
}
