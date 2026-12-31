# ROBOT Setup and Known Limitations

This document describes ROBOT configuration for the DFO Salmon Ontology and documents known limitations and expected violations.

## ROBOT Commands

### Basic Quality Checks

```bash
# Check that no IRI is two kinds of term (canonical)
make term-kinds

# Check that no class is both an observed value and a target, with smn loaded (canonical)
make observed-target

# Check that this ontology and smn do not contradict each other (canonical)
make reason

# Generate both quality reports: this ontology alone, and together with smn (canonical)
make quality-check

# If you need raw ROBOT CLI, use the pinned jar from tools/ (this ontology alone)
java -jar tools/robot.jar report \
  --catalog release/tmp/robot-catalog.xml \
  --input ontology/dfo-salmon.ttl \
  --profile robot-profile.yaml \
  --fail-on ERROR \
  --output release/artifacts/robot-quality-report.html
```

**The logic check, and what it does not find.** A reasoner is a program that adds the facts that follow from the ontology and reports statements that contradict each other. `make reason` runs the HermiT reasoner on `ontology/dfo-salmon.ttl` and the pinned smn release together. `make test` runs it, and therefore `make ci` does too. It fails if HermiT finds a class that can have no members, an object property that can never be used, or statements about one thing that contradict each other, for example that it is in two classes that exclude each other. It does not find every mistake; the table below lists what was tested. The ELK reasoner, which this repository used before, is as fast here and finds less. The check prints how many classes and object properties each file declares or uses, and it fails if one of the files has neither, or if smn is not one of the files because the ontology no longer imports it. It reads nothing from the web, so it also fails if the ontology imports a file that the ROBOT catalog does not name. It does not read `ontology/modules/`.

A pass says little about a new term. Neither this ontology nor smn 0.0.5 says that two classes exclude each other, so there is nothing that a wrong statement could contradict. Today the check can find a contradiction only if a change here, or a new smn release, excludes something, for example with `owl:disjointWith`, `owl:propertyDisjointWith`, `owl:complementOf`, `owl:Nothing` or `owl:maxCardinality`, or gives a value with a datatype. These results are from 2026-12-31, with each mistake planted alone in a copy of `ontology/dfo-salmon.ttl`:

| Planted mistake | HermiT (`make reason`) | What finds it |
|---|---|---|
| A class that is also a SKOS concept | passes | `make term-kinds` |
| A class that is both an observed value and a target | passes | `make observed-target` |
| A class under two parents that have nothing in common, such as a stock and a survey event | passes | nothing in `make ci`; a reviewer must see it |
| Two classes that are each a subclass of the other | passes | nothing in `make ci`; a reviewer must see it |
| A class, or a union that has the class as a member, under `owl:Nothing`, under two disjoint classes, or under a class and its complement | refuses | `make reason` |
| An individual in two disjoint classes, also if it is in the second one only because of the domain of a datatype property | refuses | `make reason` |
| An object property with two disjoint domains or two disjoint ranges, or with one that is `owl:Nothing` | refuses | `make reason` |
| A datatype property that can never be used, because it has two disjoint domains or the domain `owl:Nothing` | passes | nothing in `make ci` or `make reason-all`; a reviewer must see it |
| A class that needs at least 2 and at most 1 value of the same property | refuses | `make reason` |
| A class under a union, such as "every C is an A or a B", that excludes each member of the union | refuses | `make reason` |
| A clash that depends on `owl:allValuesFrom`, `owl:FunctionalProperty`, `owl:inverseOf`, `owl:propertyDisjointWith`, `owl:IrreflexiveProperty`, `owl:AsymmetricProperty` or `owl:NegativePropertyAssertion` | refuses | `make reason` |
| A value of the wrong datatype, for a property with the range `xsd:integer`, `xsd:decimal`, `xsd:double`, `xsd:string`, `xsd:boolean`, `xsd:dateTime` or `xsd:anyURI` | refuses | `make reason` |
| A value of the wrong datatype, for a property with the range `xsd:date` | passes | JFact, in `make reason-all` |
| A value of the wrong datatype, for a property with the range `xsd:gYear`, which three of the datatype properties of smn have | passes | no reasoner in `make reason-all`; a reviewer must see it |
| A statement that OWL does not allow, such as at most 1 value of a transitive property | stops, and says "Non-simple property" | `make reason` |

No check runs `make reason-all`; run it when you add a value with the datatype `xsd:date`.

