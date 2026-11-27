#!/usr/bin/env bash
# The harden audit, slice by slice, on the tech lead's machine (bin/run.sh and bin/next.jq read it).
#
#   audit.sh state --repo R              {mapped, todo: [{slice, paths}]} as JSON
#   audit.sh check --repo R              the slices file the map job wrote is well formed
#   audit.sh done --repo R --slice NAME  the slice is audited
#
# The first audit job maps the code into slices and writes .compasso/runs/runner/audit/slices: one line
# per slice, "name: glob [glob...]", the name in lowercase letters, digits and hyphens, 1 to 20 slices.
# Each next audit job reads one slice; audit/done lists the slices audited. Delete audit/ to audit again.
# A checkout that audited before slices (the file runner/audited) counts as audited.
#
# Exit: 0 ok | 1 usage, or a slices file that is missing or malformed (check)
set -u
case "${1:-}" in -h|--help) sed -n '2,/^set -u/s/^# \{0,1\}//p' "$0"; exit 0 ;; esac   # the header above is the help

CMD="${1:-}"; shift || true
REPO="." SLICE=""
while [ $# -gt 0 ]; do
  case "$1" in
    --repo) REPO="$2"; shift 2 ;;
    --slice) SLICE="$2"; shift 2 ;;
    *) echo "audit: unknown argument '$1'" >&2; exit 1 ;;
  esac
done
RUNNER="$REPO/.compasso/runs/runner"
DIR="$RUNNER/audit"
LINE='^[a-z0-9][a-z0-9-]*: *[^ ].*$'

case "$CMD" in
  state)
    if [ -f "$RUNNER/audited" ]; then echo '{"mapped":true,"todo":[]}'; exit 0; fi
    [ -s "$DIR/slices" ] || { echo '{"mapped":false,"todo":[]}'; exit 0; }
    grep -E "$LINE" "$DIR/slices" | jq -Rnc --rawfile done <(cat "$DIR/done" 2>/dev/null) '
      ($done | split("\n") | map(select(. != ""))) as $d
      | {mapped: true, todo: [inputs | capture("^(?<slice>[^:]+): *(?<p>.*)$")
          | {slice, paths: (.p | split(" ") | map(select(. != "")))} | select(.slice as $s | $d | index($s) | not)]}' ;;
  check)
    [ -s "$DIR/slices" ] || { echo "audit: no slices written to $DIR/slices" >&2; exit 1; }
    bad="$(grep -vnE "$LINE" "$DIR/slices" | head -1)"
    [ -z "$bad" ] || { echo "audit: line ${bad%%:*} of the slices file is not 'name: glob [glob...]'" >&2; exit 1; }
    n="$(grep -c . "$DIR/slices")"
    [ "$n" -le 20 ] || { echo "audit: $n slices; at most 20" >&2; exit 1; }
    dup="$(cut -d: -f1 "$DIR/slices" | sort | uniq -d | head -1)"
    [ -z "$dup" ] || { echo "audit: slice '$dup' appears twice" >&2; exit 1; } ;;
  done)
    [ -n "$SLICE" ] || { echo "audit: done needs --slice NAME" >&2; exit 1; }
    mkdir -p "$DIR" && echo "$SLICE" >> "$DIR/done" ;;
  *) echo "usage: audit.sh state|check|done --repo R [--slice NAME]" >&2; exit 1 ;;
esac
