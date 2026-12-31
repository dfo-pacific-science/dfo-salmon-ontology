#!/usr/bin/env bash
# Validate the optional modules in ontology/modules/ the way a contributor
# actually uses them: merged with core.
#
# Why this exists: the modules are not imported by ontology/dfo-salmon.ttl, so
# loading core alone says nothing about them. ontology/modules/README.md tells
# contributors to load them *alongside* core, and on that path the OWL API
# supplies a declaration for any otherwise-untyped IRI used in class or property
# position — so a module naming a term core no longer declares does not fail
# loudly, it silently mints that term. Eight retired gcdfo: terms survived that
# way after the core migration to smn:, five of them minted as fresh owl:Class /
# owl:ObjectProperty declarations. See ADR-008.
#
# Two kinds of module live here, and the difference matters to check A only:
#
#   * an ALIGNMENT OVERLAY asserts relations between terms and should declare
#     nothing at all;
#   * a VOCABULARY MODULE enumerates the members of one SKOS concept scheme, so
#     declaring individuals is its entire job.
#
# Eight checks per module, each of which states what would retire it:
#
#   A1. Minted schema terms — the merge must not declare any gcdfo:/smn: class
#       or property that the core closure does not already declare. This is the
#       ADR-008 guard, unchanged: every term in that incident was an owl:Class
#       or owl:ObjectProperty. Retires only if the OWL API stops supplying
#       declarations for untyped IRIs, i.e. never in practice.
#   A2. Minted individuals — every gcdfo:/smn: individual the merge adds must be
#       a member of a SKOS vocabulary the module itself declares (a skos:Concept
#       in a declared skos:ConceptScheme, or such a scheme). An individual that
#       is neither fails. This replaces the older blanket "declare nothing"
#       rule, which forbade vocabulary modules outright; it is strictly tighter
#       than that rule was for alignment overlays, which still add none.
#       Retires if the repo stops holding controlled vocabularies in modules.
#   B.  Mapping-strength conflicts — the merge must not assert two different
#       skos:*Match predicates between the same ordered pair. The overlays
#       restate no smn skos:*Match row since 2026-12-23, but smn maps its concepts to
#       gcdfo: concepts, so a module could still contradict one. Retires if smn
#       stops doing that.
#   C.  Term kinds — no IRI in the merge is both a class or property and a SKOS
#       concept or scheme (scripts/check-term-kinds.sh). This replaced an ELK
#       consistency check that passed this mistake. Retires if the punning policy in
#       docs/CONVENTIONS.md does.
#   D.  Theme coverage of the merged closure, using the same query `make
#       theme-coverage` runs over core. A term that leaves core for a module
#       must not thereby escape the gcdfo:theme rule — before this check
#       existed, moving a concept out of ontology/dfo-salmon.ttl silently
#       dropped it from the only check that enforces that rule. Retires if
#       gcdfo:theme stops being required.
#   E.  No skos:*Match on an OWL class in the merged closure, using the same
#       query `make alpha-lint` runs over core. The overlays were exempt while
#       smn itself used that idiom; smn 0.0.4's default build does not (ADR-008). Retires if the
#       rule in docs/CONVENTIONS.md does.
#   F.  Retired terms — the module must not use a gcdfo:/smn: term that the core
#       closure marks owl:deprecated. Core declares its retired terms again
#       since December 2026 (docs/CONVENTIONS.md, section 6.7.3), so A1 no
#       longer sees one. It reads the module file and not the merge, because
#       core itself names them. It has to report a known-bad module correctly
#       first. Retires if retired terms leave core again.
#   G.  Labels and definitions in the merged closure, using the same query `make
#       alpha-lint` runs over core, for the same reason as D. Retires if a term may
#       have no label or no definition.

set -euo pipefail

ROBOT_JAR="${ROBOT_JAR:-tools/robot.jar}"
ROBOT_CATALOG="${ROBOT_CATALOG:-release/tmp/robot-catalog.xml}"
CORE_ONTOLOGY="${CORE_ONTOLOGY:-ontology/dfo-salmon.ttl}"
MODULE_DIR="${MODULE_DIR:-ontology/modules}"
OUT_DIR="${OUT_DIR:-release/tmp/modules}"

