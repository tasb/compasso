# The architecture's diagrams in Mermaid, from .compasso/product/architecture.yaml (bin/diagrams.sh).
# Input: the architecture as JSON. Callers pass the locale as --argjson L (include "i18n").
# Every name is shown as text: quotes, angle brackets and semicolons become Mermaid entity codes.
include "i18n";
def esc: tostring | gsub(";"; "#59;") | gsub("\""; "#quot;") | gsub("<"; "#lt;") | gsub(">"; "#gt;") | gsub("\n"; " ");
def lbls($lines): [$lines[] | select(. != null and . != "") | esc] | join("<br/>");
def step: [capture("^(?<from>.+?) -> (?<to>.+?): (?<what>.+)$")] | first;
def fence(body): "```mermaid", body, "```";

. as $a
| ([$a.actors[]?.name]) as $actors | ([$a.components[]?.name]) as $comps | ([$a.integrations[]?.name]) as $ints
| ([$a.data[]?.entity]) as $ents
| def id($n): if ($actors | index($n)) != null then "a\($actors | index($n))"
              elif ($comps | index($n)) != null then "c\($comps | index($n))"
              elif ($ints | index($n)) != null then "i\($ints | index($n))"
              else "x" + ($n | explode | map(tostring) | join("_")) end;
  ([$a.flows[]?.steps[]? | step | select(. != null)]) as $steps
| "<!-- \(t("arch_generated")) -->",
  "",
  "# \(t("arch_title"))",
  "",
  (if ($a.summary // "") != "" then $a.summary, "" else empty end),
  "## \(t("arch_functional"))",
  "",
  fence(
    "flowchart LR",
    ($a.actors[]? | "  \(id(.name))\(if .kind == "system" then "[[\"" else "([\"" end)\(lbls([.name]))\(if .kind == "system" then "\"]]" else "\"])" end)"),
    ($a.components[]? | "  \(id(.name))[\"<b>\(.name | esc)</b><br/>\(lbls([.technology, ((.features // []) | join(" "))]))\"]"),
    ($a.integrations[]? | "  \(id(.name)){{\"\(lbls([.name, .protocol]))\"}}"),
    ($a.data[]? | . as $d | "  d\($ents | index($d.entity))[(\"\(lbls([.entity] + (if .personal then [t("arch_personal")] else [] end)))\")]"),
    ($a.actors[]? | .name as $n | (.uses // [])[] | "  \(id($n)) --> \(id(.))"),
    ($a.components[]? | .name as $n | (.talks_to // [])[] | "  \(id($n)) --> \(id(.))"),
    ([$steps[] | select(. as $x | (($ints | index($x.from)) != null or ($ints | index($x.to)) != null) and $x.from != $x.to) | "  \(id(.from)) --> \(id(.to))"] | unique[]),
    ($a.components[]? | .name as $n | (.data // [])[] | . as $e | ($ents | index($e)) | select(. != null) | "  \(id($n)) --- d\(.)")
  ),
  "",
  (if ($a.flows // []) | length > 0 then
    "## \(t("arch_flows"))",
    "",
    ($a.flows[] | ([(.steps // [])[] | step | select(. != null)]) as $s
      | ([$s[] | .from, .to] | reduce .[] as $p ([]; if index($p) then . else . + [$p] end)) as $parts
      | "### \(.name)\(if (.feature // "") != "" then " (\(.feature))" else "" end)",
        "",
        fence(
          "sequenceDiagram",
          ($parts[] | . as $p | "  \(if ($actors | index($p)) != null then "actor" else "participant" end) \(id(.)) as \(esc)"),
          ($s[] | "  \(id(.from))->>\(id(.to)): \(.what | esc)")
        ),
        "")
  else empty end),
  "## \(t("arch_infra"))",
  "",
  (if ($a.deployment.hosting // "") != "" then "\(t("arch_hosting")): \($a.deployment.hosting)", "" else empty end),
  ((($a.deployment.environments // []) | if length == 0 then ["-"] else . end) as $envs
   | ($a.deployment.resources // []) as $res
   | def shape($r; $i; $e): "r\($e)_\($i)" + (if ($r.kind | IN("database", "storage", "cache")) then "[(\"" else "[\"" end)
       + "<b>\($r.name | esc)</b><br/>" + lbls([[$r.kind, $r.service] | map(select(. != null and . != "")) | join(" · "), (($r.runs // []) | join(", "))])
       + (if ($r.kind | IN("database", "storage", "cache")) then "\")]" else "\"]" end);
     fence(
       "flowchart TB",
       (if ($a.deployment.ci // "") != "" then "  ci[\"\(lbls([t("arch_ci"), $a.deployment.ci]))\"]" else empty end),
       (if any($res[]; .exposure == "public") then "  net((\"\(t("arch_internet") | esc)\"))" else empty end),
       ($envs | to_entries[] | .key as $e | .value as $env
        | "  subgraph e\($e)[\"\(if $env == "-" then t("arch_all") else $env end | esc)\"]",
          ($res | to_entries[] | select((.value.environments // []) as $in | ($in | length) == 0 or ($in | index($env))) | "    \(shape(.value; .key; $e))"),
          "  end",
          (if ($a.deployment.ci // "") != "" then "  ci --> e\($e)" else empty end),
          ($res | to_entries[] | select(.value.exposure == "public") | select((.value.environments // []) as $in | ($in | length) == 0 or ($in | index($env))) | "  net --> r\($e)_\(.key)"))
     ))
