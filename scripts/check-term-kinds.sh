#!/usr/bin/env bash
# One IRI, one kind: fail if a term is a class or property and also a SKOS
# concept or scheme, or if a property is two kinds of property
# (docs/CONVENTIONS.md, "Punning Policy").
# Usage: check-term-kinds.sh [ontology.ttl]
#
# This replaced the ELK consistency gate. Core and smn declare no disjointness,
# so ELK passed the usual mistakes (10 of 10 that were planted). A reasoner is a
# check again since 2026-12-31 (HermiT, in check-logic.sh), but it still passes the
# mistakes that this check finds.
#
# The query runs on a known-bad file first, so a green result means that the
# check can still fail.

set -euo pipefail

ONTOLOGY_FILE="${1:-ontology/dfo-salmon.ttl}"
ROBOT_JAR="${ROBOT_JAR:-tools/robot.jar}"
ROBOT_CATALOG="${ROBOT_CATALOG:-}"
OUT_DIR="release/tmp"
QUERY="scripts/sparql/term-kind-conflicts.rq"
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

conflicts="$(tail -n +2 "$out")"
if [ -n "$conflicts" ]; then
  echo "❌ Term kinds: $ONTOLOGY_FILE has terms of two kinds (see $out)"
  printf '%s\n' "$conflicts" | sed 's/^/     /'
  echo "     Make each term a class, one kind of property, or a SKOS concept or scheme."
  echo "     The members of a concept use skos:broader, not rdf:type."
  exit 1
fi

rm -rf "$run_dir"
echo "✅ Term kinds: every IRI in $ONTOLOGY_FILE is one kind of term"
