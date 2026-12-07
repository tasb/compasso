#!/usr/bin/env bash
# The architecture drawn: the functional view, one sequence diagram per flow, and the infrastructure,
# in Mermaid, from .compasso/product/architecture.yaml into .compasso/product/architecture.md.
# GitHub and GitLab draw Mermaid where Markdown is shown, merge requests included.
#
#   diagrams.sh write --repo R    write architecture.md
#   diagrams.sh check --repo R    architecture.md matches architecture.yaml
#
# architecture.md is generated: edit architecture.yaml and write again. Headings are in the project's language.
# Exit: 0 | 1 architecture.md is missing or stale (check), or the YAML is invalid | 2 usage | 3 no architecture
set -u
case "${1:-}" in -h|--help) sed -n '2,/^set -u/s/^# \{0,1\}//p' "$0"; exit 0 ;; esac   # the header above is the help

BIN="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CMD="${1:-}"; shift || true
REPO="."
while [ $# -gt 0 ]; do
  case "$1" in
    --repo) REPO="$2"; shift 2 ;;
    *) echo "diagrams: unknown argument '$1'" >&2; exit 2 ;;
  esac
done
A="$REPO/.compasso/product/architecture.yaml" OUT="$REPO/.compasso/product/architecture.md"
[ -f "$A" ] || { echo "diagrams: no .compasso/product/architecture.yaml - run /compasso:architect" >&2; exit 3; }
render() {
  local arch loc
  arch="$(yq -o=json . "$A")" || { echo "diagrams: architecture.yaml is not valid YAML" >&2; return 1; }
  loc="$("$BIN/locale.sh" --repo "$REPO")" || return 1
  jq -r -L "$BIN" --argjson L "$loc" -f "$BIN/diagrams.jq" <<<"$arch"
}
case "$CMD" in
  write)
    md="$(render)" || exit 1
    printf '%s\n' "$md" > "$OUT" && echo "diagrams: wrote $OUT" ;;
  check)
    md="$(render)" || exit 1
    [ -f "$OUT" ] || { echo "diagrams: no architecture.md - run diagrams.sh write" >&2; exit 1; }
    [ "$(cat "$OUT")" = "$md" ] || { echo "diagrams: architecture.md does not match architecture.yaml - run diagrams.sh write" >&2; exit 1; }
    echo "diagrams: architecture.md matches architecture.yaml" ;;
  *) echo "usage: diagrams.sh write|check --repo R" >&2; exit 2 ;;
esac
