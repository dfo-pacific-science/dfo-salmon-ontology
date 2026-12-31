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
#      that does not hold smn. Retires with that check.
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
#  12. Logic. scripts/check-logic.sh over tests/fixtures/robot/contradiction.ttl
#      must fail and must name ex:Bad only. The file contradicts itself only
#      together with smn, so this also proves that the reasoner reads smn. The
#      same file without its one wrong line must pass, and must give the inferred
#      file. Without the line that imports smn it must fail, for that reason. With an
#      object property or an individual that contradicts itself in place of the wrong
#      line, it must fail for that one. A file with no class and no object property
#      must fail, also when it imports smn, and so must an smn file with no term. A
#      check that fails must keep the inferred file of an earlier run. A file that only
#      adds a statement about smn classes must pass, and so must one that has only
#      object properties. The check must stop if the ROBOT catalog is missing, and it
#      must read the smn that the catalog names, not the live one. If ROBOT stops for
#      another reason, the check must not say that there is a contradiction.
#      Retires with that check.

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

# --------------------------------------------------------------- 12. Logic
echo ""
echo "── Logic check vs $FIXTURES/robot/contradiction.ttl"
check_logic() {
  INFERRED_FILE="$OUT_DIR/$1-inferred.ttl" ROBOT_JAR="$ROBOT_JAR" ROBOT_CATALOG="${3:-$ROBOT_CATALOG}" \
    ./scripts/check-logic.sh "$2" > "$OUT_DIR/$1.log" 2>&1
}
if check_logic contradiction "$FIXTURES/robot/contradiction.ttl"; then
  fail "The logic check PASSED its broken fixture (see $OUT_DIR/contradiction.log). It may not be loading smn."
elif [ "$(grep -o 'unsatisfiable.*: http.*' "$OUT_DIR/contradiction.log")" = "unsatisfiable: https://example.org/contradiction#Bad" ] \
  && grep -qF "HermiT found a contradiction in" "$OUT_DIR/contradiction.log"; then
  echo "✅ Logic check rejected the fixture, because nothing can be an ex:Bad, and named no other class"
else
  fail "The logic check failed, but not on ex:Bad alone (see $OUT_DIR/contradiction.log)"
fi

sed '/# THE FAULT$/d' "$FIXTURES/robot/contradiction.ttl" > "$OUT_DIR/contradiction-corrected.ttl"
rm -f "$OUT_DIR/contradiction-corrected-inferred.ttl"
if check_logic contradiction-corrected "$OUT_DIR/contradiction-corrected.ttl" && [ -s "$OUT_DIR/contradiction-corrected-inferred.ttl" ]; then
  echo "✅ Logic check passed the fixture without its one wrong line, and wrote the inferred file"
else
  fail "The logic check refused the fixture without its one wrong line, or wrote no inferred file (see $OUT_DIR/contradiction-corrected.log)"
fi

# With the fault and without the import, HermiT finds nothing, because the clash needs smn.
sed '/^ *owl:imports /d; s/ a owl:Ontology ;$/ a owl:Ontology ./' "$FIXTURES/robot/contradiction.ttl" > "$OUT_DIR/no-import.ttl"
if check_logic no-import "$OUT_DIR/no-import.ttl"; then
  fail "The logic check PASSED a file that does not import smn (see $OUT_DIR/no-import.log)"
elif grep -qF "HermiT did not read smn beside it" "$OUT_DIR/no-import.log"; then
  echo "✅ Logic check refused a file that does not import smn"
else
  fail "The logic check failed on a file that does not import smn, but for another reason (see $OUT_DIR/no-import.log)"
fi

