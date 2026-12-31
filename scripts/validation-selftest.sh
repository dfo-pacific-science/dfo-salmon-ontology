#!/usr/bin/env bash
# Prove that each validation gate can still fail.
#
# A gate that has never been shown to fail is indistinguishable from one
# that cannot. This repo shipped three such gates (docs/tech-debt.md,
# 2026-08-16, records a fourth): SHACL shapes bound to a namespace no
# subject used, a competency-question file no engine could parse, and a
# ROBOT profile that replaced the default profile with two INFO rules so
# `--fail-on ERROR` had nothing to fail on. Each passed for months.
#
# This script points each gate at a fixture under tests/fixtures/ that is
# broken on purpose, and asserts (a) the gate exits non-zero and (b) the
# failure is the one the fixture was written to provoke -- not an
# incidental one. It runs inside `make test`, so a change that makes a
# gate vacuous again fails CI instead of waiting for a reader to notice.
#
# Each check states what would retire it.
#
#   1. SHACL. scripts/shacl-validate.sh over tests/fixtures/shacl/
#      invalid-survey-data.ttl must fail, and must report exactly the
#      violations that the fixture documents, so also not the correct control
#      record. It must also refuse nothing-to-check.ttl, whose one record no
#      shape targets, and the example data when a shape targets a class that no
#      record has. It must pass correct-surveys.ttl. Retires with the shapes
#      file.
#   2. Queries. scripts/run-competency-questions.sh must fail over
#      tests/fixtures/sparql/ (an undeclared prefix, which is a parse error),
#      over tests/fixtures/sparql-no-rows/ (a query that finds nothing) and over
#      tests/fixtures/sparql-wrong-answer/ (a row of the stored answer that the
#      query does not find, beside a unit with two labels, which is correct; an
#      address in another column; and an answer that is a number). Every query in
#      scripts/run-sparql-lint.sh must report its own violation in
#      tests/fixtures/robot/lint-violations.ttl, and the year-basis query must
#      report no more than its two. Retires with the runners.
#   3. ROBOT report. `robot report --profile robot-profile.yaml --fail-on
#      ERROR` over tests/fixtures/robot/duplicate-label.ttl must exit 1 with
#      duplicate_label as its only ERROR rule -- a rule the pre-2026-09-10
#      profile did not run at all. Retires if ROBOT gains a native way to
#      amend the default profile.
#   4. Profile provenance. robot-profile.yaml must be ROBOT's own default
#      profile (report_profile.txt inside tools/robot.jar) with exactly two
#      rules downgraded: missing_label and missing_definition, both to INFO.
#      Any other difference -- a rule dropped, a level changed, a ROBOT
#      upgrade that changed the default -- fails here with the diff, so the
#      profile cannot quietly become a replacement again. Retires with
#      check 3; the same ROBOT feature would make both moot.
#   5. Observed and target. scripts/check-observed-target.sh over
#      tests/fixtures/robot/observed-and-target.ttl must fail and must name
#      ex:Bad only. The fixture is wrong only together with smn, so this also
#      proves that the check loads smn. Retires with that check.
#   6. Published modules. scripts/verify_published_modules.py over
#      tests/fixtures/modules/ must fail, and must name the concept that no
#      published file holds, and the module that has no file. It must not name
#      gcdfo:ConservationUnit, which docs/gcdfo.ttl holds. It must also refuse a
#      page that this script makes, with an entry for each term of docs/gcdfo.ttl
#      except gcdfo:theme, and the page in tests/fixtures/module-page/, which has no
#      entry for its list. A comment or a data-id is not an entry, and an id in
#      single quotes is one. Retires with that check.
#   7. Version header. scripts/verify_version_header.py must reject each of
#      five folders in tests/fixtures/version/ for its own reason: a file that
#      changed after the release that it claims to be, a release that has no
#      snapshot, a development version with a version IRI, one that is not higher
#      than the last release, and one that is higher than the last release but not
#      higher than 0.0.999.
#      Retires with that check.
#   8. ROBOT report with smn. scripts/robot-quality-check.sh over
#      tests/fixtures/robot/clash-with-smn.ttl must pass its first report, on
#      the file alone, and fail its second, on the file merged with smn, with
#      exactly the two clashes of the fixture. It must also refuse a merged file
#      that does not hold smn. Over retired-smn-parent.ttl it must report the class
#      below a retired smn class, and not the parent that smn gives its own retired
#      class. Retires with that check.
#   9. Rows of single queries. Check 2 only asks that each lint query reports
#      something. scripts/sparql/missing-label-or-definition.rq must report the
#      nine wrong gcdfo:Lint* terms of lint-violations.ttl (a missing, empty or
#      untagged text, an address, the properties of another kind, two definitions
#      in one property or in both), and not the complete one, which has a label in
#      two languages and the same definition in both properties.
#      scripts/sparql/theme-coverage.rq must report exactly three of the nine terms
#      of tests/fixtures/robot/theme-violations.ttl.
#      Retires with the queries.
#  10. Modules. scripts/check-modules.sh over tests/fixtures/check-modules/ must
#      find exactly the three faults of its module: a class that core and smn do
#      not declare, a pair with two match strengths, and a concept with no
#      definition. Retires with that check.
#  11. Declared terms. scripts/check_declared_terms.py over tests/fixtures/
#      declared-terms/wrong-prefix.ttl must fail with exactly its one fault and the
#      name of the file. It and scripts/run-sparql-lint.sh over nothing-to-judge.ttl
#      must fail and say that they judged no term. Retires with those checks.
#  12. Comparison with smn. scripts/compare_with_smn.py must report exactly the
#      faults of different-match.sssom.tsv and of different-copy.ttl in
#      tests/fixtures/compare-with-smn/. It must refuse a list of known differences
#      whose only fault is a line that is out of date, and a list with a line that
#      has no reason or no end. It must accept the correct files of that folder,
#      with one warning for two terms that have the same label, and must refuse
#      files that give it nothing to compare. Retires with that check.
#  13. One comment in the diagram. scripts/normalize_webvowl_json.py must write
#      the same file for two builds that took different comments of one class of
#      tests/fixtures/webvowl/two-comments.ttl. Retires if OWL2VOWL takes the
#      comments of a term in a fixed order.