If `make reason` names a class after `unsatisfiable:`, this command writes the statements that clash to `release/tmp/why.md`. If the message is `The ontology is inconsistent`, use `--mode inconsistency` in place of `--mode unsatisfiability --unsatisfiable all`. The command uses JFact, because `robot explain` stops with HermiT when the clash touches the datatype `xsd:gYear`, which smn uses, or `xsd:date`. If the message is `unsatisfiable property:`, the command only writes `No explanations found.`; look for two domains or two ranges of that property, or of its parent properties, that exclude each other, or for one that is `owl:Nothing`.

```bash
java -jar tools/robot.jar explain \
  --catalog release/tmp/robot-catalog.xml \
  --input ontology/dfo-salmon.ttl \
  --reasoner JFact \
  --mode unsatisfiability --unsatisfiable all \
  --explanation release/tmp/why.md
```

`make reason` and `make reason-all` also write the inferred ontology to `release/artifacts/` for people who want to read it. Git ignores that folder.

**Import-resolution note:** local make targets call `make prepare-import-catalog` first, which writes `release/tmp/robot-catalog.xml` and maps `https://w3id.org/smn` to the smn release pinned as `SMN_PIN` in the Makefile. A neighbouring smn checkout is used only if `SMN_FLAT_TTL` names its file.

### Theme coverage (gcdfo:theme) check

Run the pinned SPARQL check that enforces every term has 1–3 themes from `gcdfo:ThemeScheme` (excluding `gcdfo:ThemeScheme` and its member theme concepts):

```bash
# From the repo root
make theme-coverage
# Or if using devenv/nix (optional):
# devenv shell make theme-coverage
```

- Output: theme coverage report (empty = passing; rows list issues). Run `make theme-coverage` to generate.
- Prereqs: `tools/robot.jar` (run `make install-robot` if missing) and Java. If using `devenv`/`nix` (optional), Java is provided inside the environment.

### Alpha migration SPARQL lints

Run the fast lint bundle used by `make test`:

```bash
# From the repo root
make alpha-lint
# Or if using devenv/nix (optional):
# devenv shell make alpha-lint
```

The lint runner (`scripts/run-sparql-lint.sh`) executes:

- `scripts/sparql/missing-year-basis.rq` (accepts only the three smn year bases as a `gcdfo:hasYearBasis` value)
- `scripts/sparql/missing-variable-decomposition.rq` (requires `gcdfo:iadoptEntity` + `gcdfo:iadoptProperty` on variable concepts)
- `scripts/sparql/no-legacy-variablehas.rq` (blocks reintroduction of legacy `gcdfo:variableHas*` properties)
- `scripts/sparql/skos-match-on-owl-properties.rq` (blocks `skos:*Match` on OWL/RDF properties)
- `scripts/sparql/skos-match-on-owl-classes.rq` (blocks `skos:*Match` on OWL/RDFS classes)
- `scripts/sparql/missing-label-or-definition.rq` (refuses a `gcdfo:` term that has no label or no definition in the properties of its kind, an empty text or one with no language tag, or two definitions; the ROBOT report gives a missing label or definition only as INFO; `make check-modules` runs it on the modules)
- `scripts/sparql/spawner-abundance-hierarchy.rq` (refuses a relative spawner metric, or a change, trend or percentile, that stands under a class for counts, and a spawner metric that has lost its parent)

Output files are written to `release/tmp/*.tsv`; non-empty output fails the lint step. So does a file with no `gcdfo:` term, in which most of these queries find nothing: `scripts/sparql/gcdfo-term-count.rq` counts the terms, and the last line prints the number.

### CI/CD Configuration

**Problem:** ROBOT fails CI/CD pipelines due to expected violations that aren't actual errors.

**Solution:** Use the provided configuration to prevent false failures:

```bash
# Use the canonical target, which builds the file with smn and runs the quality check script (recommended)
make quality-check

# Or run ROBOT directly with appropriate settings
java -jar tools/robot.jar report \
  --catalog release/tmp/robot-catalog.xml \
  --input ontology/dfo-salmon.ttl \
  --profile robot-profile.yaml \
  --fail-on ERROR \
  --output release/artifacts/robot-quality-report.html
```

**Key Configuration Options:**

1. **Custom Profile (`robot-profile.yaml`):** ROBOT's default report profile with two rules downgraded — see the next section for why it has to carry the whole default and not only the two lines
2. **`--fail-on ERROR`:** Still fails on genuine ERROR-level issues, but expected violations are downgraded to INFO level
3. **Quality Check Script:** Handles all configuration automatically

### Two reports: this ontology alone, and together with smn