# ROBOT looks at the properties only when every class can have members, and names no
# class or property when an individual is in two classes that exclude each other. So
# each of these needs a file of its own.
logic_kind() {
  { cat "$OUT_DIR/contradiction-corrected.ttl"; echo "$2"; } > "$OUT_DIR/contradiction-$1.ttl"
  if check_logic "contradiction-$1" "$OUT_DIR/contradiction-$1.ttl"; then
    fail "The logic check PASSED $3 (see $OUT_DIR/contradiction-$1.log)"
  elif [ "$(grep -o 'unsatisfiable[^:]*: http.*\|The ontology is inconsistent' "$OUT_DIR/contradiction-$1.log")" = "$4" ] \
    && grep -qF "HermiT found a contradiction in" "$OUT_DIR/contradiction-$1.log"; then
    echo "✅ Logic check rejected $3"
  else
    fail "The logic check failed on $3, but for another reason (see $OUT_DIR/contradiction-$1.log)"
  fi
}
logic_kind property 'ex:bad a owl:ObjectProperty ; rdfs:domain ex:Target, smn:CatchAbundance .' \
  "an object property with two domains that exclude each other" "unsatisfiable property: https://example.org/contradiction#bad"
grep -qF "look for two domains or two ranges of X" "$OUT_DIR/contradiction-property.log" \
  || fail "The logic check does not say how to find the cause for a property, and 'robot explain' finds nothing for one"
logic_kind individual 'ex:bad a owl:NamedIndividual, ex:Target, smn:CatchAbundance .' \
  "an individual in two classes that exclude each other" "The ontology is inconsistent"
# The ELK reasoner passes these two, so they also prove that HermiT runs.
logic_kind number 'ex:part a owl:ObjectProperty . ex:Number a owl:Class ; rdfs:subClassOf [ a owl:Restriction ; owl:onProperty ex:part ; owl:minCardinality 2 ], [ a owl:Restriction ; owl:onProperty ex:part ; owl:maxCardinality 1 ] .' \
  "a class that needs at least 2 and at most 1 value of one property" "unsatisfiable: https://example.org/contradiction#Number"
logic_kind disjoint-properties 'ex:p a owl:ObjectProperty ; owl:propertyDisjointWith ex:q . ex:q a owl:ObjectProperty . ex:a ex:p ex:b ; ex:q ex:b .' \
  "one link of two properties that exclude each other" "The ontology is inconsistent"

# The second file has no ontology name, and ROBOT treats such a file differently.
for subject in '<https://example.org/no-classes>' '[]'; do
  echo "$subject a <http://www.w3.org/2002/07/owl#Ontology> ; <http://www.w3.org/2002/07/owl#imports> <https://w3id.org/smn> ." > "$OUT_DIR/no-classes.ttl"
  if check_logic no-classes "$OUT_DIR/no-classes.ttl"; then
    fail "The logic check PASSED a file ($subject) with no class and no object property (see $OUT_DIR/no-classes.log)"
  elif grep -qF "so it checked nothing" "$OUT_DIR/no-classes.log"; then
    echo "✅ Logic check refused a file ($subject) with no class and no object property that imports smn"
  else
    fail "The logic check failed on a file ($subject) with no class and no object property, but for another reason (see $OUT_DIR/no-classes.log)"
  fi
done

echo '<https://example.org/smn-only> a <http://www.w3.org/2002/07/owl#Ontology> ; <http://www.w3.org/2002/07/owl#imports> <https://w3id.org/smn> .
<https://w3id.org/smn/ObservedRateOrAbundance> <http://www.w3.org/2002/07/owl#disjointWith> <https://w3id.org/smn/TargetOrLimitRateOrAbundance> .' > "$OUT_DIR/smn-only.ttl"
if check_logic smn-only "$OUT_DIR/smn-only.ttl" && grep -qF "2 classes and 0 object properties declared or used in <https://example.org/smn-only>" "$OUT_DIR/smn-only.log"; then
  echo "✅ Logic check passed a file that only adds a statement about two smn classes, and counted both"
else
  fail "The logic check refused, or did not count, a file that only adds a statement about two smn classes (see $OUT_DIR/smn-only.log)"
fi

