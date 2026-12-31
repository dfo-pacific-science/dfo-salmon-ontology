#!/usr/bin/env bash
# Fail if the HermiT reasoner finds a contradiction in the ontology, read together
# with the smn file that the ROBOT catalog names: a class that can have no
# members, an object property that can never be used, or one thing in two classes
# that exclude each other. ROBOT runs HermiT. If the check passes, it writes the
# ontology with the inferred facts to INFERRED_FILE.
# Usage: check-logic.sh [ontology.ttl]
#
# A pass says little about a new term. Neither core nor smn says that two classes
# exclude each other, so HermiT passes the usual mistakes. check-term-kinds.sh and
# check-observed-target.sh find two of those. ROBOT also says nothing about a
# datatype property that can never be used, and HermiT does not read the datatypes
# xsd:date and xsd:gYear. docs/ROBOT_SETUP.md has the list of what was tested.
#
# scripts/validation-selftest.sh proves that this check can fail and that it
# reads smn. Not ELK, which is as fast here and finds less. Retires if another
# reasoner that finds more replaces HermiT.

set -euo pipefail

ONTOLOGY_FILE="${1:-ontology/dfo-salmon.ttl}"
ROBOT_JAR="${ROBOT_JAR:-tools/robot.jar}"
ROBOT_CATALOG="${ROBOT_CATALOG:-release/tmp/robot-catalog.xml}"
INFERRED_FILE="${INFERRED_FILE:-release/artifacts/hermit-inferred.ttl}"

[ -f "$ROBOT_JAR" ] || { echo "❌ Logic: no ROBOT at $ROBOT_JAR; run 'make install-robot' first." >&2; exit 1; }
# ROBOT says nothing about a missing catalog.
[ -f "$ROBOT_CATALOG" ] || { echo "❌ Logic: no ROBOT catalog at $ROBOT_CATALOG; run 'make prepare-import-catalog' first." >&2; exit 1; }

mkdir -p release/tmp "$(dirname "$INFERRED_FILE")"
run_dir="$(mktemp -d release/tmp/logic.XXXXXX)"
trap 'rm -rf "$run_dir"' EXIT

# ROBOT would get an import that the catalog does not name from the web, so all its connections
# go to a proxy on a port where nothing listens. The empty values are for a computer that names
# its own proxy in JAVA_TOOL_OPTIONS: Java would use that one first.
no_web=(-DsocksProxyHost=127.0.0.1 -DsocksProxyPort=9 -Dhttp.proxyHost= -Dhttps.proxyHost= -DproxyHost= -Dhttp.nonProxyHosts=)

# One ROBOT call, so that the counts are of the files that the reasoner reads.
if ! java "${no_web[@]}" -jar "$ROBOT_JAR" query --catalog "$ROBOT_CATALOG" --input "$ONTOLOGY_FILE" \
  --use-graphs true --query scripts/sparql/classes-and-properties-per-file.rq "$run_dir/counts.tsv" \
  reason --reasoner HermiT --output "$run_dir/inferred.ttl" 2>&1 | tee "$run_dir/robot.log"; then
  if ! grep -qE 'ReasonerHelper - .*(unsatisfiable|The ontology is inconsistent)' "$run_dir/robot.log"; then
    echo "❌ Logic: ROBOT stopped before HermiT had an answer for $ONTOLOGY_FILE; the lines above say why."
    echo "     'Connection refused' means that $ROBOT_CATALOG does not name that import, or names a web address for it. This check reads nothing from the web."
    exit 1
  fi
  echo "❌ Logic: HermiT found a contradiction in $ONTOLOGY_FILE read together with its imports; the ERROR lines above say where."
  echo "     'unsatisfiable: X' means that no thing can be an X. To see which statements"
  echo "     clash, use the 'robot explain' commands in docs/ROBOT_SETUP.md. They find"
  echo "     nothing for 'unsatisfiable property: X': look for two domains or two ranges of X,"
  echo "     or of its parent properties, that exclude each other, or for one that is owl:Nothing."
  exit 1
fi

awk -F'\t' 'NR > 1 { print "     " $2 " classes and " $3 " object properties declared or used in " $1; if ($2 + $3 == 0) empty = 1 }
  END { exit empty }' "$run_dir/counts.tsv" \
  || { echo "❌ Logic: HermiT read no class and no object property in $ONTOLOGY_FILE or in a file that it imports, so it checked nothing there"; exit 1; }
# ROBOT reads smn only because the ontology imports it, and says nothing when that line is gone.
# Two files, because the ontology must not take the name of smn: then ROBOT reads only the one.
{ grep -q $'^<https://w3id.org/smn>\t' "$run_dir/counts.tsv" && [ "$(wc -l < "$run_dir/counts.tsv")" -gt 2 ]; } \
  || { echo "❌ Logic: HermiT did not read smn beside it, so a statement that contradicts smn would pass. $ONTOLOGY_FILE must have 'owl:imports <https://w3id.org/smn>', and the smn file must have that name."; exit 1; }
# Only now, so that a run that failed does not replace the file of an earlier one.
mv "$run_dir/inferred.ttl" "$INFERRED_FILE"
echo "✅ Logic: HermiT found no contradiction in $ONTOLOGY_FILE read together with its imports ($INFERRED_FILE has the inferred facts)"
