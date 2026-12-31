#!/usr/bin/env bash
# Fail if the ontology, read together with the smn file that the ROBOT catalog
# names, contradicts itself: a class that can have no members, a property that
# can never be used, or one thing in two classes that exclude each other. ROBOT
# runs the ELK reasoner, and writes the ontology with the inferred facts to
# INFERRED_FILE.
# Usage: check-logic.sh [ontology.ttl]
#
# A pass says little about a new term. Neither core nor smn says that two classes
# exclude each other, so ELK passes the usual mistakes. check-term-kinds.sh and
# check-observed-target.sh find two of those. ELK also ignores parts of OWL, such
# as cardinalities. docs/ROBOT_SETUP.md has the list of what was tested.
#
# scripts/validation-selftest.sh proves that this check can fail and that it
# reads smn. Retires if another reasoner that finds more replaces ELK.

set -euo pipefail

ONTOLOGY_FILE="${1:-ontology/dfo-salmon.ttl}"
ROBOT_JAR="${ROBOT_JAR:-tools/robot.jar}"
ROBOT_CATALOG="${ROBOT_CATALOG:-release/tmp/robot-catalog.xml}"
INFERRED_FILE="${INFERRED_FILE:-release/artifacts/elk-inferred.ttl}"

# ROBOT ignores a missing catalog and reads the live smn instead.
[ -f "$ROBOT_CATALOG" ] || { echo "❌ Logic: no ROBOT catalog at $ROBOT_CATALOG; run 'make prepare-import-catalog' first." >&2; exit 1; }

mkdir -p release/tmp "$(dirname "$INFERRED_FILE")"
run_dir="$(mktemp -d release/tmp/logic.XXXXXX)"
trap 'rm -rf "$run_dir"' EXIT

# One ROBOT call, so that the counts are of the files that the reasoner reads.
if ! java -jar "$ROBOT_JAR" query --catalog "$ROBOT_CATALOG" --input "$ONTOLOGY_FILE" \
  --use-graphs true --query scripts/sparql/classes-and-properties-per-file.rq "$run_dir/counts.tsv" \
  reason --reasoner ELK --output "$INFERRED_FILE"; then
  echo "❌ Logic: ELK did not accept $ONTOLOGY_FILE read together with its imports; the ERROR lines above say why."
  echo "     'unsatisfiable: X' means that no thing can be an X. To see which statements"
  echo "     clash, use the 'robot explain' command in docs/ROBOT_SETUP.md."
  exit 1
fi

awk -F'\t' 'NR > 1 { print "     " $2 " classes and " $3 " object properties in " $1; total += $2 + $3 }
  END { exit total == 0 }' "$run_dir/counts.tsv" \
  || { echo "❌ Logic: ELK read no class and no object property in $ONTOLOGY_FILE, so it checked nothing"; exit 1; }
echo "✅ Logic: ELK found no contradiction in $ONTOLOGY_FILE read together with its imports ($INFERRED_FILE has the inferred facts)"
