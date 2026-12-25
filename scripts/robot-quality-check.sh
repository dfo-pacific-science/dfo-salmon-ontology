#!/bin/bash
# ROBOT Quality Check Script for DFO Salmon Ontology
# This script runs ROBOT with appropriate configuration for our hybrid OWL+SKOS ontology
#
# Usage: make quality-check, which builds the merged file first. The variables
# ONTOLOGY_FILE, MERGED_FILE and REPORT_DIR name other files, for the self-test.
#
# Two reports. ROBOT reports on one file and leaves its imports out, so the first
# report, on ontology/dfo-salmon.ttl, cannot see that smn defines the same class
# or property in other words, or has another one with the same label. The second
# report reads this ontology and smn in one file. Until December 2026 only the
# first one ran, and 12 clashes with smn (24 rows in the report) had to be found
# by hand.
# scripts/validation-selftest.sh proves that the second report can fail.
#
# The second report does not see the labels and definitions that smn gives its
# concepts and concept schemes, because ROBOT does not read skos:prefLabel or
# skos:definition. `make compare-with-smn` finds another definition or label of a
# repeated concept, and warns if a gcdfo term has the label of an smn concept.
#
# smn keeps the parents of a class that it retires (smn CONVENTIONS.md, section 9),
# so that old data is still found. ROBOT refuses that (deprecated_class_reference),
# and this ontology takes such parents away. The second report therefore reads a copy
# of the merged file without the parents that only smn gives to its own retired
# classes. A class of this ontology below a retired smn class is still an error.
#
# The profile. ROBOT's `--profile` REPLACES its default report profile; it
# does not amend it. From 2025 until 2026-09-10 robot-profile.yaml held two
# lines (INFO missing_label, INFO missing_definition), so `--fail-on ERROR`
# ran exactly two checks, both at a level that cannot fail, and the sixteen
# ERROR-level checks in the default profile (duplicate_label,
# illegal_use_of_built_in_vocabulary, label_whitespace, ...) never ran.
# robot-profile.yaml is now the default profile copied out of the pinned
# ROBOT jar with only those two rules downgraded -- missing_label because
# this ontology labels SKOS concepts with skos:prefLabel, which ROBOT does
# not read as a label, and missing_definition because it is WARN by default
# and the repo had already chosen INFO. ROBOT rejects comment lines in a
# profile, so that provenance lives here and in docs/ROBOT_SETUP.md, and
# scripts/validation-selftest.sh (inside `make test`) fails if the file
# ever differs from the default by more than those two lines.

set -e  # Exit on any error

# Configuration
ONTOLOGY_FILE="${ONTOLOGY_FILE:-ontology/dfo-salmon.ttl}"
# This ontology and smn in one file; `make docs-widoco-input` writes it.
MERGED_FILE="${MERGED_FILE:-release/tmp/dfo-salmon-docs-input.ttl}"
PROFILE_FILE="robot-profile.yaml"
REPORT_DIR="${REPORT_DIR:-release/artifacts}"
ROBOT_CATALOG="${ROBOT_CATALOG:-}"
PYTHON="${PYTHON:-python3}"

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
NC='\033[0m' # No Color

# Check if Java is available
if ! command -v java &> /dev/null; then
    echo -e "${RED}❌ Java is not installed or not in PATH${NC}"
    echo "Please install Java to run ROBOT"
    exit 1
fi

# Check if ROBOT JAR exists
if [ ! -f "tools/robot.jar" ]; then
    echo -e "${RED}❌ ROBOT JAR not found at tools/robot.jar${NC}"
    echo "Please download ROBOT and place it at tools/robot.jar"
    exit 1
fi

# Check if the files exist. Without the profile, ROBOT would use its default one.
for file in "$ONTOLOGY_FILE" "$MERGED_FILE" "$PROFILE_FILE"; do
    if [ ! -f "$file" ]; then
        echo -e "${RED}❌ File not found: $file${NC}"
        echo "Run 'make quality-check', which builds the merged file first."
        exit 1
    fi
done
if [ "$ONTOLOGY_FILE" -nt "$MERGED_FILE" ]; then
    echo -e "${RED}❌ $MERGED_FILE is older than $ONTOLOGY_FILE${NC}"
    echo "Run 'make quality-check', which builds the merged file first."
    exit 1
fi

# The ontology repeats some smn terms itself, so the merged file holds smn only if
# it has more smn terms than the ontology has. This also writes the input of the
# second report.
mkdir -p "$REPORT_DIR"
MERGED_INPUT="$REPORT_DIR/robot-quality-with-smn-input.ttl"
"$PYTHON" - "$ONTOLOGY_FILE" "$MERGED_FILE" "$MERGED_INPUT" <<'PY'
import sys
from rdflib import OWL, RDF, RDFS, Graph, URIRef

