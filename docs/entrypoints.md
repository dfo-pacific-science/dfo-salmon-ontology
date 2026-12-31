# Entrypoints (What Is Actually Used?)

Purpose: one short, reliable map of what is canonical vs optional/deprecated.

## Run (human-facing)

- Start command(s): n/a (ontology repo; no long-running service)
- Local URL(s): n/a
- Required environment variables (names only, no secrets): none

## Local prerequisites

- Java 17, plus `make install-robot` and `make install-widoco`
- Python deps: `pip install -r scripts/requirements.txt`
  - `rdflib` is pinned there to the exact version CI installs, because it decides the bytes of `docs/gcdfo.jsonld` and CI rejects any post-`make ci` difference

## Build / Publish

- Canonical docs + artifacts refresh: `make docs-refresh`
  - regenerates WIDOCO HTML in `docs/`
  - regenerates `docs/gcdfo.{ttl,owl,jsonld}` from `ontology/dfo-salmon.ttl`
  - refreshes SKOS sections in `docs/index.html`
  - publishes `ontology/modules/` to `docs/modules/`: a copy of each module, named after the last part of its ontology IRI, and an HTML page for each vocabulary module, which `docs/index.html` links to
- Full CI-equivalent local run: `make ci`
- Supported way to stage regenerated artifacts locally: `make ci-sync-artifacts`
  - runs `make ci`, then stages every tracked path it regenerates, listed once in the Makefile as `CI_ARTIFACT_PATHS`: `docs/gcdfo.{ttl,owl,jsonld}`, `docs/index.html`, `docs/index-en.html`, `docs/modules/`, and the WIDOCO-owned `docs/provenance/`, `docs/resources/`, `docs/webvowl/` trees
  - that list is what CI's post-`make ci` clean-tree check enforces, so the two must not diverge; the CI failure message points here rather than repeating the paths
- WIDOCO only: `make docs-widoco`
  - internally builds `release/tmp/dfo-salmon-docs-input.ttl` via `make docs-widoco-input` (collapsed import closure for deterministic docs rendering)
  - then runs `scripts/normalize_webvowl_json.py` over `docs/webvowl/data/ontology.json` to stabilize OWL2VOWL's nondeterministic ids/ordering against the **working-tree** copy of that file — the previous local run, not necessarily the last commit; see [ADR-007](adr/007-webvowl-duplicate-node-disambiguation.md)
  - the recipe runs under `set -e`, so a normalizer or WIDOCO failure fails the build instead of printing success
  - and on failure a shell trap puts the pre-run bytes of `docs/webvowl/data/ontology.json` back, so a failed run cannot leave raw generator output sitting where the next run reads its baseline; see [ADR-011](adr/011-docs-widoco-restores-prerun-webvowl-baseline.md)
- Release snapshot (immutable docs version): `make release-snapshot VERSION=X.Y.Z`

### Deprecated optional utility flow (non-canonical)

- `python scripts/extract-term-tables.py`
  - local ad hoc utility only
  - not part of `make ci`
  - not part of `make docs-refresh`
  - not used for DSU/FADS sync

## Test

- Test command(s): `make test` (mapping-set structure + released terms + release checksums + theme coverage + alpha-lint + term kinds + observed and target + logic + module overlays + declared terms + repeated smn terms + SHACL + competency questions + validation self-test)
- Fast smoke: `make theme-coverage` or `make alpha-lint`
- Declared terms: `make declared-terms` — `scripts/check_declared_terms.py` refuses a `gcdfo:` or `smn:` name that nobody declares or that is retired, in the ontology, the modules, the shapes, the example data and the queries. The ontology may name its own retired terms, because it keeps them, and a module may retire its own concept, but no term in use, there or in the ontology, may still link to it, and no file may retire a term that another one or smn has in use. The prefixes `gcdfo:` and `smn:` must stand for their real addresses. A run that judges no name fails. `scripts/config/undeclared-terms.known.tsv` lists the names that stay undeclared for a stated reason and the files that may name them, and an exception that is no longer needed fails too.
- Repeated smn terms: `make repeated-smn-terms` — `scripts/check_repeated_smn_terms.py` compares each smn term that `ontology/dfo-salmon.ttl` repeats with the smn file that the build uses, and fails if the kind, definition, parents, domain, range, inverse, `skos:broader`, `skos:inScheme`, `skos:hasTopConcept` or `rdfs:isDefinedBy` here is not in smn. It does not compare labels, themes, comments and notes, because this ontology adds its own. It has to report its built-in wrong example correctly first
- SHACL: `make shacl-validate` — `scripts/shacl-validate.sh` runs `ontology/shapes/dfo-salmon-shapes.ttl` over `ontology/examples/sample-survey-data.ttl` with pyshacl (pinned in `scripts/requirements.txt`; ROBOT bundles no SHACL engine, see [ADR-012](adr/012-validation-gates.md))
  - the script writes the ontology and the data into one file first, because a rule asks which list a method is in
  - every shape must find a record in that example file; for another file, give its path to the script, and one shape that finds a record is enough
  - the shapes are SHACL core only, on purpose: a SHACL-AF construct is ignored silently by an engine that lacks it, and a silently vacuous shape is what this gate replaced
