#!/usr/bin/env bash
# One IRI, one kind: fail if a term is a class or property and also a SKOS
# concept or scheme (docs/CONVENTIONS.md, "Punning Policy").
# Usage: check-term-kinds.sh [ontology.ttl]
#
# Conflicts that were in core when the check arrived are listed in
# scripts/sparql/term-kind-conflicts.known.tsv. The result must equal that list:
# a new conflict fails, and so does a fixed one until its line is deleted.
#
# This replaced the ELK consistency gate. Core and smn declare no disjointness,
# so ELK had nothing that could clash and passed every input. Add a reasoner
# gate again only when core or smn declares disjoint classes or properties.
#
# The query runs on a known-bad file first, so a green result means that the
# check can still fail.

set -euo pipefail

ONTOLOGY_FILE="${1:-ontology/dfo-salmon.ttl}"
ROBOT_JAR="${ROBOT_JAR:-tools/robot.jar}"
ROBOT_CATALOG="${ROBOT_CATALOG:-}"
OUT_DIR="release/tmp"
QUERY="scripts/sparql/term-kind-conflicts.rq"
KNOWN="scripts/sparql/term-kind-conflicts.known.tsv"
KNOWN_BAD="scripts/sparql/known-bad/term-kind-conflicts.ttl"
EXPECTED="scripts/sparql/known-bad/term-kind-conflicts.expected.tsv"

ROBOT_CATALOG_ARGS=()
if [ -n "$ROBOT_CATALOG" ] && [ -f "$ROBOT_CATALOG" ]; then
  ROBOT_CATALOG_ARGS=(--catalog "$ROBOT_CATALOG")
fi

mkdir -p "$OUT_DIR"
# A directory per run, so that parallel runs cannot read each other's results.
# It stays after a failure, because the messages below point at it.
run_dir="$(mktemp -d "$OUT_DIR/term-kinds.XXXXXX")"
known_bad_out="$run_dir/known-bad.tsv"
out="$run_dir/$(basename "$ONTOLOGY_FILE" .ttl).tsv"

java -jar "$ROBOT_JAR" query --input "$KNOWN_BAD" --query "$QUERY" "$known_bad_out"
if ! diff "$EXPECTED" "$known_bad_out"; then
  echo "❌ Term kinds: the check does not report the known-bad file correctly, so its result cannot be trusted (see $known_bad_out)" >&2
  exit 1
fi

java -jar "$ROBOT_JAR" query ${ROBOT_CATALOG_ARGS[@]+"${ROBOT_CATALOG_ARGS[@]}"} \
  --input "$ONTOLOGY_FILE" --query "$QUERY" "$out"

if ! diff <(tail -n +2 "$KNOWN") <(tail -n +2 "$out"); then
  echo "❌ Term kinds: $ONTOLOGY_FILE differs from the known conflicts (see $out)"
  echo "     '>' is a new conflict: make the term a class or property, or a SKOS concept, not both."
  echo "     '<' is a conflict that is now fixed: delete its line from $KNOWN."
  exit 1
fi

rm -rf "$run_dir"
known_count="$(tail -n +2 "$KNOWN" | wc -l | tr -d ' ')"
echo "✅ Term kinds: no new IRI is both a class or property and a SKOS concept or scheme in $ONTOLOGY_FILE ($known_count known conflicts still open)"