SMN = "https://w3id.org/smn/"

def smn_terms(graph):
    return {s for s in graph.subjects(RDF.type) if isinstance(s, URIRef) and s.startswith(SMN)}

ontology, both = (Graph().parse(path, format="turtle") for path in sys.argv[1:3])
alone, merged = len(smn_terms(ontology)), len(smn_terms(both))
counts = f"{sys.argv[1]} holds {alone} smn terms and {sys.argv[2]} holds {merged}"
if merged <= alone:
    print(f"❌ {counts}: smn is not in the merged file.")
    sys.exit(1)
print(f"📏 {counts}")

retired = [term for term in smn_terms(both) if any(value.toPython() is True for value in both.objects(term, OWL.deprecated))]
parents = [
    (term, RDFS.subClassOf, parent)
    for term in retired
    for parent in both.objects(term, RDFS.subClassOf)
    if isinstance(parent, URIRef) and (term, RDFS.subClassOf, parent) not in ontology
]
for statement in parents:
    both.remove(statement)
both.serialize(sys.argv[3], format="turtle")
print(f"📏 smn has retired {len(retired)} terms; the second report leaves out {len(parents)} parents that smn keeps for them")
PY

CATALOG_ARGS=()
if [ -n "$ROBOT_CATALOG" ] && [ -f "$ROBOT_CATALOG" ]; then
    CATALOG_ARGS=(--catalog "$ROBOT_CATALOG")
    echo "📚 Using ROBOT catalog for import resolution: $ROBOT_CATALOG"
fi

# Run one report with the custom profile. An ERROR-level violation fails the
# build; INFO and WARN do not. The HTML report is for reading; the log only
# carries counts, so after a failure the report runs again as TSV to print the
# failing rows.
#
# Call this only as `run_report ... || ...`. That suspends `set -e` inside, which
# would otherwise end the script at the ROBOT call, before it says what failed.
run_report() {
    local input="$1" what="$2" report="$REPORT_DIR/$3" log="$REPORT_DIR/$4" status=0
    local tsv="${report%.html}.tsv"

    echo ""
    echo "🔍 ROBOT report on $what"
    echo "📁 File: $input"
    java -jar tools/robot.jar report \
        "${CATALOG_ARGS[@]}" \
        --input "$input" \
        --profile "$PROFILE_FILE" \
        --fail-on ERROR \
        --output "$report" \
        > "$log" 2>&1 || status=$?
    echo "📊 Report: $report"
    echo "📝 Log file: $log"

    if [ "$status" -gt 1 ] || ! grep -qE "^(ERROR: |No violations found)" "$log"; then
        echo -e "${RED}❌ ROBOT did not finish the report on $what (exit code $status)${NC}"
        echo "🔍 Last 20 lines of log:"
        tail -20 "$log"
        return 1
    fi

    grep -E "^(ERROR|WARN|INFO): " "$log"
    if [ "$status" -eq 0 ]; then
        echo -e "${GREEN}✅ No ERROR-level violations in $what${NC}"
        return 0
    fi

    echo -e "${RED}❌ ROBOT found ERROR-level violations in $what${NC}"
    java -jar tools/robot.jar report \
        "${CATALOG_ARGS[@]}" \
        --input "$input" \
        --profile "$PROFILE_FILE" \
        --fail-on none \
        --format TSV \
        --output "$tsv" > /dev/null 2>&1
    echo "   Failing rows ($tsv):"
    awk -F'\t' 'NR > 1 && $1 == "ERROR"' "$tsv" | sed 's/^/   /'
    return 1
}

failures=0
run_report "$ONTOLOGY_FILE" "this ontology alone" \
    robot-quality-report.html robot-quality-check.log || failures=$((failures + 1))
run_report "$MERGED_INPUT" "this ontology together with smn" \
    robot-quality-report-with-smn.html robot-quality-check-with-smn.log || failures=$((failures + 1))

echo ""
if [ "$failures" -gt 0 ]; then
    echo -e "${RED}❌ ROBOT quality check: $failures of 2 reports failed${NC}"
    echo "   A clash with smn: smn owns its terms, so correct the copy in this ontology, or change smn first."
    exit 1
fi
echo -e "${GREEN}✅ ROBOT quality check: both reports passed${NC}"
echo ""
echo "🎯 Expected non-failing rows (INFO/WARN never fail the build):"
echo "   • missing_label at INFO: SKOS concepts labelled with skos:prefLabel, which ROBOT does not read"
echo "   • missing_definition at INFO: definitions carried in properties ROBOT does not read"
echo "   • annotation_whitespace, missing_obsolete_label at WARN: see docs/ROBOT_SETUP.md"
echo ""
echo "📚 See docs/ROBOT_SETUP.md for the profile's provenance and the current baseline"
