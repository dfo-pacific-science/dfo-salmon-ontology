#!/usr/bin/env bash
# Execute every competency-question query, one file at a time, and fail on
# any query that does not parse, does not run, finds nothing, or does not give
# its stored answer.
#
# Usage: scripts/run-competency-questions.sh [QUERY_DIR]
#   QUERY_DIR     default ontology/sparql/competency (one SELECT per .rq file,
#                 every prefix declared in the file), each with its answer in
#                 a .expected.tsv file of the same name
#   ONTOLOGY_FILE default ontology/dfo-salmon.ttl
#   DATA_FILE     default ontology/examples/sample-survey-data.ttl
#   ROBOT_JAR, ROBOT_CATALOG as in the other ROBOT scripts
#
# Why one file per query: a .rq file is a single SPARQL request. The shipped
# ontology/sparql/example-competency-questions.rq held three SELECTs, so
# ROBOT (and every other engine) rejected it with a parse error, and the
# competency questions that docs/attic/ADR-2025.md presents as a quality gate had never
# once been executed. This runner executes each query separately against
# the ontology merged with the example data and reports a row count per
# query. A parse error, an undeclared prefix or a ROBOT failure fails the
# run. `make validation-selftest` proves that by pointing this script at
# tests/fixtures/sparql/.
#
# A query that returns no rows fails too. A query that names a term nobody
# declares parses and runs, and matches nothing: until December 2026 that was
# true of all three shipped queries. The example data must hold at least one
# answer to every question here.
#
# The answer must be the stored one. Until 2026-12-25 any row was enough, so
# question 1 still passed when one of its three zones left the list. The .expected.tsv
# file holds the rows, sorted, with one column for each variable of the query. A column
# holds the address, or "-" for a label, definition, date or empty cell, so that a text
# edit does not break the check. Rows that are then the same count once, because a label
# in a second language adds a row and not an answer. When a change to the ontology or
# the example data should change an answer, change that file in the same commit.
#
# A row with no address fails, because this script would compare nothing of it. A
# question whose answer is a text or a number needs its own rule here first.

set -euo pipefail

QUERY_DIR="${1:-ontology/sparql/competency}"
ONTOLOGY_FILE="${ONTOLOGY_FILE:-ontology/dfo-salmon.ttl}"
DATA_FILE="${DATA_FILE:-ontology/examples/sample-survey-data.ttl}"
ROBOT_JAR="${ROBOT_JAR:-tools/robot.jar}"
ROBOT_CATALOG="${ROBOT_CATALOG:-release/tmp/robot-catalog.xml}"
OUT_DIR="${OUT_DIR:-release/tmp/competency}"

if ! command -v java >/dev/null 2>&1 || ! java -version >/dev/null 2>&1; then
  echo "❌ Java is required to run ROBOT SPARQL queries." >&2
  exit 1
fi

if [ ! -f "$ROBOT_JAR" ]; then
  echo "❌ ROBOT JAR not found at $ROBOT_JAR (run 'make install-robot')." >&2
  exit 1
fi

for f in "$ONTOLOGY_FILE" "$DATA_FILE"; do
  if [ ! -f "$f" ]; then
    echo "❌ File not found: $f" >&2
    exit 1
  fi
done

if [ ! -d "$QUERY_DIR" ]; then
  echo "❌ Query directory not found: $QUERY_DIR" >&2
  exit 1
fi

shopt -s nullglob
queries=("$QUERY_DIR"/*.rq)
shopt -u nullglob

if [ "${#queries[@]}" -eq 0 ]; then
  echo "❌ No .rq files in $QUERY_DIR. This runner exists to execute them; an" >&2
  echo "   empty directory means either the queries moved or the path is wrong." >&2
  exit 1
fi

ROBOT_CATALOG_ARGS=()
if [ -n "$ROBOT_CATALOG" ] && [ -f "$ROBOT_CATALOG" ]; then
  ROBOT_CATALOG_ARGS=(--catalog "$ROBOT_CATALOG")
  echo "📚 Using ROBOT catalog for import resolution: $ROBOT_CATALOG"
fi

mkdir -p "$OUT_DIR"

# Merge once, with the import closure collapsed so the merged file stands on
# its own and each query below loads it without the catalog.
MERGED="$OUT_DIR/ontology-with-examples.ttl"
java -jar "$ROBOT_JAR" merge \
  "${ROBOT_CATALOG_ARGS[@]}" \
  --input "$ONTOLOGY_FILE" \
  --input "$DATA_FILE" \
  --collapse-import-closure true \
  --output "$MERGED"

# The different rows of a ROBOT result file, sorted, without the header, and with "-"
# for each cell that is not an address.
addresses() {
  awk -F'\t' '
    NR == 1 { columns = NF; next }
    { for (i = 1; i <= columns; i++) printf "%s%s", ($i ~ /^<.*>$/ ? $i : "-"), (i < columns ? FS : "\n") }
  ' "$1" | LC_ALL=C sort -u
}

echo "🔎 Running ${#queries[@]} competency question(s) from $QUERY_DIR"
failures=0

for query in "${queries[@]}"; do
  name="$(basename "$query" .rq)"
  out="$OUT_DIR/$name.tsv"
  rm -f "$out"

  # ROBOT exits non-zero on a parse error (which is what an undeclared
  # prefix is) and on any load or execution failure. Do not swallow it.
  if ! java -jar "$ROBOT_JAR" query \
      --input "$MERGED" \
      --query "$query" "$out" > "$OUT_DIR/$name.log" 2>&1; then
    echo "❌ $name: query failed (see $OUT_DIR/$name.log)"
    grep -v 'JAVA_TOOL_OPTIONS' "$OUT_DIR/$name.log" | head -n 5 | sed 's/^/     /'
    failures=$((failures + 1))
    continue
  fi

  # ROBOT writes no file, or an empty one, when a SELECT has no bindings;
  # otherwise the first line is the header.
  rows=0
  if [ -s "$out" ]; then
    rows=$(( $(wc -l < "$out") - 1 ))
  fi

  expected="${query%.rq}.expected.tsv"
  answer="$OUT_DIR/$name.answer.tsv"
  [ "$rows" -eq 0 ] || addresses "$out" > "$answer"
  if [ "$rows" -eq 0 ]; then
    echo "❌ $name: executed, 0 rows -- the query matches nothing in the ontology or the example data. Check the terms that it names, or add an example that answers it."
    failures=$((failures + 1))
  elif grep -qv '<' "$answer"; then
    echo "❌ $name: executed, $rows row(s), but a row has no address (see $out). This script compares only addresses, so a question whose answer is a text or a number needs its own rule here first."
    failures=$((failures + 1))
  elif [ ! -f "$expected" ]; then
    echo "❌ $name: executed, $rows row(s), but its stored answer $expected does not exist. Read the rows in $out, and copy $answer if they are right."
    failures=$((failures + 1))
  elif ! diff "$expected" "$answer" > "$OUT_DIR/$name.diff"; then
    echo "❌ $name: executed, $rows row(s), but not the stored answer in $expected ('<' is missing, '>' is new):"
    grep '^[<>]' "$OUT_DIR/$name.diff" | sed 's/^/     /'
    failures=$((failures + 1))
  else
    echo "✅ $name: executed, $rows row(s), the stored answer (see $out)"
  fi
done

if [ "$failures" -gt 0 ]; then
  echo "❌ $failures competency question(s) failed to run, found nothing or gave another answer."
  exit 1
fi

echo "✅ All competency questions executed, and each gave its stored answer."