# One property that the file declares, one that it only uses as a link, and one that is only the value of a link.
echo '@prefix smn: <https://w3id.org/smn/> . @prefix ex: <https://example.org/properties#> .
<https://example.org/properties> a <http://www.w3.org/2002/07/owl#Ontology> ; <http://www.w3.org/2002/07/owl#imports> <https://w3id.org/smn> .
ex:p a <http://www.w3.org/2002/07/owl#ObjectProperty> ; <http://www.w3.org/2000/01/rdf-schema#subPropertyOf> smn:hasDeme . ex:a smn:hasPopulation ex:b .' > "$OUT_DIR/properties.ttl"
if check_logic properties "$OUT_DIR/properties.ttl" && grep -qF "0 classes and 3 object properties declared or used in <https://example.org/properties>" "$OUT_DIR/properties.log"; then
  echo "✅ Logic check passed a file with object properties and no class, and counted all three"
else
  fail "The logic check refused, or did not count, a file with object properties and no class (see $OUT_DIR/properties.log)"
fi

if check_logic no-catalog "$FIXTURES/robot/contradiction.ttl" "$OUT_DIR/no-such-catalog.xml"; then
  fail "The logic check PASSED without a ROBOT catalog (see $OUT_DIR/no-catalog.log)"
elif grep -qF "no ROBOT catalog" "$OUT_DIR/no-catalog.log"; then
  echo "✅ Logic check stopped because the ROBOT catalog is missing"
else
  fail "The logic check failed without a ROBOT catalog, but for another reason (see $OUT_DIR/no-catalog.log)"
fi

# An smn with one class, in which nothing contradicts the fixture. A check that reads
# another smn than the one the catalog names refuses the fixture.
smn_catalog() {
  echo "<catalog prefer=\"public\" xmlns=\"urn:oasis:names:tc:entity:xmlns:xml:catalog\"><uri name=\"https://w3id.org/smn\" uri=\"$1\"/></catalog>" > "$OUT_DIR/$2"
}
echo '<https://w3id.org/smn> a <http://www.w3.org/2002/07/owl#Ontology> . <https://w3id.org/smn/Stub> a <http://www.w3.org/2002/07/owl#Class> .' > "$OUT_DIR/stub-smn.ttl"
smn_catalog stub-smn.ttl stub-catalog.xml
if check_logic stub-smn "$FIXTURES/robot/contradiction.ttl" "$OUT_DIR/stub-catalog.xml"; then
  echo "✅ Logic check read the smn that the ROBOT catalog names"
else
  fail "The logic check did not read the smn that the ROBOT catalog names (see $OUT_DIR/stub-smn.log)"
fi

echo '<https://w3id.org/smn> a <http://www.w3.org/2002/07/owl#Ontology> .' > "$OUT_DIR/empty-smn.ttl"
smn_catalog empty-smn.ttl empty-smn-catalog.xml
echo "of an earlier run" > "$OUT_DIR/empty-smn-inferred.ttl"
if check_logic empty-smn "$OUT_DIR/contradiction-corrected.ttl" "$OUT_DIR/empty-smn-catalog.xml"; then
  fail "The logic check PASSED although the smn file has no term (see $OUT_DIR/empty-smn.log)"
elif grep -qF "so it checked nothing" "$OUT_DIR/empty-smn.log" && [ "$(cat "$OUT_DIR/empty-smn-inferred.ttl")" = "of an earlier run" ]; then
  echo "✅ Logic check refused an smn file with no term, and kept the inferred file of an earlier run"
else
  fail "The logic check gave the wrong reason for an smn file with no term, or replaced the inferred file (see $OUT_DIR/empty-smn.log)"
fi

# ROBOT reads only one file when the ontology has the name of smn.
sed 's#^<https://example.org/contradiction> #<https://w3id.org/smn> #' "$OUT_DIR/contradiction-corrected.ttl" > "$OUT_DIR/named-smn.ttl"
if check_logic named-smn "$OUT_DIR/named-smn.ttl"; then
  fail "The logic check PASSED a file that has the name of smn, so it did not read smn (see $OUT_DIR/named-smn.log)"
