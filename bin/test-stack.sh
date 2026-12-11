#!/usr/bin/env bash
# What a project tests with, per language and area, and Compasso's default where it has nothing.
# The defaults live in templates/test-defaults.yaml; they apply only to an area with nothing yet.
#
#   test-stack.sh detect   --repo R [--json]    languages found, and per area: what the project uses
#                                               (existing) or the default Compasso would use (default)
#   test-stack.sh write    --repo R             record the result as `testing` in .compasso/project.yaml
#   test-stack.sh defaults --lang ID [--json]   the defaults of one language (for a new repository)
#   test-stack.sh env      --repo R [--json]    where the tests load a secrets file (.env, .env.<x>) the repository does
#                                               not track: test and e2e scripts, test runner configs, test compose
#                                               files, conftest.py, Makefile and the configured commands. An agent's
#                                               checkout has no such file and its guard keeps it from reading one;
#                                               tests should start what they need and set their own values, as CI does.
#                                               A heuristic, a lead and never proof -> [{file, line, uses}]
#
# Areas: unit, api (API and integration), e2e (browser), coverage, property (property-based).
# An area is also existing when the project's config already has its command: commands.test (unit),
# commands.e2e (e2e), coverage.command (coverage).
# Exit: 0 | 1 failure | 2 usage
set -u
case "${1:-}" in -h|--help) sed -n '2,/^set -u/s/^# \{0,1\}//p' "$0"; exit 0 ;; esac   # the header above is the help

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CAT="$ROOT/templates/test-defaults.yaml"
CMD="${1:-}"; shift || true
REPO="." JSON=0 LANG_ID=""
while [ $# -gt 0 ]; do
  case "$1" in
    --repo) REPO="$2"; shift 2 ;;
    --json) JSON=1; shift ;;
    --lang) LANG_ID="$2"; shift 2 ;;
    *) echo "test-stack: unknown argument '$1'" >&2; exit 2 ;;
  esac
done
AREAS="unit api e2e coverage property"
catalog="$(yq -o=json . "$CAT")" || { echo "test-stack: cannot read $CAT" >&2; exit 1; }

glob_re() { # globs, one per line -> one extended regex matching repository paths
  sed -e 's/[.+^$(){}|]/\\&/g' -e 's#\*\*/#<ANY>#g' -e 's#\*#[^/]*#g' -e 's#<ANY>#(.*/)?#g' -e 's/^/^/' -e 's/$/$/' | paste -sd'|' -
}
tracked() { # the repository's files, relative, without dependencies and Compasso's runs
  { git -C "$REPO" ls-files 2>/dev/null || ( cd "$REPO" && find . -type f | sed 's#^\./##' ); } |
    grep -vE '(^|/)(node_modules|vendor|target|dist|build|\.venv|venv)/|^\.compasso/(runs|worktrees)/'
}
cfg() { [ -f "$REPO/.compasso/project.yaml" ] && yq -r "$1 // \"\"" "$REPO/.compasso/project.yaml" 2>/dev/null; }