`robot report` reads one file and leaves its imports out. A report on `ontology/dfo-salmon.ttl` therefore cannot see that smn defines the same class or property in other words, or that another smn class or property has the same label. `make quality-check` first writes this ontology and the pinned smn release to one file, `release/tmp/dfo-salmon-docs-input.ttl` (target `docs-widoco-input`), and then runs the report on each of the two files. Both use the same profile and `--fail-on ERROR`.

| File | HTML report | Log |
|---|---|---|
| `ontology/dfo-salmon.ttl` | `release/artifacts/robot-quality-report.html` | `release/artifacts/robot-quality-check.log` |
| `release/tmp/dfo-salmon-docs-input.ttl` | `release/artifacts/robot-quality-report-with-smn.html` | `release/artifacts/robot-quality-check-with-smn.log` |

After a failure, the failing rows are also in a `.tsv` file beside the HTML report. The second report fails if smn is not in the merged file. smn owns its terms: if a clash is in the copy of an smn term here, correct the copy.

The second report does not see the labels and definitions that smn gives its concepts and concept schemes. They are in `skos:prefLabel` and `skos:definition`, which ROBOT does not read. `make repeated-smn-terms` finds another definition of a concept that this ontology repeats. No check compares a label with the `skos:prefLabel` of an smn concept: ROBOT finds a repeated label only if this ontology repeats the concept with an `rdfs:label`.

### The profile amends the default; it does not replace it

`robot report --profile FILE` **replaces** ROBOT's built-in profile with the
rules listed in `FILE`. It does not merge them. From 2025 until 2026-09-10
`robot-profile.yaml` was two lines —

```
INFO	missing_label
INFO	missing_definition
```

— so the report ran exactly two checks, both at a level `--fail-on ERROR`
cannot fail on, and the sixteen ERROR-level checks in the default profile
(`duplicate_label`, `illegal_use_of_built_in_vocabulary`,
`label_whitespace`, `deprecated_class_reference`, `multiple_labels`,
`missing_ontology_license`, …) never ran at all. The gate was green for
every commit in that window and could not have been anything else.
Verified 2026-08-10 (metasalmon hub, queue item B-44), fixed 2026-09-10.

`robot-profile.yaml` is now `report_profile.txt` copied out of the pinned
`tools/robot.jar` (ROBOT 1.9.8, 32 rules) with exactly two changes:

| rule | default | here | why |
|---|---|---|---|
| `missing_label` | ERROR | INFO | this ontology labels SKOS concepts with `skos:prefLabel`, which ROBOT does not read as a label; every `gcdfo:` subject carries one |
| `missing_definition` | WARN | INFO | definitions live in `iao:0000115` / `skos:definition`, which ROBOT does not read; WARN would not fail the build either, INFO is the level the repo had already chosen |

Nothing else differs, and that is enforced: `scripts/validation-selftest.sh`
(inside `make test`) extracts the default profile from the jar and fails if
`robot-profile.yaml` differs from it by anything other than those two
lines — including after a ROBOT upgrade that changes the default, which is
the signal to re-derive the file. ROBOT rejects comment lines in a profile
(`REPORT LEVEL ERROR '# …' is not a valid reporting level`), so the file
itself cannot say any of this; this section and the header of
`scripts/robot-quality-check.sh` are where it is said.

To re-derive after a ROBOT bump:

```bash
python3 -c 'import zipfile; print(zipfile.ZipFile("tools/robot.jar").read("report_profile.txt").decode())' \
  | sed -e 's/^ERROR\tmissing_label/INFO\tmissing_label/' -e 's/^WARN\tmissing_definition/INFO\tmissing_definition/' \
  > robot-profile.yaml
```

The self-test also proves the gate can fail: `tests/fixtures/robot/duplicate-label.ttl`
must exit 1 under this profile with `duplicate_label` as its only ERROR rule.
`tests/fixtures/robot/clash-with-smn.ttl` must pass the report alone and fail it together with smn.

## Known ROBOT Limitations with SKOS

### Missing Label Errors for SKOS Concepts

**Issue:** ROBOT reports 31 ERROR violations for SKOS concepts lacking `rdfs:label`.

**Root Cause:** ROBOT does not perform RDFS inference and doesn't recognize that `skos:prefLabel` is a subproperty of `rdfs:label` per W3C SKOS specification.

**Impact:** None - this is a tool limitation, not a modeling error:

- ✅ W3C SKOS compliant: `skos:prefLabel` is subproperty of `rdfs:label`
- ✅ OWL reasoning: All reasoners understand the relationship correctly
- ✅ SPARQL queries: SKOS-aware applications work correctly
- ✅ Semantic web tools: SKOS-compliant tools handle correctly