- Competency questions: `make competency-questions` — `scripts/run-competency-questions.sh` merges the ontology with the example data and executes each `ontology/sparql/competency/*.rq` **separately**, failing on any parse error (an undeclared prefix is one); one `SELECT` per file, every prefix declared in the file
  - it prints a row count per query, and a query that finds nothing fails, so the example data must hold an answer to every question
  - the addresses in the rows must equal the stored answer beside the query, `cq-*.expected.tsv`, column by column, with `-` for a cell that is not an address, so a new label, translation or definition changes nothing; change that file in the same commit when the answer should change
  - a row with no address fails: a question whose answer is a text or a number needs its own rule in the script first
- Validation self-test: `make validation-selftest` — `scripts/validation-selftest.sh` points each gate at a fixture under `tests/fixtures/` that is broken on purpose and asserts the gate fails **for the documented reason**: the SHACL gate on `tests/fixtures/shacl/invalid-survey-data.ttl` (exactly the violations that the file lists), the competency runner on `tests/fixtures/sparql/undeclared-prefix.rq`, and `robot report --profile robot-profile.yaml --fail-on ERROR` on `tests/fixtures/robot/duplicate-label.ttl` (exit 1, `duplicate_label` the only ERROR rule), and the observed and target check on `tests/fixtures/robot/observed-and-target.ttl` (it names only `ex:Bad`), and `scripts/robot-quality-check.sh` on `tests/fixtures/robot/clash-with-smn.ttl` (clean alone, two clashes together with smn), and `scripts/check-modules.sh` on `tests/fixtures/check-modules/` (three faults, no other), and `scripts/check-logic.sh` on `tests/fixtures/robot/contradiction.ttl` (it names only `ex:Bad`, the same file without its one wrong line passes, and an object property and an individual that contradict themselves are refused too); it also asserts `robot-profile.yaml` is ROBOT's own default profile with exactly `missing_label` and `missing_definition` downgraded to INFO
  - runs inside `make test`, so a gate that becomes vacuous again fails CI rather than waiting for a reader; the fixtures are not example data and must not be "fixed"
- ROBOT report: `make quality-check` — `scripts/robot-quality-check.sh` with `robot-profile.yaml`, which **amends** ROBOT's default profile (`--profile` replaces it, so the file carries all 32 default rules with two downgraded); see `docs/ROBOT_SETUP.md`
  - it runs two reports: one on `ontology/dfo-salmon.ttl` alone, and one on `release/tmp/dfo-salmon-docs-input.ttl`, which holds this ontology and smn (`make docs-widoco-input` writes it). The second one finds a second definition of an smn class or property, or a term with the label of another smn class or property. It does not see the labels and definitions that smn gives its concepts and concept schemes, because ROBOT does not read `skos:prefLabel` or `skos:definition`. `make repeated-smn-terms` finds another definition of a repeated concept; no check compares a label with the `skos:prefLabel` of an smn concept