set -euo pipefail

ROBOT_JAR="${ROBOT_JAR:-tools/robot.jar}"
ROBOT_CATALOG="${ROBOT_CATALOG:-release/tmp/robot-catalog.xml}"
PROFILE_FILE="${PROFILE_FILE:-robot-profile.yaml}"
PYTHON="${PYTHON:-python3}"
FIXTURES="${FIXTURES:-tests/fixtures}"
OUT_DIR="release/tmp/selftest"

if [ ! -f "$ROBOT_JAR" ]; then
  echo "❌ ROBOT JAR not found at $ROBOT_JAR (run 'make install-robot')." >&2
  exit 1
fi

mkdir -p "$OUT_DIR"
failures=0

fail() {
  echo "❌ $1"
  failures=$((failures + 1))
}

echo "🧪 Validation self-test: every gate must fail on its broken fixture"

# ---------------------------------------------------------------- 1. SHACL
echo ""
echo "── SHACL gate vs $FIXTURES/shacl/invalid-survey-data.ttl"
shacl_report="$OUT_DIR/shacl-invalid-report.txt"
if REPORT_FILE="$shacl_report" ./scripts/shacl-validate.sh "$FIXTURES/shacl/invalid-survey-data.ttl" > "$OUT_DIR/shacl-invalid.log" 2>&1; then
  fail "SHACL gate PASSED the invalid fixture (see $OUT_DIR/shacl-invalid.log). The shapes are vacuous."
else
  echo "✅ SHACL gate rejected the invalid fixture"
  # The report must hold the violations that the fixture documents, and no other.
  reported="$(awk '/^\tFocus Node: /{node=$3} /^\tMessage: /{sub(/^\tMessage: /, ""); sub(/:.*/, ""); print node " | " $0}' "$shacl_report" | LC_ALL=C sort)"
  expected="$(printf '%s\n' \
    "ex:FactorAsMethod | Survey must specify an estimate method" \
    "ex:NoMethod | Survey must specify an enumeration method" \
    "ex:NoMethod | Survey must specify an estimate method" \
    "ex:OnlyEstimateMethod | Survey must specify an enumeration method" \
    "ex:StatusMethodAsEstimate | Survey must specify an estimate method" \
    "ex:TwoEnumerationMethods | Survey must specify an estimate method" | LC_ALL=C sort)"
  if [ "$reported" = "$expected" ]; then
    echo "✅ SHACL report holds exactly the $(printf '%s\n' "$expected" | wc -l | tr -d ' ') documented violations, and does not name ControlAerial"
  else
    fail "SHACL report does not hold exactly the documented violations (see $shacl_report). It holds:"
    printf '%s\n' "$reported" | sed 's/^/     /'
  fi
fi

if REPORT_FILE="$OUT_DIR/shacl-nothing-report.txt" ./scripts/shacl-validate.sh "$FIXTURES/shacl/nothing-to-check.ttl" > "$OUT_DIR/shacl-nothing.log" 2>&1; then
  fail "SHACL gate PASSED a file in which no shape has a record to check (see $OUT_DIR/shacl-nothing.log)"
elif grep -qF "no shape has a record to check" "$OUT_DIR/shacl-nothing.log"; then
  echo "✅ SHACL gate refused a file in which no shape has a record to check"
else
  fail "SHACL gate failed on nothing-to-check.ttl, but not because the shapes had nothing to check (see $OUT_DIR/shacl-nothing.log)"
fi

# The real shapes and one more, whose target class no record has, over the real
# example data.
misnamed_shapes="$OUT_DIR/misnamed-target-shapes.ttl"
{ cat ontology/shapes/dfo-salmon-shapes.ttl; echo ':MisnamedShape a sh:NodeShape ; sh:targetClass smn:NoSuchEstimate .'; } > "$misnamed_shapes"
if SHAPES_FILE="$misnamed_shapes" REPORT_FILE="$OUT_DIR/shacl-misnamed-report.txt" ./scripts/shacl-validate.sh > "$OUT_DIR/shacl-misnamed.log" 2>&1; then
  fail "SHACL gate PASSED the example data although one shape has no record to check (see $OUT_DIR/shacl-misnamed.log)"