if ! command -v java >/dev/null 2>&1 || ! java -version >/dev/null 2>&1; then
  echo "❌ Java is required to run ROBOT module checks." >&2
  exit 1
fi

if [ ! -f "$ROBOT_JAR" ]; then
  echo "❌ ROBOT JAR not found at $ROBOT_JAR (run 'make install-robot')." >&2
  exit 1
fi

if [ ! -f "$CORE_ONTOLOGY" ]; then
  echo "❌ Core ontology not found: $CORE_ONTOLOGY" >&2
  exit 1
fi

ROBOT_CATALOG_ARGS=()
if [ -n "$ROBOT_CATALOG" ] && [ -f "$ROBOT_CATALOG" ]; then
  ROBOT_CATALOG_ARGS=(--catalog "$ROBOT_CATALOG")
fi

mkdir -p "$OUT_DIR"

shopt -s nullglob
modules=("$MODULE_DIR"/*.ttl)
shopt -u nullglob

if [ "${#modules[@]}" -eq 0 ]; then
  echo "❌ No modules found in $MODULE_DIR. This check exists to validate them; an" >&2
  echo "   empty directory means either the modules moved or the path is wrong." >&2
  exit 1
fi

echo "🧩 Checking ${#modules[@]} module(s) against $CORE_ONTOLOGY"

# Baseline: the core import closure on its own. Everything below is measured as
# a delta against this, so a module is judged only on what it adds.
CORE_CLOSURE="$OUT_DIR/core-closure.ttl"
java -jar "$ROBOT_JAR" merge \
  "${ROBOT_CATALOG_ARGS[@]}" \
  --input "$CORE_ONTOLOGY" \
  --collapse-import-closure true \
  --output "$CORE_CLOSURE"

java -jar "$ROBOT_JAR" query \
  --input "$CORE_CLOSURE" \
  --query scripts/sparql/declared-owned-iris.rq "$OUT_DIR/core-declared.tsv"

java -jar "$ROBOT_JAR" query \
  --input "$CORE_CLOSURE" \
  --query scripts/sparql/declared-owned-schema-iris.rq "$OUT_DIR/core-declared-schema.tsv"

java -jar "$ROBOT_JAR" query \
  --input "$CORE_CLOSURE" \
  --query scripts/sparql/retired-owned-iris.rq "$OUT_DIR/core-retired.tsv"

# Write to $2 the terms that the module $1 uses and core has retired.
retired_in_use() {
  java -jar "$ROBOT_JAR" query \
    "${ROBOT_CATALOG_ARGS[@]}" \
    --input "$1" \
    --query scripts/sparql/owned-iris-in-use.rq "$OUT_DIR/$(basename "$1" .ttl)-in-use.tsv"
  LC_ALL=C comm -12 \
    <(tail -n +2 "$OUT_DIR/core-retired.tsv" | LC_ALL=C sort) \
    <(tail -n +2 "$OUT_DIR/$(basename "$1" .ttl)-in-use.tsv" | LC_ALL=C sort) \
    > "$2"
}

retired_in_use scripts/sparql/known-bad/retired-term-in-module.ttl "$OUT_DIR/known-bad-retired.txt"
if ! diff scripts/sparql/known-bad/retired-term-in-module.expected.txt "$OUT_DIR/known-bad-retired.txt"; then
  echo "❌ Retired terms: the check does not report the known-bad module correctly, so its result cannot be trusted" >&2
  exit 1
fi

failures=0

for module in "${modules[@]}"; do
  name="$(basename "$module" .ttl)"
  merged="$OUT_DIR/merged-$name.ttl"

  echo ""
  echo "── $module"

  # Core first: the module imports https://w3id.org/gcdfo/salmon, and the
  # catalog maps that IRI to the working-tree file, so the merge tests this
  # checkout rather than the published artifact.
  java -jar "$ROBOT_JAR" merge \
    "${ROBOT_CATALOG_ARGS[@]}" \
    --input "$CORE_ONTOLOGY" \
    --input "$module" \
    --output "$merged"

  # A1. Minted schema terms — classes and properties only. Must be empty.
  java -jar "$ROBOT_JAR" query \
    --input "$merged" \
    --query scripts/sparql/declared-owned-schema-iris.rq "$OUT_DIR/$name-declared-schema.tsv"

  minted_schema="$OUT_DIR/$name-minted-schema.txt"
  LC_ALL=C comm -13 \
    <(tail -n +2 "$OUT_DIR/core-declared-schema.tsv" | LC_ALL=C sort) \
    <(tail -n +2 "$OUT_DIR/$name-declared-schema.tsv" | LC_ALL=C sort) \
    > "$minted_schema"

  if [ -s "$minted_schema" ]; then
    echo "❌ Minted schema terms: the merge declares gcdfo:/smn: classes or properties core does not (see $minted_schema)"
    sed 's/^/     /' "$minted_schema"
    echo "     Each is a term this module names that core no longer declares."
    echo "     Retarget it at the term core uses, or delete the axiom — do not"
    echo "     re-declare the retired name. See ADR-008. A module may not add a"
    echo "     class or property; core is where schema is declared."
    failures=$((failures + 1))
  else
    echo "✅ Minted schema terms: none (module names no class or property core has retired)"
  fi

  # A2. Minted individuals — allowed only as members of a vocabulary this
  # module declares.
  java -jar "$ROBOT_JAR" query \
    --input "$merged" \
    --query scripts/sparql/declared-owned-iris.rq "$OUT_DIR/$name-declared.tsv"

  java -jar "$ROBOT_JAR" query \
    --input "$merged" \
    --query scripts/sparql/vocabulary-members.rq "$OUT_DIR/$name-vocabulary-members.tsv"

  minted="$OUT_DIR/$name-minted.txt"
  LC_ALL=C comm -13 \
    <(tail -n +2 "$OUT_DIR/core-declared.tsv" | LC_ALL=C sort) \
    <(tail -n +2 "$OUT_DIR/$name-declared.tsv" | LC_ALL=C sort) \
    > "$minted"

  # Anything minted that is not a schema term is an individual.
  minted_individuals="$OUT_DIR/$name-minted-individuals.txt"
  LC_ALL=C comm -13 \
    <(LC_ALL=C sort "$minted_schema") \
    <(LC_ALL=C sort "$minted") \
    > "$minted_individuals"

  stray="$OUT_DIR/$name-stray-individuals.txt"
  LC_ALL=C comm -23 \
    <(LC_ALL=C sort "$minted_individuals") \
    <(tail -n +2 "$OUT_DIR/$name-vocabulary-members.tsv" | LC_ALL=C sort) \
    > "$stray"

  vocabulary_count="$(wc -l < "$minted_individuals" | tr -d ' ')"

  if [ -s "$stray" ]; then
    echo "❌ Stray individuals: the merge declares gcdfo:/smn: individuals that are not vocabulary members (see $stray)"
    sed 's/^/     /' "$stray"
    echo "     A module may add individuals only as skos:Concept members of a"
    echo "     skos:ConceptScheme it declares itself. Anything else is an"
    echo "     addition nothing in this repo checks."
    failures=$((failures + 1))
  elif [ "$vocabulary_count" -gt 0 ]; then
    echo "✅ Minted individuals: $vocabulary_count, all members of a vocabulary this module declares"
  else
    echo "✅ Minted individuals: none"
  fi

  # B. Mapping-strength conflicts.
  conflicts="$OUT_DIR/$name-mapping-conflicts.tsv"
  java -jar "$ROBOT_JAR" query \
    --input "$merged" \
    --query scripts/sparql/conflicting-mapping-strength.rq "$conflicts"

  if [ -s "$conflicts" ]; then
    echo "❌ Mapping-strength conflicts in the merged closure (see $conflicts)"
    tail -n +2 "$conflicts" | sed 's/^/     /'
    echo "     Two skos:*Match predicates on one pair. Match the shared layer's"
    echo "     strength rather than restating it differently."
    failures=$((failures + 1))
  else
    echo "✅ Mapping strength: no pair carries two different skos:*Match predicates"
  fi

  # C. Term kinds.
  if ! ROBOT_JAR="$ROBOT_JAR" ./scripts/check-term-kinds.sh "$merged"; then
    failures=$((failures + 1))
  fi

  # D. Theme coverage — the same query `make theme-coverage` runs over core.
  themes="$OUT_DIR/$name-theme-coverage.tsv"
  java -jar "$ROBOT_JAR" query \
    --input "$merged" \
    --query scripts/sparql/theme-coverage.rq "$themes"

  if [ -s "$themes" ]; then
    echo "❌ Theme coverage: the merged closure has gcdfo: terms with a theme problem (see $themes)"
    tail -n +2 "$themes" | head -n 20 | sed 's/^/     /'
    echo "     Same rule as core: every gcdfo: class, property, concept and"
    echo "     scheme carries 1-3 gcdfo:theme values drawn from gcdfo:ThemeScheme."
    failures=$((failures + 1))
  else
    echo "✅ Theme coverage: clean over the merged closure"
  fi

  # E. No skos:*Match on an OWL class.
  class_matches="$OUT_DIR/$name-class-matches.tsv"
  java -jar "$ROBOT_JAR" query \
    --input "$merged" \
    --query scripts/sparql/skos-match-on-owl-classes.rq "$class_matches"

  if [ -s "$class_matches" ]; then
    echo "❌ skos:*Match on OWL classes in the merged closure (see $class_matches)"
    tail -n +2 "$class_matches" | sed 's/^/     /'
    echo "     Use rdfs:seeAlso, or rdfs:subClassOf / owl:equivalentClass when confirmed."
    failures=$((failures + 1))
  else
    echo "✅ Class links: no skos:*Match on an OWL class"
  fi

  # F. Retired terms.
  retired="$OUT_DIR/$name-retired.txt"
  retired_in_use "$module" "$retired"
  if [ -s "$retired" ]; then
    echo "❌ Retired terms: the module uses gcdfo:/smn: terms that core marks owl:deprecated (see $retired)"
    sed 's/^/     /' "$retired"
    echo "     Use the term that dcterms:isReplacedBy or rdfs:seeAlso names in"
    echo "     ontology/dfo-salmon.ttl or smn, or delete the statement. See ADR-008."
    failures=$((failures + 1))
  else
    echo "✅ Retired terms: none in use"
  fi

  # G. Labels and definitions.
  bare="$OUT_DIR/$name-missing-label-or-definition.tsv"
  terms_file="$OUT_DIR/$name-gcdfo-term-count.tsv"
  java -jar "$ROBOT_JAR" query \
    --input "$merged" \
    --query scripts/sparql/missing-label-or-definition.rq "$bare" \
    --query scripts/sparql/gcdfo-term-count.rq "$terms_file"
  terms="$(tail -n 1 "$terms_file")"

  if [ "$terms" -eq 0 ]; then
    echo "❌ Labels and definitions: the merged closure has no gcdfo: term to judge"
    failures=$((failures + 1))
  elif [ -s "$bare" ]; then
    echo "❌ Labels and definitions: the merged closure has gcdfo: terms with a wrong label or definition (see $bare)"
    tail -n +2 "$bare" | head -n 20 | sed 's/^/     /'
    echo "     Same rule as core: a class or property has rdfs:label and iao:0000115, a"
    echo "     concept or scheme has skos:prefLabel and skos:definition, each with a language."
    failures=$((failures + 1))
  else
    echo "✅ Labels and definitions: each of the $terms gcdfo: terms has both"
  fi
done

echo ""
if [ "$failures" -gt 0 ]; then
  echo "❌ Module checks found $failures problem(s)."
  exit 1
fi

echo "✅ All module checks passed."