detect() {
  local files langs='[]' id re corpus area out found name rx inh cmdv
  files="$(tracked)"
  for id in $(jq -r '.languages | keys_unsorted[]' <<<"$catalog"); do
    re="$(jq -r --arg l "$id" '.languages[$l].manifests[]' <<<"$catalog" | glob_re)"
    printf '%s\n' "$files" | grep -qE "$re" && langs="$(jq -c --arg l "$id" '. + [$l]' <<<"$langs")"
  done
  if [ "$(jq length <<<"$langs")" -eq 0 ]; then
    for id in $(jq -r '.languages | to_entries[] | select(.value.manifests_if_alone) | .key' <<<"$catalog"); do
      re="$(jq -r --arg l "$id" '.languages[$l].manifests_if_alone[]' <<<"$catalog" | glob_re)"
      printf '%s\n' "$files" | grep -qE "$re" && langs="$(jq -c --arg l "$id" '. + [$l]' <<<"$langs")"
    done
  fi
  out='[]'
  for id in $(jq -r '.[]' <<<"$langs"); do
    re="$(jq -r --arg l "$id" '.languages[$l].files[]' <<<"$catalog" | glob_re)"
    corpus="$(printf '%s\n' "$files" | grep -E "$re" | head -2000)"
    res='{}'
    for area in $AREAS; do
      found=""
      if [ -n "$corpus" ]; then
        while IFS=$'\t' read -r name rx; do
          [ -n "$name" ] || continue
          if (cd "$REPO" && printf '%s\n' "$corpus" | tr '\n' '\0' | xargs -0 grep -E -l -m1 -e "$rx" 2>/dev/null | head -1 | grep -q .); then found="$name"; break; fi
        done <<EOF
$(jq -r --arg l "$id" --arg a "$area" '.languages[$l].areas[$a].found // {} | to_entries[] | "\(.key)\t\(.value)"' <<<"$catalog")
EOF
      fi
      how=""
      [ -n "$found" ] && how=found
      if [ -z "$found" ]; then
        inh="$(jq -r --arg l "$id" --arg a "$area" '.languages[$l].areas[$a].inherits // empty' <<<"$catalog")"
        if [ -n "$inh" ] && [ "$(jq -r --arg a "$inh" '.[$a].source // ""' <<<"$res")" = existing ]; then
          found="$(jq -r --arg a "$inh" '.[$a].use' <<<"$res")"; how="same as $inh"
        fi
      fi
      if [ -z "$found" ]; then
        case "$area" in unit) cmdv="$(cfg .commands.test)" ;; e2e) cmdv="$(cfg .commands.e2e)" ;; coverage) cmdv="$(cfg .coverage.command)" ;; *) cmdv="" ;; esac
        [ -n "$cmdv" ] && found="the project's command: $cmdv" && how=config
      fi
      res="$(jq -c --arg a "$area" --arg f "$found" --arg how "$how" --argjson d "$(jq -c --arg l "$id" --arg a "$area" '.languages[$l].areas[$a]' <<<"$catalog")" '
        .[$a] = (if $f != "" then {use: $f, source: "existing", how: $how}
                 else {use: $d.default, source: "default"} + (if $d.command then {command: $d.command, report: $d.report} else {} end) end)' <<<"$res")"
    done
    out="$(jq -c --arg l "$id" --arg n "$(jq -r --arg l "$id" '.languages[$l].name' <<<"$catalog")" --argjson r "$res" '. + [{lang: $l, name: $n, areas: $r}]' <<<"$out")"
  done
  printf '%s\n' "$out"
}

env_signs() { # -> JSON [{file, line, uses}]: a test setup that loads a .env file the repository does not track
  local files cands f out='[]' n text uses s
  files="$(tracked)"
  cands="$(printf '%s\n' "$files" | grep -E '(^|/)(Makefile|conftest\.py|pytest\.ini|[^/]*(playwright|vitest|jest|cypress)\.config\.[a-z]+|[^/]*compose[^/]*(test|e2e|ci)[^/]*\.ya?ml|[^/]*(test|e2e|ci)[^/]*compose[^/]*\.ya?ml)$')"
  hit() { # file line text: the .env file it names (dotenv with no name loads .env), unless the repository tracks it
    uses="$(printf '%s' "$3" | grep -oE '\.env(\.[A-Za-z0-9_-]+)?' | grep -vE '^\.env\.(example|sample|template|dist)$' | head -1)"
    if [ -z "$uses" ]; then
      printf '%s' "$3" | grep -qE '\.env\.(example|sample|template|dist)' && return 0
      printf '%s' "$3" | grep -qE 'dotenv/config|load_dotenv\([[:space:]]*\)|dotenv[^ ]*\.config\([[:space:]]*\)|^[[:space:]]*config\([[:space:]]*\)|dotenv[[:space:]]+--' || return 0   # these load .env
      uses=.env
    fi
    printf '%s\n' "$files" | grep -qxF "$uses" && return 0
    printf '%s\n' "$files" | grep -qE "/$(printf '%s' "$uses" | sed 's/\./\\./g')\$" && return 0
    out="$(jq -c --arg f "$1" --argjson l "$2" --arg u "$uses" '. + [{file: $f, line: $l, uses: $u}]' <<<"$out")"
  }
  for f in $cands; do
    while IFS=: read -r n text; do [ -n "$n" ] && hit "$f" "$n" "$text"; done < <(
      grep -nE 'dotenv|load_dotenv|env_file|env_files|--env-file|env-cmd|^-?include[[:space:]]+[^[:space:]]*\.env|^[[:space:]]*-[[:space:]]*[./]*\.env' "$REPO/$f" 2>/dev/null)
  done
  for f in $(printf '%s\n' "$files" | grep -E '(^|/)package\.json$'); do
    while IFS=$'\t' read -r s text; do
      [ -n "$s" ] && printf '%s' "$text" | grep -qE 'dotenv|--env-file|env-cmd|\.env' && hit "$f" 0 "$text"
    done < <(jq -r '.scripts // {} | to_entries[] | select(.key | test("test|e2e"; "i")) | "\(.key)\t\(.value)"' "$REPO/$f" 2>/dev/null)
  done
  for s in .commands.test .commands.e2e; do
    text="$(cfg "$s")"
    [ -n "$text" ] && printf '%s' "$text" | grep -qE 'dotenv|--env-file|env-cmd|\.env' && hit ".compasso/project.yaml ($s)" 0 "$text"
  done
  printf '%s\n' "$out"
}