**Project default:** Mirror `skos:prefLabel` into `rdfs:label` for canonical ontology terms unless an explicit exception is documented in conventions.

**Baseline note:** Counts can change as ontology content evolves; treat static numbers below as historical context, not an invariant contract.

**Quality check:** Investigate any new missing-label errors and classify as either expected external-term noise or genuine local modeling drift.

### JFact Datatype Warning

**Issue:** `make reason-all` prints `A known datatype for http://www.w3.org/2001/XMLSchema#gYear cannot be found; literal will be replaced with rdfs:Literal`.

**Root Cause:** JFact does not know the datatype `xsd:gYear` and reads such a value as plain text.

**Impact:** None. No check runs JFact.

**Action:** This warning can be safely ignored.

## Expected Baseline Violations

Measured 2026-09-10 with the amended profile over `ontology/dfo-salmon.ttl`
(import closure resolved through the catalog). The counts before that date
in this section described the two-line profile and are gone; treat these as
historical context too, not as a contract.

### ERROR Level (0)

None, on this ontology alone and, since 2026-12-25, together with smn (0 ERROR and 35 WARN with smn 0.0.5). The first run of the restored profile found two `duplicate_label` rows:
`gcdfo:WildSalmonPolicy` and `gcdfo:WildSalmonPolicyTheme` shared a label. The
theme is now labelled "Wild Salmon Policy Assessment". An ERROR row fails
`make quality-check`, and therefore `make ci`; fix the term, not the profile.

### WARN Level (5) — reported, never fail the build

- **2 `annotation_whitespace`:** trailing space in the `skos:definition` of
  `gcdfo:AmberZone` and the `iao:0000115` of `gcdfo:UpperStockReferencePoint`
- **3 `missing_obsolete_label`:** the deprecated `gcdfo:IntegratedStatusBinary`,
  `gcdfo:IntegratedStatusFiveCategoryAlias` and
  `gcdfo:IntegratedStatusThreeCategory` lack the OBO `obsolete ` label prefix;
  an OBO convention this repo has not adopted, kept at WARN rather than
  downgraded so the choice stays visible. On 2026-12-25 there were 33, because a
  retired term keeps its label unless a term in use has the same one
  (`docs/CONVENTIONS.md`, section 6.7.3)

### INFO Level (54)

- **25 `missing_label`** (SKOS concepts with `skos:prefLabel` only) and
  **20 `missing_definition`** — the two downgraded rules
- **7 `missing_superclass`**, **2 `lowercase_definition`** — default INFO rules

## 3. Definition Property Recognition Issues

**Issue:** ROBOT reports missing definitions for terms that actually have definitions using different properties.

**Root Cause:** ROBOT's definition checking is limited and doesn't recognize all definition properties used in hybrid OWL+SKOS ontologies.

**Affected Terms:**

1. **Hybrid OWL+SKOS Concepts (7 terms):**

   - Use `skos:definition` instead of `rdfs:comment`
   - Examples: terms modeled with SKOS definition patterns in this ontology
   - ROBOT expects `rdfs:comment` for OWL classes

2. **BFO MIREOT Terms (3 terms):**

   - Use `oboInOwl:hasDefinition` instead of `rdfs:comment`
   - ROBOT may not recognize this property

3. **Darwin Core Terms (8 terms):**
   - External imports without local definitions
   - Expected and acceptable

**Impact:** None - all terms have appropriate definitions per W3C standards.

**Recommendation:** Document these as expected violations rather than changing the ontology to accommodate ROBOT limitations.

## Quality Monitoring

### Automated Checks

Use canonical project targets (`make test`, which runs `make term-kinds`, `make observed-target` and `make reason`, and `make quality-check`) for consistent quality checking.

### Regression Detection

When adding new terms:

1. Run ROBOT report before and after changes
2. Verify ERROR count doesn't increase beyond the accepted baseline in latest CI artifacts
3. Document any new violations and their acceptability
4. Update this document if new expected violations are identified

### Contributing Guidelines

Before submitting changes:

1. Run `make term-kinds` and `make observed-target` (`make test` runs both)
2. Check that new violations are documented as acceptable
3. Update ROBOT_SETUP.md if new expected violations are introduced

## Troubleshooting

### ROBOT Won't Start

- Ensure Java is installed and accessible
- Check that `tools/robot.jar` exists
- Verify file paths in commands are correct

### Unexpected Violations

- Compare against baseline expected violations in this document
- Document new acceptable violations
- Investigate genuine new issues

---

_Last updated: 2026-12-30_
_ROBOT version: 1.9.8_