elif grep -qF "a shape has no record to check in the example data" "$OUT_DIR/shacl-misnamed.log"; then
  echo "✅ SHACL gate refused the example data when one shape has no record to check"
else
  fail "SHACL gate failed on the misnamed target class, but not because a shape had nothing to check (see $OUT_DIR/shacl-misnamed.log)"
fi

if REPORT_FILE="$OUT_DIR/shacl-correct-report.txt" ./scripts/shacl-validate.sh "$FIXTURES/shacl/correct-surveys.ttl" > "$OUT_DIR/shacl-correct.log" 2>&1; then
  echo "✅ SHACL gate passed a correct file"
else
  fail "SHACL gate refused a correct file (see $OUT_DIR/shacl-correct.log)"
fi

# --------------------------------------------------- 2. Queries
echo ""
echo "── Competency-question runner vs $FIXTURES/sparql/"
if OUT_DIR="$OUT_DIR/competency" ./scripts/run-competency-questions.sh "$FIXTURES/sparql" > "$OUT_DIR/competency-invalid.log" 2>&1; then
  fail "Competency runner PASSED a query with an undeclared prefix (see $OUT_DIR/competency-invalid.log). Parse errors are being swallowed."
else
  if grep -q "undeclared-prefix: query failed" "$OUT_DIR/competency-invalid.log"; then
    echo "✅ Competency runner rejected the unparseable query"
  else
    fail "Competency runner failed, but not on the fixture query (see $OUT_DIR/competency-invalid.log)"
  fi
fi

if OUT_DIR="$OUT_DIR/competency-no-rows" ./scripts/run-competency-questions.sh "$FIXTURES/sparql-no-rows" > "$OUT_DIR/competency-no-rows.log" 2>&1; then
  fail "Competency runner PASSED a query that finds nothing (see $OUT_DIR/competency-no-rows.log)"
elif grep -q "no-answer: executed, 0 rows" "$OUT_DIR/competency-no-rows.log"; then
  echo "✅ Competency runner refused the query that finds nothing"
else
  fail "Competency runner failed, but not because the query found nothing (see $OUT_DIR/competency-no-rows.log)"
fi

wrong_log="$OUT_DIR/competency-wrong-answer.log"
if OUT_DIR="$OUT_DIR/competency-wrong-answer" ./scripts/run-competency-questions.sh "$FIXTURES/sparql-wrong-answer" > "$wrong_log" 2>&1; then
  fail "Competency runner PASSED a query that does not give its stored answer (see $wrong_log)"