show() { # detect JSON -> table
  jq -r '
    if length == 0 then "No language found yet: the walking skeleton picks the stack, and its tests use that language'"'"'s defaults (test-stack.sh defaults --lang <id>)."
    else .[] | "\(.name)", (.areas | to_entries[] | "  \(.key | . + " " * (9 - length))\(.value.use)\(if .value.source == "default" then "   (default: nothing found)" else "" end)") end' <<<"$1"
}

case "$CMD" in
  detect)
    r="$(detect)" || exit 1
    if [ "$JSON" -eq 1 ]; then printf '%s\n' "$r"; else show "$r"; fi ;;
  write)
    [ -f "$REPO/.compasso/project.yaml" ] || { echo "test-stack: no .compasso/project.yaml - run /compasso:setup" >&2; exit 1; }
    r="$(detect)" || exit 1
    T="$(jq -c 'map({key: .lang, value: (.areas | map_values({use, source}))}) | from_entries' <<<"$r")" \
      yq -i '.testing = (strenv(T) | from_json)' "$REPO/.compasso/project.yaml" || exit 1
    echo "test-stack: recorded $(jq length <<<"$r") language(s) as testing in .compasso/project.yaml" ;;
  env)
    r="$(env_signs)" || exit 1
    if [ "$JSON" -eq 1 ]; then printf '%s\n' "$r"
    elif [ "$(jq length <<<"$r")" -eq 0 ]; then echo "test-stack: the tests load no secrets file the repository lacks"
    else
      echo "test-stack: the tests load a secrets file the repository does not have - an agent's checkout has none, and may not read one:"
      jq -r '.[] | "  \(.file)\(if .line > 0 then ":\(.line)" else "" end): \(.uses)"' <<<"$r"
      echo "Make them start what they need (a test compose or Testcontainers, fixed throwaway values) and set their own environment, as CI does."
    fi ;;
  defaults)
    [ -n "$LANG_ID" ] || { echo "test-stack: defaults needs --lang ($(jq -r '.languages | keys_unsorted | join(", ")' <<<"$catalog"))" >&2; exit 2; }
    d="$(jq -c --arg l "$LANG_ID" '.languages[$l] // empty | {lang: $l, name, areas: (.areas | map_values({use: .default, source: "default"} + (if .command then {command, report} else {} end)))}' <<<"$catalog")"
    [ -n "$d" ] || { echo "test-stack: unknown language '$LANG_ID'" >&2; exit 2; }
    if [ "$JSON" -eq 1 ]; then printf '%s\n' "$d"; else show "[$d]"; fi ;;
  *) echo "usage: test-stack.sh detect|write|env|defaults ..." >&2; exit 2 ;;
esac