elif grep -qF "HermiT did not read smn beside it" "$OUT_DIR/named-smn.log"; then
  echo "✅ Logic check refused a file that has the name of smn"
else
  fail "The logic check failed on a file that has the name of smn, but for another reason (see $OUT_DIR/named-smn.log)"
fi

sed 's#<https://w3id.org/smn> a#<https://example.org/not-smn> a#' "$OUT_DIR/stub-smn.ttl" > "$OUT_DIR/not-smn.ttl"
smn_catalog not-smn.ttl not-smn-catalog.xml
if check_logic not-smn "$OUT_DIR/contradiction-corrected.ttl" "$OUT_DIR/not-smn-catalog.xml"; then
  fail "The logic check PASSED with another file in the place of smn (see $OUT_DIR/not-smn.log)"
elif grep -qF "HermiT did not read smn beside it" "$OUT_DIR/not-smn.log"; then
  echo "✅ Logic check refused another file in the place of smn"
else
  fail "The logic check failed with another file in the place of smn, but for another reason (see $OUT_DIR/not-smn.log)"
fi

# $1 names the catalog. The Java options are like those of a computer behind a company proxy. Without
# the options of check-logic.sh, Java would use this proxy, or read smn from the web.
expect_no_web() {
  local log="$OUT_DIR/$1.log" options="-DproxyHost=proxy.invalid -Dhttp.proxyHost=proxy.invalid -Dhttps.proxyHost=proxy.invalid"
  if JAVA_TOOL_OPTIONS="${JAVA_TOOL_OPTIONS:-} $options -Dhttp.nonProxyHosts=* -DsocksNonProxyHosts=*" \
    check_logic "$1" "$FIXTURES/robot/contradiction.ttl" "$OUT_DIR/$1-catalog.xml"; then
    fail "The logic check PASSED although the ROBOT catalog $2 (see $log)"
  elif grep -qF "imported ontology: <https://w3id.org/smn> Cause: Connection refused" "$log"; then
    echo "✅ Logic check read nothing from the web when the ROBOT catalog $2"
  else
    fail "The logic check did not stop at the import when the ROBOT catalog $2 (see $log)"
  fi
}
echo '<catalog prefer="public" xmlns="urn:oasis:names:tc:entity:xmlns:xml:catalog"/>' > "$OUT_DIR/unnamed-smn-catalog.xml"
expect_no_web unnamed-smn "does not name smn"
sed 's#/>$#><uri name="https://w3id.org/smn" uri="http://w3id.org/smn"/></catalog>#' "$OUT_DIR/unnamed-smn-catalog.xml" > "$OUT_DIR/web-smn-catalog.xml"
expect_no_web web-smn "names a web address for smn"

smn_catalog no-such-smn.ttl no-smn-catalog.xml
if check_logic no-smn "$FIXTURES/robot/contradiction.ttl" "$OUT_DIR/no-smn-catalog.xml"; then
  fail "The logic check PASSED although ROBOT could not read smn (see $OUT_DIR/no-smn.log)"
elif grep -qF "ROBOT stopped before HermiT had an answer" "$OUT_DIR/no-smn.log" && ! grep -q "contradiction in" "$OUT_DIR/no-smn.log"; then
  echo "✅ Logic check said that ROBOT stopped when smn cannot be read, and did not call it a contradiction"
else
  fail "The logic check gave the wrong reason when smn cannot be read (see $OUT_DIR/no-smn.log)"
fi

echo ""
if [ "$failures" -gt 0 ]; then
  echo "❌ Validation self-test found $failures problem(s): at least one gate cannot fail, or fails for the wrong reason."
  exit 1
fi
echo "✅ Validation self-test passed: every gate fails on its broken fixture, for the documented reason."
