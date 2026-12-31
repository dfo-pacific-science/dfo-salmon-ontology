#!/usr/bin/env bash
# Fail if a class is both an observed value and a target or limit, in the
# ontology merged with the smn file that the ROBOT catalog names.
# Usage: check-observed-target.sh [ontology.ttl]
#
# Until smn 0.0.4, smn put smn:ExploitationRate under targets and limits while
# this ontology put gcdfo:ObservedExploitationRate under it. Each file was clean
# alone, so the check reads both. scripts/validation-selftest.sh proves that it
# can fail. Retires if core or smn declares the two classes disjoint, because
# check-logic.sh then finds the same mistake.

set -euo pipefail

ONTOLOGY_FILE="${1:-ontology/dfo-salmon.ttl}"
ROBOT_JAR="${ROBOT_JAR:-tools/robot.jar}"
ROBOT_CATALOG="${ROBOT_CATALOG:-release/tmp/robot-catalog.xml}"

# ROBOT ignores a missing catalog and reads the live smn instead.
[ -f "$ROBOT_CATALOG" ] || { echo "❌ Observed and target: no ROBOT catalog at $ROBOT_CATALOG; run 'make prepare-import-catalog' first." >&2; exit 1; }

mkdir -p release/tmp
run_dir="$(mktemp -d release/tmp/observed-target.XXXXXX)"
trap 'rm -rf "$run_dir"' EXIT

java -jar "$ROBOT_JAR" merge --catalog "$ROBOT_CATALOG" --input "$ONTOLOGY_FILE" \
  --collapse-import-closure true \
  query --query scripts/sparql/observed-and-target.rq "$run_dir/rows.tsv"

if [ -s "$run_dir/rows.tsv" ]; then
  echo "❌ Observed and target: these classes in $ONTOLOGY_FILE merged with smn are both an observed value and a target or limit:"
  tail -n +2 "$run_dir/rows.tsv" | sed 's/^/     /'
  exit 1
fi
echo "✅ Observed and target: no class in $ONTOLOGY_FILE merged with smn is both"
