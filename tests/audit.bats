#!/usr/bin/env bats
load helper

# bin/audit.sh: the harden audit slice by slice, recorded on the tech lead's machine.
setup() { setup_repo; D="$REPO/.compasso/runs/runner/audit"; }
audit() { "$ROOT/bin/audit.sh" "$@" --repo "$REPO"; }

@test "nothing mapped yet: the first audit job maps the code" {
  [ "$(audit state)" = '{"mapped":false,"todo":[]}' ]
}

@test "the slices not audited yet, in the file's order, each with its paths" {
  mkdir -p "$D"; printf 'auth: src/auth/** lib/jwt.js\napi:src/api/**\nrest: src/**\n' > "$D/slices"
  audit done --slice api
  [ "$(audit state)" = '{"mapped":true,"todo":[{"slice":"auth","paths":["src/auth/**","lib/jwt.js"]},{"slice":"rest","paths":["src/**"]}]}' ]
  audit done --slice auth; audit done --slice rest
  [ "$(audit state)" = '{"mapped":true,"todo":[]}' ]
}

@test "check: a missing, malformed, oversized or repeated slices file fails" {
  run audit check; [ "$status" -eq 1 ]
  mkdir -p "$D"
  printf 'auth: src/auth/**\nAPI routes: src/api/**\n' > "$D/slices"
  run audit check; [ "$status" -eq 1 ]; [[ "$output" == *"line 2"* ]] || false
  printf 'auth:\n' > "$D/slices"
  run audit check; [ "$status" -eq 1 ]
  printf 'auth: a\nauth: b\n' > "$D/slices"
  run audit check; [ "$status" -eq 1 ]; [[ "$output" == *"'auth' appears twice"* ]] || false
  for i in $(seq 21); do echo "s$i: src/$i/**"; done > "$D/slices"
  run audit check; [ "$status" -eq 1 ]; [[ "$output" == *"at most 20"* ]] || false
  printf 'auth: src/auth/**\napi: src/api/**\n' > "$D/slices"
  run audit check; [ "$status" -eq 0 ]
}

@test "a checkout that audited before slices counts as audited" {
  mkdir -p "$REPO/.compasso/runs/runner"; echo abc > "$REPO/.compasso/runs/runner/audited"
  [ "$(audit state)" = '{"mapped":true,"todo":[]}' ]
}
