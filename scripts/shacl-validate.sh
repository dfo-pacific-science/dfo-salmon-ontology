#!/usr/bin/env bash
# Run the SHACL shapes over instance data. Fail on any violation, and fail if a
# shape finds nothing to check.
#
# Usage: scripts/shacl-validate.sh [DATA_FILE]
#   SHAPES_FILE   default ontology/shapes/dfo-salmon-shapes.ttl
#   ONTOLOGY_FILE default ontology/dfo-salmon.ttl (added to the data graph so
#                 that sh:targetClass sees rdfs:subClassOf declared by the
#                 ontology; owl:imports are NOT followed, so no network)
#   DATA_FILE     default ontology/examples/sample-survey-data.ttl
#   REPORT_FILE   default release/tmp/shacl-report.txt
#
# Engine: pyshacl, pinned in scripts/requirements.txt to the newest release
# that resolves against the rdflib pin CI installs (rdflib decides the bytes
# of docs/gcdfo.jsonld, so it cannot float). ROBOT bundles no SHACL engine
# (its jar carries jena-arq, not jena-shacl -- checked 2026-09-10 against
# ROBOT 1.9.8), which is why this gate is Python where every other gate in
# this repo is Java. See docs/adr/012.
#
# No --advanced flag on purpose: the shapes are SHACL core only. A
# SHACL-AF feature (a SPARQL-based target, a rule) is ignored silently by an
# engine that does not implement it, so a shape relying on one can report a
# vacuous pass; the shapes file explains the core-only idiom it uses instead.
#
# A shape whose target class matches no record conforms without checking
# anything, so the records in DATA_FILE are counted for each target class first,
# and zero is a failure. The classes are followed down rdfs:subClassOf, as the
# engine does.
#
# `make validation-selftest` proves this gate rejects
# tests/fixtures/shacl/invalid-survey-data.ttl and nothing-to-check.ttl.

set -euo pipefail

SHAPES_FILE="${SHAPES_FILE:-ontology/shapes/dfo-salmon-shapes.ttl}"
ONTOLOGY_FILE="${ONTOLOGY_FILE:-ontology/dfo-salmon.ttl}"
DATA_FILE="${1:-${DATA_FILE:-ontology/examples/sample-survey-data.ttl}}"
REPORT_FILE="${REPORT_FILE:-release/tmp/shacl-report.txt}"
PYTHON="${PYTHON:-python3}"

for f in "$SHAPES_FILE" "$ONTOLOGY_FILE" "$DATA_FILE"; do
  if [ ! -f "$f" ]; then
    echo "❌ File not found: $f" >&2
    exit 1
  fi
done

if ! "$PYTHON" -c 'import pyshacl' >/dev/null 2>&1; then
  echo "❌ pyshacl is not importable by $PYTHON. Install the pinned deps:" >&2
  echo "   $PYTHON -m pip install -r scripts/requirements.txt" >&2
  exit 1
fi

mkdir -p "$(dirname "$REPORT_FILE")"

echo "🔎 SHACL: $SHAPES_FILE over $DATA_FILE (+ $ONTOLOGY_FILE)"

"$PYTHON" - "$SHAPES_FILE" "$ONTOLOGY_FILE" "$DATA_FILE" <<'PY'
import sys
from rdflib import RDF, RDFS, SH, Graph

shapes = Graph().parse(sys.argv[1], format="turtle")
data = Graph().parse(sys.argv[3], format="turtle")
classes = Graph().parse(sys.argv[2], format="turtle") + data
targets = sorted(set(shapes.objects(None, SH.targetClass)))
empty = not targets
for target in targets:
    kinds = set(classes.transitive_subjects(RDFS.subClassOf, target))
    count = len({s for kind in kinds for s in data.subjects(RDF.type, kind)})
    print(f"   {count} record(s) of {target}")
    empty = empty or count == 0
if empty:
    print("❌ SHACL: a shape has no record to check, so a pass would mean nothing. Check its sh:targetClass and the data.")
    sys.exit(1)
PY

# pyshacl exits 0 when the data conforms and 1 when it does not; anything
# else is a tool failure. Capture the report either way so a failure is
# readable from the file CI uploads, then re-raise the exit code.
set +e
"$PYTHON" -m pyshacl \
  --shacl "$SHAPES_FILE" \
  --ont-graph "$ONTOLOGY_FILE" \
  --format human \
  "$DATA_FILE" > "$REPORT_FILE" 2>&1
STATUS=$?
set -e

case "$STATUS" in
  0)
    echo "✅ SHACL: data conforms (report: $REPORT_FILE)"
    ;;
  1)
    echo "❌ SHACL: data does not conform (report: $REPORT_FILE)"
    sed 's/^/     /' "$REPORT_FILE"
    exit 1
    ;;
  *)
    echo "❌ SHACL: pyshacl failed with exit code $STATUS (see $REPORT_FILE)"
    tail -n 20 "$REPORT_FILE" | sed 's/^/     /'
    exit "$STATUS"
    ;;
esac
