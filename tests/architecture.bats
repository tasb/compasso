#!/usr/bin/env bats
load helper

setup() {
  setup_repo
  mkdir -p "$REPO/.compasso/product"
  cp "$ROOT/tests/fixtures/backlog.yaml" "$REPO/.compasso/backlog.yaml"
  A="$REPO/.compasso/product/architecture.yaml"; cp "$ROOT/tests/fixtures/architecture.yaml" "$A"
}
check() { "$ROOT/bin/architecture-check.sh" --repo "$REPO"; }

@test "a complete architecture passes; a decision without alternatives is a note" {
  run check
  [ "$status" -eq 0 ]
  [[ "$output" == *"valid (3 components, 1 decisions)"* ]] || false
  yq -i '.decisions[0].alternatives = []' "$A"
  run check
  [[ "$output" == *"note   decision \"One deployable app\" names no alternative"* ]] || false
}

@test "every MVP feature needs a component that serves it" {
  yq -i '.components[1].features = ["F-0", "F-1", "F-2"] | .components[2].features = []' "$A"
  run check
  [ "$status" -eq 1 ]
  [[ "$output" == *"MVP feature F-3 is served by no component"* ]] || false
}

@test "components talk only to components, and serve only backlog features" {
  yq -i '.components[0].talks_to = ["API", "Cache"] | .components[0].features += ["F-9"]' "$A"
  run check
  [[ "$output" == *"Web talks to Cache, which is not a component"* ]] || false
  [[ "$output" == *"Web serves F-9, which is not in the backlog"* ]] || false
}

@test "observability needs metrics and alerts; personal data needs a security control" {
  yq -i '.observability.alerts = [] | .security = [{"concern": "Card data", "control": "tokenised"}]' "$A"
  run check
  [ "$status" -eq 1 ]
  [[ "$output" == *"observability.alerts is empty"* ]] || false
  [[ "$output" == *"personal data is stored but no security control covers it"* ]] || false
}

@test "a dashboard may cite only screens of the prototype inventory" {
  echo '{"source": "code", "screens": [{"id": "obs-overview", "name": "Overview"}]}' > "$REPO/.compasso/product/prototype.json"
  yq -i '.product.prototype = {"kind": "code", "where": "docs/inputs", "inventory": ".compasso/product/prototype.json"}' "$REPO/.compasso/backlog.yaml"
  yq -i '.observability.dashboards[0].screen = "obs-latency"' "$A"
  run check
  [[ "$output" == *"cites screen obs-latency, which is not in the prototype inventory"* ]] || false
}

@test "decisions and the stack must say why" {
  yq -i '.decisions[0].why = "" | .stack[0].why = ""' "$A"
  run check
  [[ "$output" == *"every decision needs a title, a choice and why"* ]] || false
  [[ "$output" == *"stack: every layer needs a choice and why"* ]] || false
}

@test "the functional diagram's parts: actors that use components, flows whose steps name known parts" {
  yq -i '.actors[0].uses = ["Shop"] | .flows[0].steps += ["Web calls API"] | .flows[1].steps += ["Web -> Redis: cache"] | .flows[2].feature = "F-9"' "$A"
  run check
  [ "$status" -eq 1 ]
  [[ "$output" == *"actor Customer uses Shop, which is not a component"* ]] || false
  [[ "$output" == *"flow Browse the catalog: step 3 is not '<from> -> <to>: <what>'"* ]] || false
  [[ "$output" == *"flow Add to cart: Redis is not an actor, a component or an integration"* ]] || false
  [[ "$output" == *"flow Pay shows F-9, which is not in the backlog"* ]] || false
  yq -i 'del(.actors)' "$A"
  run check
  [[ "$output" == *"actors is empty"* ]] || false
}

@test "an MVP feature with no flow is a note; a name shared by an actor and a component is an error" {
  yq -i 'del(.flows[3])' "$A"
  run check
  [ "$status" -eq 0 ]
  [[ "$output" == *"note   MVP feature F-0 has no flow"* ]] || false
  yq -i '.actors[0].name = "Web"' "$A"
  run check
  [ "$status" -eq 1 ]
  [[ "$output" == *"Web names more than one actor, component or integration"* ]] || false
}

@test "the infrastructure diagram's parts: every component runs on a resource, in known environments" {
  yq -i '.deployment.resources[0].runs = ["Web", "API", "Search"] | .deployment.resources[1].environments = ["qa"] | .deployment.resources[2].kind = "vault"' "$A"
  run check
  [ "$status" -eq 1 ]
  [[ "$output" == *"component Payments runs on no resource"* ]] || false
  [[ "$output" == *"resource App runs Search, which is not a component or a data entity"* ]] || false
  [[ "$output" == *"resource Database is in qa, which is not in deployment.environments"* ]] || false
  [[ "$output" == *"resource Secrets: every resource needs a name, a kind"* ]] || false
  yq -i '.deployment.resources[1].runs = ["Order"] | .deployment.resources[0].runs = ["Web", "API", "Payments"] | .deployment.resources[1].environments = [] | .deployment.resources[2].kind = "secrets"' "$A"
  run check
  [ "$status" -eq 0 ]
  [[ "$output" == *"note   data Customer is stored on no resource"* ]] || false
  yq -i 'del(.deployment.resources)' "$A"
  run check
  [[ "$output" == *"deployment.resources is empty"* ]] || false
}