elif [ "$(grep -oE '^❌ [a-z-]+: executed, [0-9]+ row\(s\), but (a row has no address|not the stored answer)|^     [<>].*' "$wrong_log")" = '❌ number: executed, 1 row(s), but a row has no address
❌ shifted-column: executed, 1 row(s), but not the stored answer
     < <https://example.org/one>
     > -	<https://example.org/one>
❌ wrong-answer: executed, 3 row(s), but not the stored answer
     < <https://w3id.org/gcdfo/salmon#NoSuchUnit>	-' ]; then
  echo "✅ Competency runner refused a missing row, an address in another column and an answer that is a number, and named only these"
else
  fail "Competency runner failed, but not on the three faults of the stored answers alone (see $wrong_log)"
fi

lint_log="$OUT_DIR/lint-violations.log"
lint_count="$(grep -c '^  "scripts/sparql/.*\.rq|' scripts/run-sparql-lint.sh)"
if OUT_DIR="$OUT_DIR/lint" ./scripts/run-sparql-lint.sh "$FIXTURES/robot/lint-violations.ttl" > "$lint_log" 2>&1; then
  fail "The lint queries PASSED the file of violations (see $lint_log)"
elif [ "$lint_count" -gt 0 ] && [ "$(grep -c '^❌ .* failed (see ' "$lint_log")" -eq "$lint_count" ]; then
  echo "✅ Each of the $lint_count lint queries reported its violation"
else
  fail "Not every lint query reported its violation in $FIXTURES/robot/lint-violations.ttl (see $lint_log)"
fi

year_basis_tsv="$OUT_DIR/lint/missing-year-basis.tsv"
if [ "$(grep -o 'lint-violations#[A-Za-z]*' "$year_basis_tsv" | sort -u | tr '\n' ' ')" = "lint-violations#RateNoBasis lint-violations#RateOldBasis " ]; then
  echo "✅ The year-basis query refused smn:Stock and the retired gcdfo:ReturnYear, and accepted smn:ReturnYearBasis"
else
  fail "The year-basis query did not report exactly ex:RateNoBasis and ex:RateOldBasis (see $year_basis_tsv)"
fi

# ------------------------------------------------------ 3. ROBOT report
echo ""
echo "── ROBOT report gate vs $FIXTURES/robot/duplicate-label.ttl"
robot_tsv="$OUT_DIR/robot-duplicate-label.tsv"
rm -f "$robot_tsv"
set +e
java -jar "$ROBOT_JAR" report \
  --input "$FIXTURES/robot/duplicate-label.ttl" \
  --profile "$PROFILE_FILE" \
  --fail-on ERROR \
  --format TSV \
  --output "$robot_tsv" > "$OUT_DIR/robot-duplicate-label.log" 2>&1
robot_status=$?
set -e
if [ "$robot_status" -eq 0 ]; then
  fail "ROBOT report PASSED the duplicate-label fixture with $PROFILE_FILE. The profile is not running duplicate_label at ERROR."
elif [ "$robot_status" -ne 1 ]; then
  fail "ROBOT report exited $robot_status on the fixture, which is a tool failure rather than a report failure (see $OUT_DIR/robot-duplicate-label.log)"
else
  error_rules="$(awk -F'\t' 'NR > 1 && $1 == "ERROR" { print $2 }' "$robot_tsv" | sort -u | tr '\n' ' ')"
  if [ "$error_rules" = "duplicate_label " ]; then
    echo "✅ ROBOT report failed the fixture, and only on duplicate_label (a rule the two-line profile never ran)"
  else
    fail "ROBOT report failed the fixture, but the ERROR rules were '${error_rules:-none}' rather than exactly duplicate_label (see $robot_tsv)"
  fi
fi

# ------------------------------------------------- 4. Profile provenance
echo ""
echo "── $PROFILE_FILE is ROBOT's default profile with two documented downgrades"
default_profile="$OUT_DIR/robot-default-profile.txt"
"$PYTHON" - "$ROBOT_JAR" "$default_profile" <<'PY'
import sys, zipfile
jar, out = sys.argv[1], sys.argv[2]
text = zipfile.ZipFile(jar).read("report_profile.txt").decode()
with open(out, "w") as fh:
    fh.write(text if text.endswith("\n") else text + "\n")
PY
# Line-number-independent diff: one line per removed (-) or added (+) rule.
# Plain `diff` plus sed, because macOS diff has no --old-line-format.
actual_diff="$(diff "$default_profile" "$PROFILE_FILE" | sed -n -e 's/^< /-/p' -e 's/^> /+/p' | LC_ALL=C sort || true)"
expected_diff="$(printf '%s\n' \
  $'+INFO\tmissing_definition' \
  $'+INFO\tmissing_label' \
  $'-ERROR\tmissing_label' \
  $'-WARN\tmissing_definition' | LC_ALL=C sort)"
if [ "$actual_diff" = "$expected_diff" ]; then
  echo "✅ $PROFILE_FILE = default profile ($(wc -l < "$default_profile" | tr -d ' ') rules) with missing_label and missing_definition at INFO; nothing else differs"
else
  fail "$PROFILE_FILE differs from ROBOT's default profile in more than the two documented downgrades. Re-derive it from the default (see docs/ROBOT_SETUP.md). Diff (- default, + ours):"
  printf '%s\n' "$actual_diff" | sed 's/^/     /'
fi

# --------------------------------------------- 5. Observed and target
echo ""
echo "── Observed-and-target check vs $FIXTURES/robot/observed-and-target.ttl"
observed_log="$OUT_DIR/observed-and-target.log"
if ROBOT_JAR="$ROBOT_JAR" ROBOT_CATALOG="$ROBOT_CATALOG" ./scripts/check-observed-target.sh "$FIXTURES/robot/observed-and-target.ttl" > "$observed_log" 2>&1; then
  fail "The observed-and-target check PASSED its broken fixture (see $observed_log). It may not be loading smn."
elif [ "$(grep -o 'observed-and-target#[A-Za-z]*' "$observed_log" | sort -u)" = "observed-and-target#Bad" ]; then
  echo "✅ Observed-and-target check rejected the fixture, and named only ex:Bad"
else
  fail "The observed-and-target check failed, but not on ex:Bad alone (see $observed_log)"
fi

# ------------------------------------------------ 6. Published modules
echo ""
echo "── Published-modules check vs $FIXTURES/modules/"
# Both runs read a page made here, with an entry for each term of docs/gcdfo.ttl.
# docs/index.html can be behind docs/gcdfo.ttl after a merge, and "make ci" runs
# this script before it makes the page again.
full_page="$OUT_DIR/page-with-all-terms.html"
"$PYTHON" - > "$full_page" <<'PY'
from rdflib import RDF, Graph
base = "https://w3id.org/gcdfo/salmon#"
for term in sorted({str(s) for s in Graph().parse("docs/gcdfo.ttl", format="turtle").subjects(RDF.type, None)}):
    if term.startswith(base):
        print(f'<div id="{term[len(base):]}"></div>')
PY
published_log="$OUT_DIR/published-modules.log"
if "$PYTHON" scripts/verify_published_modules.py "$FIXTURES/modules" "$full_page" > "$published_log" 2>&1; then
  fail "The published-modules check PASSED its broken fixture (see $published_log)."
elif [ "$(grep '^ - ' "$published_log")" = " - unpublished-term.ttl: no published file docs/modules/unpublished-term.ttl
 - unpublished-term.ttl: in no published file: gcdfo:FixtureUnpublishedConcept" ]; then
  echo "✅ Published-modules check rejected the fixture, and named only the missing file and gcdfo:FixtureUnpublishedConcept"
else
  fail "The published-modules check failed, but not on the two faults of the fixture alone (see $published_log)"
fi

page="$OUT_DIR/page-without-theme.html"
page_log="$OUT_DIR/page-without-theme.log"
{
  sed -e 's/ id="theme"/ data-id="theme"/' -e "s/ id=\"ConservationUnit\"/ id='ConservationUnit'/" "$full_page"
  echo '<!-- <div id="theme"></div> -->'
} > "$page"
if "$PYTHON" scripts/verify_published_modules.py "$FIXTURES/module-page" "$page" "$FIXTURES/module-page" > "$page_log" 2>&1; then
  fail "The published-modules check PASSED two web pages that each miss an entry (see $page_log)."
elif [ "$(grep '^ - ' "$page_log")" = " - gcdfo.ttl: no entry on the page page-without-theme.html: gcdfo:theme
 - fixture-list.ttl: not on its page $FIXTURES/module-page/fixture-list.html: gcdfo:FixtureList" ]; then
  echo "✅ Published-modules check refused two web pages, for the missing entry of gcdfo:theme and of a list in a module only"
else
  fail "The published-modules check failed, but not on the missing entries for gcdfo:theme and gcdfo:FixtureList alone (see $page_log)"
fi

# --------------------------------------------------- 7. Version header
echo ""
echo "── Version-header check vs $FIXTURES/version/"
expect_version_failure() {
  local log="$OUT_DIR/version-$1.log"
  if "$PYTHON" scripts/verify_version_header.py "$FIXTURES/version/$1" > "$log" 2>&1; then
    fail "The version-header check PASSED $1 (see $log)."
  elif [ "$(grep -c '^ - ' "$log")" -eq 1 ] && grep -qF -- "$2" "$log"; then
    echo "✅ Version-header check rejected $1: $2"
  else
    fail "The version-header check rejected $1, but not only because '$2' (see $log)"
  fi
}
expect_version_failure changed-after-release "differs from release 0.0.2"
expect_version_failure release-without-snapshot "has no docs/releases/0.0.3/"
expect_version_failure dev-with-version-iri "must have no owl:versionIRI"
expect_version_failure dev-not-later "is not higher than 0.0.2"
expect_version_failure dev-below-0.0.999 "is not higher than 0.0.999"

# --------------------------------------------- 8. ROBOT report with smn
echo ""
echo "── ROBOT quality check vs $FIXTURES/robot/clash-with-smn.ttl"
clash="$FIXTURES/robot/clash-with-smn.ttl"
clash_merged="$OUT_DIR/clash-with-smn-merged.ttl"
clash_log="$OUT_DIR/clash-with-smn.log"
java -jar "$ROBOT_JAR" merge --catalog "$ROBOT_CATALOG" --input "$clash" \
  --collapse-import-closure true --output "$clash_merged" > "$OUT_DIR/clash-with-smn-merge.log" 2>&1 \
  || fail "ROBOT could not merge the clash fixture with smn (see $OUT_DIR/clash-with-smn-merge.log)"
rm -f "$OUT_DIR"/robot-quality-report*
if ONTOLOGY_FILE="$clash" MERGED_FILE="$clash_merged" REPORT_DIR="$OUT_DIR" ./scripts/robot-quality-check.sh > "$clash_log" 2>&1; then
  fail "The quality check PASSED a file that clashes with smn (see $clash_log). It may not be reading smn."
elif ! grep -qF "No ERROR-level violations in this ontology alone" "$clash_log"; then
  fail "The quality check failed the clash fixture without smn, so it does not prove that smn is read (see $clash_log)"
elif [ "$(awk -F'\t' '$1 == "ERROR" { print $2, $3 }' "$OUT_DIR/robot-quality-report-with-smn.tsv" | LC_ALL=C sort -u)" = "duplicate_label https://example.org/clash-with-smn#SecondDeme
duplicate_label https://w3id.org/smn/Deme
multiple_definitions https://w3id.org/smn/Stock" ]; then
  echo "✅ Quality check passed the fixture alone and rejected it together with smn, for its second definition and its repeated label"
else
  fail "The quality check failed the clash fixture, but not on its two clashes alone (see $clash_log)"
fi

if ONTOLOGY_FILE="$clash" MERGED_FILE="$clash" REPORT_DIR="$OUT_DIR" ./scripts/robot-quality-check.sh > "$OUT_DIR/no-smn.log" 2>&1; then
  fail "The quality check PASSED a merged file that does not hold smn (see $OUT_DIR/no-smn.log)"
elif grep -qF "smn is not in the merged file" "$OUT_DIR/no-smn.log"; then
  echo "✅ Quality check refused a merged file that does not hold smn"
else
  fail "The quality check failed on a merged file without smn, but for another reason (see $OUT_DIR/no-smn.log)"
fi

# smn keeps the parents of its retired classes, and the second report must accept that.
retired_log="$OUT_DIR/retired-smn-parent.log"
rm -f "$OUT_DIR"/robot-quality-report*
if ONTOLOGY_FILE="$FIXTURES/robot/retired-smn-parent.ttl" MERGED_FILE="$FIXTURES/robot/retired-smn-parent-merged.ttl" REPORT_DIR="$OUT_DIR" ./scripts/robot-quality-check.sh > "$retired_log" 2>&1; then
  fail "The quality check PASSED a class below a retired smn class (see $retired_log)"
elif ! grep -qF "No ERROR-level violations in this ontology alone" "$retired_log"; then
  fail "The quality check failed the fixture with a retired smn class without smn (see $retired_log)"
elif [ "$(awk -F'\t' '$1 == "ERROR" { print $2, $3, $4, $5 }' "$OUT_DIR/robot-quality-report-with-smn.tsv")" = "deprecated_class_reference https://w3id.org/smn/FixtureRetired rdfs:subClassOf https://example.org/retired-smn-parent#Child" ]; then
  echo "✅ Quality check rejected a class below a retired smn class, and accepted the parent that smn keeps for that class"
else
  fail "The quality check failed the fixture with a retired smn class, but not for its one fault (see $retired_log)"
fi

# --------------------------------------------- 9. Rows of single queries
echo ""
echo "── Rows of single queries vs $FIXTURES/robot/lint-violations.ttl"
# Compare the rows of the file $1 that name a gcdfo:Lint* term with $2.
expect_lint_terms() {
  if [ "$(grep -o 'Lint[A-Za-z]*>.*' "$1")" = "$2" ]; then
    echo "✅ $(basename "$1" .tsv): reported exactly the terms that it must"
  else
    fail "$(basename "$1" .tsv) did not report exactly the gcdfo:Lint* terms that it must (see $1)"
  fi
}
expect_lint_terms "$OUT_DIR/lint/missing-label-or-definition.tsv" 'LintAddress>	<http://www.w3.org/2004/02/skos/core#definition>	"no text with a language tag"
LintClassLikeConcept>	<http://purl.obolibrary.org/obo/IAO_0000115>	"no text with a language tag"
LintClassLikeConcept>	<http://www.w3.org/2000/01/rdf-schema#label>	"no text with a language tag"
LintConceptLikeClass>	<http://www.w3.org/2004/02/skos/core#definition>	"no text with a language tag"
LintConceptLikeClass>	<http://www.w3.org/2004/02/skos/core#prefLabel>	"no text with a language tag"
LintEmpty>	<http://www.w3.org/2004/02/skos/core#definition>	"no text with a language tag"
LintNoDefinition>	<http://purl.obolibrary.org/obo/IAO_0000115>	"no text with a language tag"
LintNoLabel>	<http://www.w3.org/2004/02/skos/core#prefLabel>	"no text with a language tag"
LintNoLanguage>	<http://www.w3.org/2004/02/skos/core#prefLabel>	"no text with a language tag"
LintTwoDefinitions>	<http://www.w3.org/2004/02/skos/core#definition>	"more than one definition"
LintTwoTexts>	<http://www.w3.org/2004/02/skos/core#definition>	"more than one definition"'

themes="$OUT_DIR/theme-violations.tsv"
rm -f "$themes"
java -jar "$ROBOT_JAR" query --input "$FIXTURES/robot/theme-violations.ttl" \
  --query scripts/sparql/theme-coverage.rq "$themes" > "$OUT_DIR/theme-violations.log" 2>&1 \
  || fail "ROBOT could not run theme-coverage.rq (see $OUT_DIR/theme-violations.log)"
if [ "$(sed -n 's/.*salmon#//p' "$themes")" = 'NoTheme>	"missing theme"	0
FourThemes>	"more than 3 themes"	4
OtherTheme>	"theme not in ThemeScheme"	1' ]; then
  echo "✅ theme-coverage: reported exactly the terms that it must"
else
  fail "theme-coverage did not report exactly the three terms with a theme problem (see $themes)"
fi

# ------------------------------------------------------------- 10. Modules
echo ""
echo "── Module checks vs $FIXTURES/check-modules/"
modules_log="$OUT_DIR/check-modules.log"
if MODULE_DIR="$FIXTURES/check-modules" OUT_DIR="$OUT_DIR/check-modules" ROBOT_JAR="$ROBOT_JAR" ROBOT_CATALOG="$ROBOT_CATALOG" \
  ./scripts/check-modules.sh > "$modules_log" 2>&1; then
  fail "The module checks PASSED their broken module (see $modules_log)"
elif [ "$(grep '^❌\|^     <' "$modules_log" | sed 's/ (see .*//')" = '❌ Minted schema terms: the merge declares gcdfo:/smn: classes or properties core does not
     <https://w3id.org/smn/NoSuchStratum>
❌ Mapping-strength conflicts in the merged closure
     <https://w3id.org/gcdfo/salmon#AmberZone>	<http://www.w3.org/2004/02/skos/core#closeMatch>	<http://www.w3.org/2004/02/skos/core#exactMatch>	<https://example.org/three-faults#Amber>
❌ Labels and definitions: the merged closure has gcdfo: terms with a wrong label or definition
     <https://w3id.org/gcdfo/salmon#NoDefinition>	<http://www.w3.org/2004/02/skos/core#definition>	"no text with a language tag"
❌ Module checks found 3 problem(s).' ]; then
  echo "✅ Module checks rejected the broken module, for its undeclared class, its two match strengths and its missing definition only"
else
  fail "The module checks failed the broken module, but not for its three faults alone (see $modules_log)"
fi

# ------------------------------------------------------ 11. Declared terms
echo ""
echo "── Declared terms vs $FIXTURES/declared-terms/wrong-prefix.ttl"
# The script compares its known-bad files itself. This run proves that a fault also makes it fail.
wrong_prefix="$FIXTURES/declared-terms/wrong-prefix.ttl"
wrong_prefix_log="$OUT_DIR/wrong-prefix.log"
if ROBOT_CATALOG="$ROBOT_CATALOG" "$PYTHON" scripts/check_declared_terms.py "$wrong_prefix" > "$wrong_prefix_log" 2>&1; then
  fail "The declared-terms check PASSED a file with a wrong prefix (see $wrong_prefix_log)"
elif [ "$(head -n 1 "$wrong_prefix_log")" = "❌ https://w3id.org/gdcfo/salmon#: the prefix gcdfo stands for https://w3id.org/gcdfo/salmon# (in $wrong_prefix)" ] &&
  grep -qF "1 new fault(s)" "$wrong_prefix_log"; then
  echo "✅ The declared-terms check failed on its one fault and named the file"
else
  fail "The declared-terms check failed, but not for the wrong prefix alone (see $wrong_prefix_log)"
fi

echo ""
echo "── Checks that need a term vs $FIXTURES/declared-terms/nothing-to-judge.ttl"
# Run the command $3... on the file. It must fail and say $2.
expect_nothing_judged() {
  local log="$OUT_DIR/nothing-to-judge-$1.log" says="$2"
  if "${@:3}" "$FIXTURES/declared-terms/nothing-to-judge.ttl" > "$log" 2>&1; then
    fail "$1 PASSED a file in which it judged no term (see $log)"
  elif grep -qF -- "$says" "$log"; then
    echo "✅ $1 refused a file in which it judged no term"
  else
    fail "$1 failed, but did not say '$says' (see $log)"
  fi
}
expect_nothing_judged declared-terms "judged 0 terms" \
  env ROBOT_CATALOG="$ROBOT_CATALOG" "$PYTHON" scripts/check_declared_terms.py
expect_nothing_judged sparql-lint "has no gcdfo: term" \
  env OUT_DIR="$OUT_DIR/lint-nothing" ROBOT_CATALOG="$ROBOT_CATALOG" ./scripts/run-sparql-lint.sh

# ----------------------------------------------- 12. Comparison with smn
echo ""
echo "── Comparison with smn vs $FIXTURES/compare-with-smn/"
# expect_comparison NAME STATUS ONTOLOGY MAPPINGS KNOWN WHAT EXPECTED_LINES
# The expected lines are all lines before the summary, in order.
expect_comparison() {
  local log="$OUT_DIR/compare-$1.log" status=0
  "$PYTHON" scripts/compare_with_smn.py --smn "$FIXTURES/compare-with-smn/smn.ttl" \
    --ontology "$FIXTURES/$3" --mappings "$FIXTURES/compare-with-smn/$4" \
    --known "$FIXTURES/compare-with-smn/$5" > "$log" 2>&1 || status=$?
  if [ "$status" -eq "$2" ] && [ "$(sed '$d' "$log")" = "$7" ]; then
    echo "✅ Comparison with smn $6"
  else
    fail "The comparison with smn gave exit status $status and not exactly the expected report for $1 (see $log)"
  fi
}
# expect_nothing NAME ONTOLOGY MAPPINGS WHAT
expect_nothing() {
  expect_comparison "$1" 1 "$2" "$3" known.tsv "refused files that have no $4" ""
  if ! grep -qF "found no $4, so" "$OUT_DIR/compare-$1.log"; then
    fail "The comparison with smn failed on $1, but not because it found no $4 (see $OUT_DIR/compare-$1.log)"
  fi
}
same_label="⚠️  gcdfo:NoRow and smn:NoRow have the same label, 'same name', and the mapping file has no row for them."
expect_comparison same-label 0 compare-with-smn/correct.ttl correct.sssom.tsv known.tsv \
  "accepted the correct files, and warned about the one pair with the same label and no mapping row" "$same_label"
expect_comparison different-match 1 compare-with-smn/correct.ttl different-match.sssom.tsv known.tsv \
  "rejected four different matches and a match to a retired smn term" \
"❌ gcdfo:Agreed, match to smn:Agreed: here skos:exactMatch, in smn skos:closeMatch
❌ gcdfo:Broader, match to smn:Narrow: here skos:broadMatch, in smn skos:narrowMatch
❌ gcdfo:Narrower, match to smn:Wider: here skos:narrowMatch, in smn skos:broadMatch
❌ gcdfo:OnlyHere, match to smn:OnlyHere: here skos:closeMatch; skos:exactMatch, in smn nothing
❌ gcdfo:Retired, match to smn:Retired: here skos:closeMatch, in smn a retired term
$same_label"
expect_comparison different-copy 1 compare-with-smn/different-copy.ttl correct.sssom.tsv known.tsv \
  "rejected another definition, label, parent, restriction and domain in copies of smn terms, and a copy that does not say that its term is retired" \
'❌ smn:Copied, obo:IAO_0000115: here "Another definition."@en, in smn "The definition in smn."@en
❌ smn:Copied, rdfs:label: here "Another label"@en, in smn "Copied term"@en
❌ smn:Copied, rdfs:subClassOf: here "unnamed class: owl:onProperty smn:copiedProperty; owl:someValuesFrom smn:AnotherValue; rdf:type owl:Restriction"; smn:AnotherParent, in smn "unnamed class: owl:onProperty smn:copiedProperty; owl:someValuesFrom smn:Value; rdf:type owl:Restriction"; smn:Parent
❌ smn:Retired, owl:deprecated: here nothing, in smn "true"^^xsd:boolean
❌ smn:copiedProperty, obo:IAO_0000115: here "Another definition of the property."@en, in smn "The definition of the property in smn."@en
❌ smn:copiedProperty, rdfs:domain: here smn:AnotherDomain, in smn smn:Copied'
expect_comparison known-out-of-date 1 compare-with-smn/correct.ttl correct.sssom.tsv known-out-of-date.tsv \
  "rejected a list whose only fault is a line that is out of date" \
"❌ gcdfo:Agreed, match to smn:Agreed: the difference 'here skos:exactMatch, in smn skos:closeMatch' is gone. Delete its line in known-out-of-date.tsv.
$same_label"
expect_comparison known-no-reason 1 compare-with-smn/correct.ttl correct.sssom.tsv known-no-reason.tsv \
  "rejected a list with a line that gives no reason and a line that does not say when it goes" \
"❌ gcdfo:Excused, match to smn:Excused: its line in known-no-reason.tsv has no reason.
❌ smn:Excused, rdfs:label: its line in known-no-reason.tsv has no retires_when.
$same_label"
expect_nothing no-copies robot/duplicate-label.ttl correct.sssom.tsv "copies of smn terms and no labels of gcdfo terms in use"
expect_nothing no-rows compare-with-smn/correct.ttl no-rows.sssom.tsv "pairs in the mapping file"

# ----------------------------------------------- 13. One comment in the diagram
echo ""
echo "── WebVOWL normalizer vs $FIXTURES/webvowl/two-comments.ttl"
# Two builds of the same ontology, in which OWL2VOWL took another comment of ex:Two.
# The normalizer must write the same file for both, and must not touch ex:One.
webvowl_build() {
  "$PYTHON" - "$OUT_DIR/webvowl-$1.json" "$1" <<'PY'
import json, sys
path, comment = sys.argv[1], sys.argv[2].replace("-", " ") + " comment."
node = lambda i, name, text: {"id": i, "iri": "http://example.org/" + name, "label": {"en": name}, "comment": text}
json.dump({"_comment": "", "header": {}, "namespace": [], "class": [{"id": i, "type": "owl:Class"} for i in "12"],
           "classAttribute": [node("1", "One", {"en": "The only comment."}), node("2", "Two", {"en": comment, "fr": "Un commentaire."})],
           "property": [], "propertyAttribute": []}, open(path, "w"))
PY
  "$PYTHON" scripts/normalize_webvowl_json.py "$OUT_DIR/webvowl-$1.json" \
    --baseline "$OUT_DIR/webvowl-no-baseline.json" --ontology "$FIXTURES/webvowl/two-comments.ttl"
}
if webvowl_build A-first && webvowl_build Second \
  && cmp -s "$OUT_DIR/webvowl-A-first.json" "$OUT_DIR/webvowl-Second.json" \
  && [ "$(grep -cF "A first comment." "$OUT_DIR/webvowl-Second.json")" -eq 1 ] \
  && [ "$(grep -cF "The only comment." "$OUT_DIR/webvowl-Second.json")" -eq 1 ] \
  && [ "$(grep -cF "Un commentaire." "$OUT_DIR/webvowl-Second.json")" -eq 1 ]; then
  echo "✅ WebVOWL normalizer wrote the same file for two builds that took different comments of one class"
else
  fail "The WebVOWL normalizer wrote different files for two builds of one ontology (see $OUT_DIR/webvowl-*.json)"
fi

echo ""
if [ "$failures" -gt 0 ]; then
  echo "❌ Validation self-test found $failures problem(s): at least one gate cannot fail, or fails for the wrong reason."
  exit 1
fi
echo "✅ Validation self-test passed: every gate fails on its broken fixture, for the documented reason."