- Released terms: `make released-terms` — `scripts/verify_released_terms.py` compares `ontology/dfo-salmon.ttl` and `ontology/modules/` with the Turtle files of every release in `docs/releases/`, also `modules/*.ttl` when a release has them, and fails if a published term vanished or changed kind with no row in `ontology/released-term-changes.csv`, or if a replacement (in a row, in `dcterms:isReplacedBy`, or in `rdfs:seeAlso` of a retired term) is a `gcdfo:` or `smn:` term that is not declared or is itself deprecated; it has to report its built-in known-bad fixture correctly before it reads the ontology. It also prints the terms whose definition differs from the last release, and does not fail on them
- Release checksums: `make release-checksums` — `scripts/verify_release_checksums.py` fails if a folder in `docs/releases/` has no `MANIFEST.sha256`, or if that file does not list each file in the folder except `index.html`, with the SHA-256 that it has. metasalmon and metasalmonpy read the same file. It has to report its built-in wrong example correctly first
- Observed and target: `make observed-target` — `scripts/check-observed-target.sh` merges the ontology with smn and fails if a class is both an observed value and a target or limit; it reads the merge because each file can be clean alone
- Logic: `make reason` — `scripts/check-logic.sh` runs the ELK reasoner on the ontology together with smn and fails if ELK finds a contradiction. It also writes the inferred ontology to `release/artifacts/elk-inferred.ttl`, which git ignores. It passes the usual mistakes in a new term, because neither ontology says that two classes exclude each other, and ELK ignores some statements, such as cardinalities and properties that exclude each other; [`docs/ROBOT_SETUP.md`](ROBOT_SETUP.md#basic-quality-checks) lists what was tested
- Mapping set: `make verify-mappings` — `scripts/verify_mappings.py` checks the structure of `mappings/gcdfo-to-smn.sssom.tsv` and refuses an `smn:` term that the smn release in `SMN_PIN` does not have, a `gcdfo:` term that `ontology/dfo-salmon.ttl` does not declare, a row with another prefix than these two, a wrong address for the prefix `gcdfo`, `smn` or `skos`, or a table with no rows; it always reads the pinned release, also when `SMN_FLAT_TTL` names another file, so it needs the network the first time, and it has to report its three known-bad files in `tests/fixtures/sssom/` correctly before it reads the mapping set
  - it also refuses a second row for the same pair of terms, and a row of a retired `gcdfo:` term that disagrees with the ontology: `skos:exactMatch` needs `dcterms:isReplacedBy` to that `smn:` term, and a close, broad or narrow match needs `rdfs:seeAlso`. A `skos:relatedMatch` may have no pointer. If a retired term has a row, every `smn:` term that it points to must have one; a retired term with no row is not compared
- Optional modules: `make check-modules`
  - the only check of each module together with core; most targets load `ontology/dfo-salmon.ttl`, which does not import the modules. `make declared-terms`, `make released-terms` and `make published-modules` also read the module files, each for its own question
  - merges each module with core — the documented contributor path, see [`ontology/modules/README.md`](../ontology/modules/README.md) — then runs eight checks: no minted `gcdfo:`/`smn:` class or property, minted individuals only as members of a scheme the module declares, no conflicting `skos:*Match` strengths, no IRI used as two kinds of term, `gcdfo:theme` coverage, no `skos:*Match` on an OWL class, no term that core or smn has retired, and a label and a definition on each `gcdfo:` term
  - the theme check is there because `make theme-coverage` loads core alone: a concept that moves out of `ontology/dfo-salmon.ttl` into a module would otherwise leave the theme rule behind with it
  - runs inside `make test`, so the modules are no longer excluded from validation; run it standalone when iterating on a module

- Published modules: `make published-modules` — `scripts/verify_published_modules.py` fails if a module has no file in `docs/modules/`, uses a `gcdfo:` term that neither `docs/gcdfo.ttl` nor `docs/modules/` declares, or has a concept or a scheme that is not an anchor on its page. It also fails if a `gcdfo:` term of `docs/gcdfo.ttl` has no entry in `docs/index.html`. Only the `id` of a real start tag counts as an entry
  - runs in `make ci` after `make docs-refresh`, and not in `make test`, because it reads what `make docs-refresh` writes; `make validation-selftest` proves that it fails on `tests/fixtures/modules/` and `tests/fixtures/module-page/`

- Version header: `make version-header` — `scripts/verify_version_header.py` fails if `docs/gcdfo.ttl` has the version of a release that it differs from or that `docs/releases/` does not have, or if a development version (`X.Y.Z-dev`) has an `owl:versionIRI`, or if a new version is not higher than every version in `docs/releases/`, also `0.0.999`
  - runs last in `make ci`, for the same reason as `make published-modules`; `make validation-selftest` proves that it fails on `tests/fixtures/version/`

## App Entry Points / Wiring

- Canonical ontology source: `ontology/dfo-salmon.ttl`
- Shared-layer ontology IRI import: `ontology/dfo-salmon.ttl` imports `https://w3id.org/smn`
- Shared-layer build resolution (default, local and CI): `make prepare-import-catalog` maps `https://w3id.org/smn` to the smn release commit pinned as `SMN_PIN` in the Makefile. It downloads the file once, to `release/tmp/smn-<commit>.ttl`. When the pin moves, update `object_source_version` in `mappings/gcdfo-to-smn.sssom.tsv` too; `make verify-mappings` fails until you do.
- Shared-layer resolution on request: `SMN_FLAT_TTL=<path to a flat smn file>` makes the build read that file instead, for example to test this ontology with an smn change that has no release. A neighbouring smn checkout is never used unless `SMN_FLAT_TTL` names it. Do not commit files generated that way.
- Namespace boundary policy (canonical): see [`README.md` — "Namespace Boundary and Shared-Layer Preference"](../README.md#namespace-boundary-and-shared-layer-preference).
- Locally-owned optional modules: `ontology/modules/alignment-main.ttl`, `ontology/modules/alignment-research.ttl` (alignment overlays) and `ontology/modules/vocabulary-pfma-subareas.ttl` (a vocabulary module: the 604 PFMA Subarea concepts) — none imported by core, each importing core, loaded by contributors alongside it, validated by `make check-modules`.
- Import direction is forced, not stylistic: `https://w3id.org/gcdfo/salmon` resolves and `https://w3id.org/gcdfo/salmon/modules/…` 404s, so a module can import core but core cannot import a module without a W3ID redirect PR. See [`ontology/modules/README.md`](../ontology/modules/README.md) and [ADR-009](adr/009-pfma-subarea-scheme-separation.md).
- Modules are published only in `docs/modules/`: `docs/gcdfo.{ttl,owl,jsonld}` and `docs/webvowl/` are built from `ontology/dfo-salmon.ttl` and its import closure, which do not hold them, and `docs/index.html` has only a link to the page of each vocabulary module. That is the point for `vocabulary-pfma-subareas.ttl`.
- A subarea address such as `https://w3id.org/gcdfo/salmon#PacificFisheryManagementSubarea12-14` opens `docs/index.html`, because a server never sees the part after the `#`. `forwardToModulePage()` in `docs/resources/gcdfo-enhancements.js` sends the browser on to the module's page.
- Optional metamodel/upper-level views are no longer owned here; use the shared SMN `ontology/views/` layer for that perspective.
- Boundary detail here is intentionally minimized; this file only records the import/wiring mechanics above.
- Runtime routes/handlers: none
- Background jobs: none

## UI Styling (docs site)

- Main HTML: `docs/index.html`
- CSS: `docs/resources/*.css`
- SKOS section generation/postprocess:
  - `scripts/generate_skos_section.py`
  - `scripts/postprocess_widoco_html.py`

## Release (manual)

1. Update ontology header metadata (`dcterms:modified`, `owl:versionInfo`, `owl:versionIRI`, `owl:priorVersion`)
2. Promote `CHANGELOG.md` `## [Unreleased]` to `## [X.Y.Z] - YYYY-MM-DD`
3. Run `make release-snapshot VERSION=X.Y.Z`, which also writes `MANIFEST.sha256`
4. Run `make ci` (or `make ci-sync-artifacts`), which fails if the snapshot is missing, and commit generated docs artifacts
5. Commit/push `docs/` + `docs/releases/X.Y.Z/`
6. After merge: annotated bare tag `X.Y.Z` on the merge commit, then `gh release create X.Y.Z --prerelease` with the changelog entry as the body
7. Open the next development version: `owl:versionInfo "X.Y.Z-dev"`, `owl:priorVersion` the release, `dcterms:modified` the date, no `owl:versionIRI`

Each new version is higher than every version in `docs/releases/` (`0.0.8 → 0.0.9 → 0.1.0 → …`).
That includes `0.0.999`, an old release from an abandoned beta numbering.
See `README.md` § CI + Release Workflow for the full command sequence.

## Canonical vs Non-canonical Output Paths

- Canonical published outputs: `docs/`, `docs/releases/X.Y.Z/`
- Non-canonical transient build outputs: `release/`
- Deprecated local-only term-table outputs: `release/artifacts/term-tables/`, `scripts/sparql/*-terms.rq`
- Deliberately broken fixtures for `scripts/validation-selftest.sh`: `tests/fixtures/{shacl,sparql,sparql-no-rows,sparql-wrong-answer,robot,modules,module-page,check-modules,version}/`. `make declared-terms` also looks up the names in `shacl/invalid-survey-data.ttl` and in `shacl/correct-surveys.ttl`, the one file there that must pass. The checks `declared-terms` and `verify-mappings` read their own, in `tests/fixtures/{declared-terms,sssom}/`; only the self-test reads `declared-terms/nothing-to-judge.ttl`
