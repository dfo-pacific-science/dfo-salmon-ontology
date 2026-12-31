# DFO Salmon Ontology - Changelog

> **Version-numbering note.** The sequence is `0.0.1 → 0.0.2 → … → 0.0.7 →
> 0.0.8 → 0.0.9 → 0.1.0`. The `[0.0.999]` entry dated 2026-01-30 is a
> **documented anomaly**, not a predecessor of 0.0.8: it recorded a short-lived
> pre-1.0 "beta" numbering experiment that was abandoned when 0.0.7/0.0.8 resumed
> the ordinary sequence. `docs/releases/0.0.999/` stays published. A program that
> sorts version numbers would take it as newer than 0.0.10, so the release after
> 0.0.9 is **0.1.0**. Do not re-adopt `0.0.99x` numbering.

## [Unreleased]

### Changed
- **smn 0.0.6 is the pinned shared layer.** `SMN_PIN` and the mapping set's `object_source_version` moved from 0.0.5. No DFO term changes.
  - The copy of `smn:Escapement` is under `smn:Abundance` and no longer under the BFO process, because smn made that change: escapement is a number of fish. A query for processes no longer returns it, and a query for abundances does. The copies of `smn:Population` and `smn:Deme` are also under `smn:Entity`.
  - smn 0.0.6 says exact match for `smn:AgeNotation`, `smn:AgeBasis` and `smn:AgeDimension`, as this ontology does, so `scripts/config/smn-differences.known.tsv` is empty.
  - smn keeps the parents of a class that it retires, and ROBOT refuses that. The second report of `make quality-check` now leaves out the parents that only smn gives to its own retired classes. A DFO class below a retired smn class is still an error, and `make validation-selftest` proves it.
  - Two smn classes, `smn:SalmonGroup` and `smn:Life-HistoryCharacteristic`, now have two comments each. The diagram shows one, and OWL2VOWL takes any of them, so two builds of the same ontology could differ and CI could refuse a correct branch. `scripts/normalize_webvowl_json.py` now takes the first one in sort order, and `make validation-selftest` proves it.

### Fixed
- **Each release now has checksums.** `docs/releases/X.Y.Z/MANIFEST.sha256` lists the SHA-256 of `gcdfo.ttl`, `gcdfo.owl`, `gcdfo.jsonld` and any `modules/*.ttl`, in the format of `sha256sum`. metasalmon and metasalmonpy use it to refuse a changed or broken release file; until now no release had one. `make release-snapshot` writes it, and the four published releases have it too, with no change to their files. `make release-checksums`, in `make test`, fails if a release has none, differs from it or holds another file that it does not list.
- **"Abundance data type" has its own address on the web page.** A comment stands directly above `gcdfo:AbundanceDataType` in `ontology/dfo-salmon.ttl`, and `scripts/generate_skos_section.py` took the first word of the comment for the name of the term. The page gave the term the address `####` in place of `#AbundanceDataType`. The script now skips comment lines.
- **`make quality-check` now also finds clashes with the classes and properties of smn.** ROBOT reports on one file without its imports, so a second definition of an smn class or property, or a term with the label of another smn class or property, passed. The target now runs the same report a second time, on a file that holds this ontology and the smn release in `SMN_PIN`. It fails if smn is not in that file, and `make validation-selftest` proves that it can fail. It does not see the labels and definitions that smn gives its concepts and concept schemes, because ROBOT does not read `skos:prefLabel` or `skos:definition`. `make compare-with-smn` finds another definition or label of a repeated concept, and warns if a `gcdfo:` term has the label of an smn concept.
- **A build no longer uses a neighbouring smn checkout without asking.** If `../salmon-domain-ontology/` existed, every target except `verify-mappings` read that file and not the smn release in `SMN_PIN`, so a local result, or a generated file, could differ from CI. `SMN_FLAT_TTL` is now empty by default. Set it to the path of an smn file to build against that file; the build then prints a warning.
- **The file on `main` no longer says that it is release 0.0.9.** GitHub Pages serves `docs/gcdfo.ttl` from `main`, and it had changed a lot since 0.0.9 with the same version. Between releases `owl:versionInfo` is now the next version with `-dev`, today `0.1.0-dev`, there is no `owl:versionIRI`, and `owl:priorVersion` is the last release. The web page says "Development version", and its list of changes compares with 0.0.9. Release 0.0.9 itself does not change. `make version-header`, in `make ci`, fails if a published file has the version of a release that it differs from, or of a release that `docs/releases/` does not have. It also fails if a new version is not higher than every version in `docs/releases/`, also 0.0.999. The release steps in `README.md` now make the snapshot before the last `make ci`, and have a new last step: open the next development version.
- **The 604 fishery subareas, and the other modules, are now on the website.** `make docs-refresh` copies each file in `ontology/modules/` to `docs/modules/<name>.ttl`, where `<name>` is the last part of its ontology IRI, and writes `docs/modules/pfma-subarea-vocabulary.html`, which lists the subareas under their areas. A browser that opens `https://w3id.org/gcdfo/salmon#PacificFisheryManagementSubarea12-14` now arrives at that subarea; before, it got a page that did not mention it. `gcdfo:PacificFisheryManagementSubarea` links to the published file instead of to GitHub. The core ontology, its serializations and the WebVOWL diagram stay without the 604 concepts (ADR-009). The addresses `https://w3id.org/gcdfo/salmon/modules/<name>` still need the W3ID rule in `docs/context/w3id.md`. `make published-modules`, in `make ci`, fails if a module uses a `gcdfo:` term that no published file holds.
- **The shapes, the example data and the competency questions now use terms that exist.** They named classes and properties that the ontology does not declare, so the SHACL rules matched only the repository's own example and all three questions found nothing. This entry adds, changes or removes no term.
  - The shapes and the example data use `smn:EscapementSurveyEvent`, which replaced `gcdfo:EscapementSurveyEvent` on 2026-03-15. The questions use the members of `gcdfo:WSPBiologicalStatusZoneScheme`, `smn:SurveyEvent` and its subclasses, `gcdfo:StockManagementUnit` and `gcdfo:hasConservationUnit`. They now return 3, 5 and 1 rows, and a question that finds nothing fails.
  - Question 1 now asks for other zones than before. `gcdfo:StockStatusZone` meant the Precautionary Approach zones (Healthy, Cautious, Critical, Status uncertain), which the ontology does not declare. The question finds the Wild Salmon Policy zones (Red, Amber, Green), the only ones that it does declare. `docs/tech-debt.md` records the open decision.
  - `make declared-terms` (`scripts/check_declared_terms.py`, inside `make test`) refuses an undeclared or retired `gcdfo:` or `smn:` name in the shapes, the example data and the queries. It reads its known-bad files first. `scripts/config/undeclared-terms.known.tsv` lists seven old names that a query exists to refuse, each with the files that may name it. In any other file the same name is refused.
  - `make shacl-validate` counts the records that each shape checks. It fails if a shape has none in the repository's example data, or if no shape has any in another file that a person gives it. `make validation-selftest` also proves that each lint query can report a problem.
  - In the example data, the records are named under `example.org` and no longer under `gcdfo:`. Its taxon link, to a GBIF page that does not exist, and its records of the type `dcterms:Document`, which Dublin Core does not have, are gone (next entry).
  - `scripts/sparql/missing-variable-decomposition.rq` listed five variable schemes that do not exist. It now lists the two that do. Its result does not change.
- **The data rules now check what real survey data can have: its methods.** They named eleven `gcdfo:` properties that the ontology does not declare, and the example data named three more. A rule that asked for one of them refused all real data, and the other rules checked nothing.
  - A survey names its enumeration method and its estimate method with `sosa:usedProcedure`, the standard property. `gcdfo:usesEnumerationMethod` and `gcdfo:usesEstimateMethod` were never published. One rule asks for a method from `gcdfo:EnumerationMethodScheme`, and one for a method from `gcdfo:EstimateMethodScheme`.
  - The rules for the other nine properties are deleted until a data set needs them: visits, reach coverage, visibility, observer efficiency, percent of river swum, and the stock, survey event, value and unit of an escapement estimate. The example data no longer has the 14 names, the two estimate records that had no other content, or the three document records that only those names linked to. `docs/tech-debt.md` says where the old rules and definitions are.
  - `make shacl-validate` gives the engine the ontology and the data as one file. `make validation-selftest` compares the full list of violations in its broken file: a survey with two enumeration methods and no estimate method is refused, and so is `gcdfo:ExpansionFactor` as a method.
- **`docs/CONVENTIONS.md` section 2.5 showed a SHACL pattern that rejects all data.** It required every survey to be a snorkel survey. It now shows a conditional pattern. ADR-005 in `docs/ADR.md` no longer says that SHACL assigns estimate types.
- **The contributor documents no longer ask for a reasoner check.** `docs/ROBOT_SETUP.md`, `docs/CONVENTIONS.md` and the pull request template sent people to a reasoner, which reports success for the usual mistakes in a new term. They now ask for `make term-kinds` and `make observed-target`. They also named `robot validate`, a command that ROBOT does not have, and a JFact warning about `gcdfo:EstimateType` that JFact no longer prints.
- **There is one set of decision records, `docs/adr/`.** `docs/ADR.md` gave the same numbers to other decisions. It is now `docs/attic/ADR-2025.md`, marked historical, and the links go to `docs/adr/`. Entries in this file that name `docs/ADR.md` mean that file. `README.md` no longer names a `work/` folder that this repository does not have.

- **The validation layer was inert; it now runs, and can be shown to fail.**
  Three quality gates this repo documented (ADR-005, ADR-009, ADR-010 in
  `docs/ADR.md`) had never executed. Verified 2026-08-10 in the metasalmon
  hub (queue item B-44), fixed here.
  - **SHACL.** Nothing ran `ontology/shapes/dfo-salmon-shapes.ttl`. The first
    run, over the repo's own `ontology/examples/sample-survey-data.ttl`, found
    7 violations: the snorkel-specific and aerial-specific shapes both used
    `sh:targetClass` on every escapement survey event, so every event had to
    be a snorkel survey *and* an aerial survey, and `countUnitIRI` demanded an
    `xsd:anyURI` literal where the data gives an IRI node. The two
    method-specific shapes now use a SHACL-core implication (`sh:or` of
    "not that method" and the method's constraints) so they apply only to
    events of their method. The entry above about methods deletes both, and also the
    rule for the count unit. `make shacl-validate` (`scripts/shacl-validate.sh`, pyshacl,
    pinned in `scripts/requirements.txt`) runs the shapes over the example
    data inside `make test`. The shapes deliberately use no SHACL-AF
    construct: an engine without SHACL-AF ignores one silently and reports a
    vacuous pass. [ADR-012](docs/adr/012-validation-gates.md).
  - **Competency questions.** `ontology/sparql/example-competency-questions.rq`
    held three `SELECT`s in one file, which no SPARQL engine parses
    (`Encountered "PREFIX" ... Was expecting <EOF>`), so none of the three had
    ever run. Split into `ontology/sparql/competency/cq-0{1,2,3}-*.rq`, each
    declaring its prefixes and unchanged in what it asks;
    `make competency-questions` (`scripts/run-competency-questions.sh`)
    executes each separately against the ontology merged with the example
    data and fails on any parse error. All three returned zero rows, because
    they named terms that the ontology does not declare; the entry above
    corrects that.
  - **ROBOT report.** `robot report --profile` *replaces* the default
    profile, and `robot-profile.yaml` listed two INFO rules, so
    `--fail-on ERROR` had run two checks that cannot fail since 2025 and
    dropped the sixteen ERROR-level checks in ROBOT's default profile. The
    file is now the default profile from the pinned ROBOT 1.9.8 jar with
    exactly `missing_label` and `missing_definition` downgraded to INFO, and
    `make validation-selftest` fails if it ever differs from the default by
    more than those two lines. The re-enabled checks found
    one defect, `duplicate_label`, which the label change below fixes.
  - **`scripts/robot-quality-check.sh` could not report a failure.** Under
    `set -e` a ROBOT exit of 1 killed the script before its ERROR branch, so
    a failing gate printed nothing. The call is now wrapped so the branch is
    reachable, and it prints the failing rows.
  - **A self-test proves each gate can fail.** `make validation-selftest`
    (`scripts/validation-selftest.sh`, inside `make test`) points each gate
    at a fixture under `tests/fixtures/` that is broken on purpose and
    asserts it fails for the documented reason: every listed SHACL message
    present and the aerial control node absent, the undeclared-prefix query
    rejected, and `duplicate_label` the only ERROR the profile raises on the
    duplicate-label fixture. Shown to go red against the pre-fix shapes and
    the pre-fix profile before it was wired in.

- **`gcdfo:StockAssessmentTheme` is now labelled "Stock Assessment Models and Metrics".** Its label was "Stock Assessment", and `smn:StockAssessment`, the activity, is "Stock assessment", so a search returned two terms that only a capital letter told apart. The new label follows the definition of the theme. It does not say "Methods", because a term search that looks for that word, as metasalmon does, would then offer the theme as a method. The IRI and the definition do not change.
- **`gcdfo:WildSalmonPolicyTheme` is now labelled "Wild Salmon Policy
  Assessment".** It shared the label "Wild Salmon Policy" with
  `gcdfo:WildSalmonPolicy`, the policy itself, which keeps that name. The new
  label follows the theme's definition ("Conservation Unit based stock
  assessment methods, metrics, and metadata"). The IRI and the definition do not
  change.
- **`gcdfo:StockStatusZoneScheme` is now marked as retired.** This list is published, but it holds no zone, and nothing told software that it is old. It now has `owl:deprecated`, `rdfs:seeAlso gcdfo:WSPBiologicalStatusZoneScheme` and a note. It does not have `dcterms:isReplacedBy`, because the meaning is not the same: in releases 0.0.2 and 0.0.999 it was the "Controlled vocabulary for stock status zones under the Precautionary Approach". The IRI, the label and the definition do not change. The website no longer shows a second, milder "legacy" banner above that note.
- **`gcdfo:StockStatusZoneScheme` no longer has `skos:exactMatch gcdfo:WSPBiologicalStatusZoneScheme`, because that statement was false.** Release 0.0.2 published both lists side by side, one for the zones of the Precautionary Approach and one for the "biological status zones under the Wild Salmon Policy". On 2026-02-18 the first list was changed into an alias of the second, and releases 0.0.8 and 0.0.9 have the match. Software that used it could read old Precautionary Approach data as Wild Salmon Policy data.
- **`gcdfo:BroodYear` points to the DataONE brood year, `odo:SALMON_00000520`, with `rdfs:seeAlso`.** It was a `skos:closeMatch`. A SKOS match says that both ends are concepts, and the DataONE term is a class. [smn pull request 65](https://github.com/salmon-data-mobilization/salmon-domain-ontology/pull/65) proposes the same change for `smn:BroodYearBasis` and declares the DataONE term as a class. With that version of smn, `make check-modules` refuses the old link.
- **Six rows of `mappings/gcdfo-to-smn.sssom.tsv` said "Migrated verbatim", but the definitions are not the same text.** The rows are `gcdfo:AgeNotation`, `AgeBasis`, `AgeDimension` and their three lists. They now say "Same meaning; smn reworded the definition." We compared each gcdfo definition with the one in smn release 0.0.5. All six stay `skos:exactMatch`. The description of the mapping set now says that an exact match is a term that smn migrated verbatim or reworded with the same meaning.
  - An exact match between two lists says nothing about their entries. The three lists have 11 entries, with the same names in both ontologies. Three of these entries are an exact match. The other eight stay `skos:closeMatch`, because smn adapted their definitions.
  - smn release 0.0.5 itself still says `skos:closeMatch` for `AgeNotation`, `AgeBasis` and `AgeDimension`. smn changed this to `skos:exactMatch` after that release (smn commit `688164d`).
  - The entry for release 0.0.9 below has the same mistake. It says that smn migrated all 19 exact matches verbatim.

### Added
- **A review on GitHub now folds the generated files.** `.gitattributes` marks `docs/gcdfo.*`, the two index pages, `docs/modules/`, `docs/provenance/`, `docs/webvowl/` and `docs/releases/` as generated. They are 9.3 of the 12.5 MB in git. `docs/resources/` is not marked, because it also holds two hand-written files.
- **21 published terms that had left the ontology are back as retired terms.** Releases 0.0.2, 0.0.999 and 0.0.8 published them. 17 left with no note that names them, and the four object properties below left with a note that pointed to smn properties that the smn release file does not have. Each of the 21 is now `owl:deprecated`, has a notice, and points to the term to use. Nobody should use one for new data. The classes have no parent, and 13 of them have a label that starts with "obsolete", because the ROBOT report refuses what those terms had before (`docs/CONVENTIONS.md`, section 6.7.3).
  - Eight have `dcterms:isReplacedBy`, because the replacement has the same definition word for word: `gcdfo:Escapement`, `EscapementMeasurement` (now `smn:EscapementEstimate`), `EscapementSurveyEvent`, `ObservedRateOrAbundance`, `ReportingOrManagementStratum`, `SalmonOriginScheme`, `TotalExploitationRate`, and `AlgorithmThreshold` (now `gcdfo:WSPRapidStatusAlgorithmThreshold`).
  - Nine have only `rdfs:seeAlso` to the smn term that took their place in March 2026, because the smn definition is not the same: `gcdfo:ExploitationRate`, `IndicatorRiver`, `LimitReferencePoint`, `MetricBenchmark`, `ReferencePoint`, `Stock`, `StockAssessment`, `SurveyEvent` and `TargetOrLimitRateOrAbundance`.
  - The four object properties that 0.0.9 removed (`gcdfo:hasFeatureOfInterest`, `hasObservationResult`, `usesObservationProcedure`, `isSampleOfStratum`) have `rdfs:seeAlso` to the SOSA property that each one is a subproperty of. The 0.0.9 notes sent readers to the smn twins, which are only in smn's research module.
  - `gcdfo:WSPMetricScheme`, from 0.0.2 only, stays removed. It was a list with no members, and its row in `ontology/released-term-changes.csv` records that.
- **`make released-terms`, in `make test`**, fails if a published term vanishes or changes kind with no row in `ontology/released-term-changes.csv`, or if a replacement is a `gcdfo:` or `smn:` term that is not declared or is deprecated. It also reads the module files of a release, for the releases that have them. It is the smn check of the same name, adapted, and it has to report its own known-bad fixture correctly first. The file starts with four rows: the removal above, and `gcdfo:BroodYear`, `gcdfo:CatchYear` and `gcdfo:YearBasis`, which changed from class to concept in 0.0.8. `docs/CONVENTIONS.md` section 6.7.3 says how to retire a term.
- **`make compare-with-smn`, in `make test`, compares this ontology with the smn release that the build uses.** It fails if the two ontologies give a pair of terms a different `skos:*Match`, in either direction, or if a copy of an smn term in `ontology/dfo-salmon.ttl` makes a statement that smn does not make, such as another label, definition or parent, except the additions that `docs/CONVENTIONS.md` section 2.3.11.1 allows. It also fails if smn has retired a term that a match names, or that a copy still shows as in use. It warns if a `gcdfo:` and an `smn:` term in use have the same label and no mapping row; there are three such pairs today. `scripts/config/smn-differences.known.tsv` can list a difference that stays for a stated reason; it is empty. That section now says what a copy of an smn term may leave out or add. No term changes.
- **`make check-modules` fails when a module uses a retired term** (check F). Core declares its retired terms again, so the check that caught them before, which looks for terms that core does not declare, no longer sees them. [ADR-008](docs/adr/008-alignment-overlays-follow-core-to-smn.md) has a note on this.
- **`make declared-terms` now also reads the ontology and its modules, and `make verify-mappings` also looks up the `gcdfo:` side of each mapping row.** An invented parent, match or broader concept passed every check and went out with the published files. The new lookup found one: `gcdfo:COSEWICStatusScheme` names `gcdfo:COSEWICStatusCategory` as its top concept, and nothing declared that term. The entry about the COSEWIC status list, below, declares it. `make declared-terms` also judges an address that ends in `/` or that looks like a version, unless it stands where such an address belongs, and then one that looks like a salmon vocabulary must be the real one. `https://w3id.org/smn` with no `/` at the end is the ontology and not its terms, so a query with it in a text fails. It refuses another address for the prefix `gcdfo` or `smn`. It lets a module retire its own concept, but not a term that another file or smn has in use, and the ontology may not name a term that only a module retires. `make verify-mappings` also refuses a row whose subject is not a `gcdfo:` term or whose object is not an `smn:` term, a wrong address for the prefix `gcdfo`, `smn` or `skos`, and a table with no rows.
- **`make verify-mappings` now refuses a mapping row that disagrees with the ontology about a retired term.** The row in `mappings/gcdfo-to-smn.sssom.tsv` and the pointer in `ontology/dfo-salmon.ttl` say how near the two meanings are, and nothing compared them. A `skos:exactMatch` now needs `dcterms:isReplacedBy` to the same smn term, and a close, broad or narrow match needs `rdfs:seeAlso` (`docs/CONVENTIONS.md`, section 6.7.3). A `skos:relatedMatch` may have no pointer. The check also refuses two rows for the same pair of terms, which a careless merge can leave. All 31 rows pass, and 30 of them have a retired term. A retired term with no row is not compared.
- **A check that judged no term now fails.** `make declared-terms`, `make alpha-lint` and `make check-modules` print how many terms they judged. A file with no term to judge passed the first one, and passed the label check of the second.
- **The rule for a new meaning is written down.** An address keeps its meaning, and a new meaning gets a new address (`docs/CONVENTIONS.md`, section 6.7.3). `make released-terms` now prints the terms whose definition differs from the last release, today 16 of 210, so that a person can decide for each one. The same words in another language, or with no language, count as different. It does not fail on them.
- **`make alpha-lint` refuses a `gcdfo:` term with no label or no definition, and `make check-modules` does the same for the modules.** Such a term passed every check, because the ROBOT report gives both only as INFO. The text must be in the properties of its kind (`rdfs:label` and `iao:0000115` for a class or property, `skos:prefLabel` and `skos:definition` for a concept or scheme), with a language tag, and a term has one definition, in one language, also when it has both definition properties. All terms pass today. `docs/CONVENTIONS.md` now says that a SKOS concept must have a definition; it said "recommended". A source stays optional.
- **Each of the three competency questions must now give its exact answer.** `make competency-questions` passed when a question found any row, so question 1 still passed when `gcdfo:AmberZone` left its list. The addresses of the right rows are now in `ontology/sparql/competency/cq-*.expected.tsv`. A change to a label or a definition does not break the check. An address in another column does, and a question whose answer is a text or a number fails until the script has a rule for it.
- **Three check queries now have a known-bad case.** `make validation-selftest` proves that `theme-coverage.rq`, `conflicting-mapping-strength.rq` and `declared-owned-schema-iris.rq` can still find a fault. Before, a change that broke one of them passed.
- **Corrections in the contributor documents.** `AGENTS.md` and the pull request template say that an agent never approves a term, a mapping or a check that it wrote. The checklists ask for a domain or range only when it is always true. The checklist for a new term names `rdfs:isDefinedBy` as required and the source of the definition as optional. `docs/CONVENTIONS.md` asks for the approval of the maintainer and not of two reviewers. The six class, property and concept names that it gives as naming examples now exist in the ontology, and it says that many other names in its examples are invented.
- **The web page now has an entry for every `gcdfo:` term.** `gcdfo:theme`, `gcdfo:iadoptEntity`, `gcdfo:iadoptProperty`, `gcdfo:iadoptConstraint` and `gcdfo:usedProcedure` had none, so their addresses opened the top of the page. The page now lists the annotation properties, and also 34 outside ones that this ontology or smn uses or declares, such as `skos:altLabel`. `make published-modules`, in `make ci`, fails if a term has no entry, or if the page of a module has none for its scheme.
- **The address of a term now opens the page at that term.** The browser went to the entry, and then the page folded some lists and became shorter, so the reader saw an entry thousands of pixels further down. `docs/resources/gcdfo-enhancements.js` now goes to the entry again each time the height changes, until the page has settled or the reader does something. A reload also opens the page at the term. The back button is left to the browser.
- `gcdfo:EnumerationMethod` is declared again, with the IRI and definition it
  had in releases 0.0.2 and 0.0.999. It is a `skos:Concept` and a
  `sosa:Procedure`, the top concept of `gcdfo:EnumerationMethodScheme`, and
  `skos:exactMatch smn:EnumerationMethod`: smn minted that concept from this
  one, and the two definitions are word for word the same. Ruled by Brett
  Johnson on 2026-10-23 (hub item B-76): both method branches stay in this
  ontology. `mappings/gcdfo-to-smn.sssom.tsv` carries the match as a row. See
  [ADR-010](docs/adr/010-gcdfo-method-scheme-top-concepts.md). metasalmon and
  metasalmonpy already map the NuSEDS value "Based on Angling Catch" to this
  IRI, which no release since 0.0.8 had declared.
- `gcdfo:PacificFisheryManagementSubarea`, an `owl:Class`, and
  `gcdfo:PacificFisheryManagementSubareaScheme`, a SKOS controlled vocabulary of
  the **604** Subareas that Schedule 2 of the *Pacific Fishery Management Area
  Regulations, 2007* (SOR/2007-77) carves out of the prescribed management
  Areas, plus one `skos:Concept` per Subarea
  (`gcdfo:PacificFisheryManagementSubarea1-1` …
  `gcdfo:PacificFisheryManagementSubarea142-2`). The Area vocabulary added above
  gave a record a way to say *which Area*; below the Area, DFO fisheries data is
  routinely reported at Subarea resolution (a fishery notice opens "Subareas
  13-1, 13-12 to 13-17"), and there was no IRI for any of it.
  - **Structure mirrors the Area vocabulary.** Each concept carries
    `skos:prefLabel`, `skos:altLabel` (`Subarea A-N`, `PFMA Subarea A-N`),
    `skos:notation`, a regulation-grounded `skos:definition`, a `skos:scopeNote`
    naming the parent Area's published DFO locality, `skos:inScheme`, and two
    `iao:0000119` definition sources. Members are typed
    `a gcdfo:PacificFisheryManagementSubarea , skos:Concept`, the same
    class-plus-value-list pattern as the Areas, and the scheme is flat with no
    `skos:hasTopConcept`.
  - **Composition with the Areas.** Every Subarea carries `skos:broader` to its
    parent Area concept — 604 links, no dangling references, exactly one parent
    each, spread over the 42 Areas that Schedule 2 subdivides. `skos:broader` is
    already this ontology's idiom for concept hierarchy, including across
    namespaces (`skos:broader smn:MeasurementContext`), so no new relation was
    needed. Subareas are held in a **separate scheme** rather than added to
    `gcdfo:PacificFisheryManagementAreaScheme`: the Area scheme is usable as a
    value set for a column that holds a PFMA, and folding 604 finer-grained
    concepts into it would have silently widened that set. See
    [ADR-009](docs/adr/009-pfma-subarea-scheme-separation.md).
  - **The class is a sibling, not a subclass.** `gcdfo:PacificFisheryManagementSubarea`
    is `rdfs:subClassOf smn:ReportingOrManagementStratum`, alongside
    `gcdfo:PacificFisheryManagementArea` rather than beneath it. Section 1 of the
    Regulations defines a Subarea as "a subdivision of a management area" — a
    part, not a kind — so subclassing would have asserted that every Subarea *is*
    an Area.
  - **Why all 604 and not the four the worked example needs.** Under Brett's
    standing rule **Q6-4, "mint from the source vocabulary always"**: where an
    authority documents a vocabulary, the documented enumeration is what gets
    minted, not the subset a dataset happens to have observed. The same rule
    governs `PKE` and the sea-type life-history term, so this is applied policy
    rather than a scope judgement re-made per vocabulary. See
    [ADR-009](docs/adr/009-pfma-subarea-scheme-separation.md).
  - **Source, and how the count was established.** Paragraph (b) of each of the
    48 items of Schedule 2, read from the Justice Laws XML, consolidation current
    to 2026-06-21, last amended 2017-04-13, retrieved 2026-08-25. The count is
    **604**, distributed over **42** Areas; the remaining six (21, 22, 103, 109,
    110, 111) are not subdivided by the instrument at all.
  - **What could not be done the way the Areas were done.** The Area list was
    confirmed against a second, independent DFO listing. No such listing exists
    for Subareas: DFO's area pages carry maps only and refer the reader back to
    these Regulations for the written Subarea descriptions, the per-area map PDFs
    have no extractable text, and DFO's `gisp.dfo-mpo.gc.ca` Pacific Fishery
    Management Areas map service no longer resolves (NXDOMAIN). The extraction
    was instead checked against two further renderings of the *same* instrument —
    the Justice Laws HTML consolidation of Schedule 2, and the French
    consolidation (ANNEXE 2), which enumerates the identical 604 sous-secteurs
    under the identical 48 secteurs. Three renderings agree on the identifier set
    exactly. That is a weaker claim than the Areas' two-source agreement, and the
    scheme's `skos:scopeNote` says so rather than implying parity.
  - **Numbering is not contiguous.** Subarea numbers run from 1 within their Area
    in every case but one: Area 2 runs 2-1 to 2-19 and then 2-31 to 2-100, with
    no 2-20 to 2-30 (confirmed in both language versions). So the contiguity
    argument that made the *Area* extraction self-checking is unavailable here,
    and a scope note records that too.
  - **No geometry.** Schedule 2 delimits each Subarea with prose about
    coordinates, parallels, meridians and shorelines. These concepts identify and
    label Subareas; they do not delimit them. `skos:notation` is a plain string
    (`"12-14"`), not the `xsd:integer` the Areas use, because a Subarea
    identifier is a compound code rather than a number.
  - **The 604 concepts live in their own file**,
    `ontology/modules/vocabulary-pfma-subareas.ttl`, which imports
    `https://w3id.org/gcdfo/salmon` and is loaded alongside it. Only the class
    stays in `ontology/dfo-salmon.ttl`, which gains 19 lines rather than
    10,305. **No generated artifact changes**: `docs/index.html`,
    `docs/gcdfo.{ttl,owl,jsonld}` and `docs/webvowl/data/ontology.json` are built
    from the core file and its import closure, and the module is outside it. Held
    in core the vocabulary cost 206,124 inserted lines, of which 98,685 were the
    WebVOWL graph — 604 extra nodes in a diagram meant for humans. The import
    points module→core and not the reverse because
    `https://w3id.org/gcdfo/salmon/modules/…` returns 404 (the W3ID `.htaccess`
    matches the ontology IRI and a `X.Y.Z` version pattern only), so importing it
    from core would put an unresolvable `owl:imports` into the published
    `docs/gcdfo.ttl`. See
    [ADR-009](docs/adr/009-pfma-subarea-scheme-separation.md) and
    `docs/tech-debt.md`. The class carries a `skos:scopeNote` naming the module
    and an `rdfs:seeAlso` to it on GitHub; both reach the published RDF
    (`docs/gcdfo.{ttl,owl,jsonld}`) but **not** the published HTML, because
    WIDOCO renders neither annotation for a class — a gap recorded in
    `docs/tech-debt.md` along with the standalone vocabulary page that would
    close it, designed in ADR-009 and deliberately not built here.
- **The COSEWIC status list has its values.** `gcdfo:COSEWICStatusScheme` was published without an entry, and its top concept, `gcdfo:COSEWICStatusCategory`, did not exist. That concept and the seven categories are now declared: `gcdfo:COSEWICExtinct`, `COSEWICExtirpated`, `COSEWICEndangered`, `COSEWICThreatened`, `COSEWICSpecialConcern`, `COSEWICDataDeficient` and `COSEWICNotAtRisk`. The definitions of the seven are the text of COSEWIC, word for word, and the definition of `gcdfo:COSEWICStatusCategory` is our own. The codes (X, XT, E, T, SC, DD, NAR) are in `skos:notation`. The names in `draft/dfo-salmon-draft.ttl` have no `COSEWIC` in them. They have it here, because the Species at Risk Act uses the words extirpated, endangered, threatened and special concern for legal statuses, and this ontology has another "data deficient", `gcdfo:IntegratedStatusDataDeficient`.
- `gcdfo:PacificFisheryManagementAreaScheme`, a SKOS controlled vocabulary of the
  **48** Pacific fishery management areas, plus one `skos:Concept` per area
  (`gcdfo:PacificFisheryManagementArea1` … `gcdfo:PacificFisheryManagementArea142`).
  `gcdfo:PacificFisheryManagementArea` has existed as an `owl:Class` since the
  route-coverage batch, but the value list did not, so nothing could say *which*
  area a record referred to. Each concept carries `skos:prefLabel`,
  `skos:altLabel` (`Area N`, `PFMA N`), `skos:notation "N"^^xsd:integer`, a
  regulation-grounded `skos:definition`, `skos:inScheme`, and two `iao:0000119`
  definition sources. Members are typed `a gcdfo:PacificFisheryManagementArea ,
  skos:Concept`, the same class-plus-value-list pattern already used by
  `gcdfo:IntegratedStatusOutcome` and `gcdfo:ConfidenceCategory`; the scheme is
  flat, with no `skos:hasTopConcept`, following `:BenchmarkLevelScheme`.
  - **Source and completeness.** The list is the enumeration in Schedule 2
    (Management Area Boundary Descriptions) of the *Pacific Fishery Management
    Area Regulations, 2007* (SOR/2007-77), consolidation current to 2026-06-17,
    last amended 2017-04-13, taken from the Justice Laws XML and retrieved
    2026-08-17. Schedule 2 numbers its items 1–48 contiguously, which is what
    makes the extraction verifiable; the resulting area set (1–29, 101–111, 121,
    123–127, 130, 142) was cross-checked term-for-term against DFO's own
    published area listing at
    <https://www.pac.dfo-mpo.gc.ca/fm-gp/maps-cartes/areas-secteurs/index-eng.html>,
    which lists the identical set. The two sources agree, so the vocabulary is
    complete rather than partial. Each concept also records that page's
    "Description" text as a `skos:scopeNote` (Areas 21 and 22 share one map
    sheet there, and the page gives 108 and 109 the same description; both are
    transcribed as published).
  - **Scope decision: Areas only — since superseded.** Schedule 2 further
    divides these Areas into 604 numbered Subareas (for example, Subarea 12-14).
    Subareas were deliberately not minted here, and the scheme's
    `skos:scopeNote` said so, so the vocabulary was complete *for Areas* and
    explicitly silent about Subareas rather than silently short. That separate
    decision has since been taken the other way (Brett, 2026-08-24, under Q6-4
    "mint from the source vocabulary always"): Subareas are now minted in their
    own scheme, and the scope note has been rewritten to point at it. This bullet is kept because it records what the Area scheme
    claimed while it claimed it — nothing about the Areas themselves changed.
  - **What this does not resolve.** A second `skos:scopeNote` records that these
    regulated numbered areas are *not* the four coarse DFO Pacific Region salmon
    Areas (`SOUTH COAST`, `NORTH COAST`, `FRASER AND INTERIOR`,
    `YUKON AND TRANSBOUNDARY`) that some DFO source systems carry in a
    `DFO_AREA` column. That coarser stratum is a different unit at a different
    granularity and still has no term in this ontology; see issue #67.

### Removed
- **Four rows of `mappings/gcdfo-to-smn.sssom.tsv` that pointed to properties that are not in the smn release file.** Release 0.0.9 removed four `gcdfo:` properties and said to use their smn twins, but those are only in smn's exploratory research module (`https://w3id.org/smn/modules/alignment-research`), which the smn release file does not include. Use the SOSA property that was the parent of each one: `sosa:hasFeatureOfInterest` for `gcdfo:hasFeatureOfInterest`, `sosa:hasResult` for `gcdfo:hasObservationResult`, `sosa:usedProcedure` for `gcdfo:usesObservationProcedure`, and `sosa:isSampleOf` for `gcdfo:isSampleOfStratum`. `make verify-mappings` now refuses a row whose `smn:` term is not in the smn release that `SMN_PIN` names, and an `object_source_version` that names another commit.
- `docs/webvowl/data/ontology.stamp`, the orphaned output of the pre-normalizer
  WebVOWL stabilization approach. It recorded a merged-input + WIDOCO-version
  hash so `scripts/stabilize_webvowl_output.py` could restore prior
  `ontology.json` bytes on an unchanged input. PR #78 removed that script from
  the `docs-widoco` recipe in favour of `scripts/normalize_webvowl_json.py` but
  left both the script and the stamp behind, so the file had no writer and no
  reader: `grep -rn stabilize_webvowl_output` and `grep -rn ontology.stamp`
  return nothing outside the dead script itself, and `make ci` run twice leaves
  the stamp byte-identical and untouched. It was frozen at
  `widoco-1.4.25:a70a3d52…` since 2026-03-15.
- `scripts/stabilize_webvowl_output.py`, the stamp's only writer and the last
  live-looking trace of that approach. Nothing has invoked it since PR #78
  removed it from the `docs-widoco` recipe; `scripts/normalize_webvowl_json.py`
  is the single active path, described in `docs/entrypoints.md` and
  [ADR-007](docs/adr/007-webvowl-duplicate-node-disambiguation.md).

### Changed
- **The 28 `gcdfo:` age and year terms are retired in favour of their smn terms.** They are the lists `AgeNotationScheme`, `AgeBasisScheme`, `AgeDimensionScheme`, `AgeClassValueScheme` and `YearBasisScheme` and the 23 concepts in them. Every address stays, with its definition, its list and its `skos:broader` link. Each term is `owl:deprecated`, has a notice, and points to one smn term, by the match strength in `mappings/gcdfo-to-smn.sssom.tsv`.
  - Six have `dcterms:isReplacedBy`, because the meaning is the same: `gcdfo:AgeNotation`, `AgeBasis`, `AgeDimension`, `AgeNotationScheme`, `AgeBasisScheme` and `AgeDimensionScheme`.
  - The other 22 have only `rdfs:seeAlso`, because they are a close match: `gcdfo:AgeClassValueScheme` (its row in the mapping table was `skos:exactMatch` and is now `skos:closeMatch`, because smn words the list differently), `YearBasisScheme`, `YearBasis`, `BroodYear` (now `smn:BroodYearBasis`), `CatchYear` (`smn:CatchYearBasis`), `ReturnYear` (`smn:ReturnYearBasis`), `GilbertRichAgeNotation`, `EuropeanAgeNotation`, the three age bases, the three age dimensions, `AgeClassValue`, and `Age1YearClass` to `Age7YearClass` (`smn:AgeClassValue1` to `smn:AgeClassValue7`).
  - `gcdfo:hasYearBasis` now asks for `smn:BroodYearBasis`, `smn:CatchYearBasis` or `smn:ReturnYearBasis`, and `make alpha-lint` refuses every other value, also a retired `gcdfo:` one. The two lint queries about `skos:*Match` no longer wait for `gcdfo:YearBasisScheme`, so they always run. `gcdfo:GenerationalAverageAbundance` has the constraint `smn:ReturnYearBasis` instead of `gcdfo:ReturnYear`.
  - **For users:** old data keeps working. metasalmon, the R package, warns about the old terms after it takes in the next release.
  - `docs/index.html` now shows the notice of a deprecated SKOS concept.
- `mappings/gcdfo-to-smn.sssom.tsv` gains the two missing year rows, `gcdfo:BroodYear` and `gcdfo:ReturnYear`, both `skos:closeMatch`. smn already states both.
- **`gcdfo:hasYearBasis` has no `rdfs:domain` any more.** Its definition says "a measurement or rate", but the domain named only six classes: four exploitation rates, spawner abundance and escapement. Catch, recruits and marine survival are reported by year too, and a reasoner that read a year basis on one of them concluded that it is one of those six. The definition does not change.
- The DFO enumeration methods (`FixedSiteCensusManual`,
  `FixedSiteCensusElectronic`, `VisualGroundCount`, `VisualSnorkelCount`,
  `AerialSurveyCount`, `HydroacousticSonarCount`, `TrapCount`, `ReddCount`,
  `ElectrofishingCount`, `MarkRecaptureFieldProgram`) now have
  `skos:broader gcdfo:EnumerationMethod` instead of `smn:EnumerationMethod`.
  The `smn:EnumerationMethod` mirror stays, so the published files describe the
  mapping target, but it is no longer a member of
  `gcdfo:EnumerationMethodScheme`. This supersedes, for enumeration methods
  only, the 2026-03-15 migration that ADR-008 records.
- `gcdfo:EstimateMethod` is typed `sosa:Procedure` as well as `skos:Concept`
  (B-76's first option; ADR-010 gives the reasoning). Every estimate method now
  reaches a `sosa:Procedure` by `skos:broader`, which fixes hub item B-148. Of
  the 45 declared `gcdfo:` targets in metasalmon's NuSEDS method crosswalks, 22
  failed that test before this change and none fail after it.
- **`gcdfo:ExpansionFactor` is no longer in the list of estimate methods.** It is a number that a method uses ("A multiplicative factor"), not a method. It leaves `gcdfo:EstimateMethodScheme` and is `skos:related` to `gcdfo:ExpansionMathematicalOperations` instead of below it. Its address and definition do not change. **Query change:** a query for estimate methods, or for concepts that reach a `sosa:Procedure` by `skos:broader`, no longer returns it. To record how an estimate was made, use `gcdfo:ExpansionMathematicalOperations` or `gcdfo:ReddExpansionAnalysis`.
- **`gcdfo:WSPRapidStatusAssessmentMethod` is no longer in the list of estimate methods.** The methods in that list estimate salmon abundance from counts. This one makes rapid-status metrics from abundance, for the Wild Salmon Policy. It leaves `gcdfo:EstimateMethodScheme` and is no longer below `gcdfo:EstimateMethod`. Its address and its definition do not change, it has the type `sosa:Procedure` like the methods, and the eight rapid-status metrics still name it as their method. **Query change:** a query for estimate methods no longer returns it, and the data rules refuse a survey that names it as its estimate method.
- `make test` and `make check-modules` now check **term kinds** instead of ELK consistency: no IRI may be both a class or property and a SKOS concept or scheme. The two ELK checks could not fail, because core and smn declare no disjointness, so nothing could clash; both passed 10 of 10 planted errors. The new check (`make term-kinds`, `scripts/check-term-kinds.sh`) first has to report a known-bad file correctly (`scripts/sparql/known-bad/`). It found 4 conflicts that were already in core, and the next entry fixes them. `make reason` stays as a way to write the inferred file, and is no longer a check.
- **Every term is now one kind of term, and `make term-kinds` has no exceptions left.** No address changes.
  - The 3 confidence levels, the 3 Wild Salmon Policy zones and the 8 integrated-status outcomes (the zones are 3 of these 8) are now narrower than their parent concept (`skos:broader`). They were instances of it (`rdf:type`), which made `gcdfo:ConfidenceCategory`, `gcdfo:WSPBiologicalStatusZone` and `gcdfo:IntegratedStatusOutcome` both a class and a concept in the published files. **Query change:** `?x a gcdfo:ConfidenceCategory`, and the same for the other two, now returns nothing. Use `?x skos:broader gcdfo:ConfidenceCategory`, or `skos:inScheme`.
  - `gcdfo:BiologicalBenchmarkAndIndicatorScheme` is marked `owl:deprecated`. It never had a member concept, and its only entry was the class `smn:TargetOrLimitRateOrAbundance`, which is no longer listed there. The class does not change.
  - `gcdfo:usedProcedure` has `rdfs:seeAlso sosa:usedProcedure` instead of `rdfs:subPropertyOf`. It is an annotation property and the SOSA one is an object property, so the published files declared it as both, which OWL 2 DL does not allow. **Query change:** a query that follows `rdfs:subPropertyOf` up to `sosa:usedProcedure` no longer finds it.
  - The web page lists the three concepts under "Deleted classes" and `gcdfo:usedProcedure` under "Deleted object properties", in "Changes from last version". They are not deleted: each one only lost its second declaration.
  - The check now also reports a property that is two kinds of property.
- `make check-modules` now distinguishes two kinds of module. Its first check was
  "the merge declares no `gcdfo:`/`smn:` term core does not" — right for an
  alignment overlay, and a blanket ban on vocabulary modules: run unchanged
  against the Subarea module it reported all 605 of its terms as defects. It is
  now **A1**, no minted class or property, ever (the ADR-008 guard, at full
  strength — every term in that incident was an `owl:Class` or
  `owl:ObjectProperty`), and **A2**, minted individuals allowed only as
  `skos:Concept` members of a `skos:ConceptScheme` the module itself declares.
  A2 is *tighter* than the old rule was for overlays, because it also rejects a
  concept parked in a scheme nobody declares. New queries:
  `scripts/sparql/declared-owned-schema-iris.rq`,
  `scripts/sparql/vocabulary-members.rq`.
- `make check-modules` gained a fifth check: `gcdfo:theme` coverage over the
  merged closure, using the same query `make theme-coverage` runs over core.
  Without it, moving 605 concepts out of `ontology/dfo-salmon.ttl` would have
  moved them out of the only check that enforces the theme rule, in the same
  commit, silently. All three new behaviours were demonstrated failing before
  being trusted green.
- **Each of the 10 enumeration methods and 9 estimate methods, and `gcdfo:WSPRapidStatusAssessmentMethod`, is now typed `sosa:Procedure`**, not only `gcdfo:EnumerationMethod` and `gcdfo:EstimateMethod`. A plain query for `sosa:Procedure` found those two headings and no real method. smn types each of its methods in the same way. `gcdfo:ExpansionFactor` does not get the type, because it is a number. See [ADR-010](docs/adr/010-gcdfo-method-scheme-top-concepts.md).
- `gcdfo:PacificFisheryManagementAreaScheme`'s completeness `skos:scopeNote` no
  longer says Subareas "are deliberately out of scope here and are not minted".
  That sentence became false the moment the Subarea scheme landed, and it is the
  one place a reader would look to find out whether Subareas exist in this
  ontology. It now names the sibling scheme, says it is a vocabulary module
  loaded alongside this ontology rather than part of this document, and states
  the division of labour: this scheme is a value list of Areas only, and a record
  whose value is a Subarea belongs in the other one. The scheme also gained
  `rdfs:seeAlso` to it.
- `gcdfo:PacificFisheryManagementArea` gained a second `skos:scopeNote` saying
  that 42 of the 48 Areas are subdivided, that a Subarea is a different and
  finer stratum with its own class, and that a Subarea is therefore *not* a value
  of this class — so a column that may carry either has to declare which. Its
  `rdfs:seeAlso` now also points at `gcdfo:PacificFisheryManagementSubarea`.
- `gcdfo:PacificFisheryManagementArea` now carries `rdfs:seeAlso` pointing at the
  new `gcdfo:PacificFisheryManagementAreaScheme` and a `skos:scopeNote` saying
  that its values are enumerated there and that the class is *not* the four
  coarse DFO Pacific Region salmon Areas. Without this a reader of the class had
  no way to find the value list, and no warning against the granularity
  confusion that issue #67 turned up.
- **`smn:MeasurementContextScheme` has the same five members in every file again.** This ontology had put six of its own concepts in that shared list: `gcdfo:RecruitStageContext`, `ManagementReferenceContext`, `DataQualityRatingContext`, `AbundanceDataType`, `AbsoluteAbundanceDataType` and `RelativeIndexDataType`. They are now in a new list of this ontology, `gcdfo:MeasurementContextExtensionScheme`. Their addresses, definitions and `skos:broader` links do not change. **Query change:** a query for the members of `smn:MeasurementContextScheme` no longer returns the six. Ask for both lists, or for every concept that reaches `smn:MeasurementContext` by `skos:broader`.
- `docs/tech-debt.md`'s 2026-03-15 "WebVOWL churn stabilized" entry no longer
  reads as a standing guarantee. PR #78 rewrote that entry **in place** — new
  mechanism, original date — so the log described `normalize_webvowl_json.py`
  under a heading that had resolved a different implementation, and the evidence
  that a replacement had happened at all was overwritten. The entry therefore
  asserted a working gate throughout the window (PR #78 → PR #82) in which the
  gate did nothing. It now records what the 2026-03-15 fix was, what superseded
  it, when the claim was false, and a command that re-checks it.
- `docs/context/widoco.md` now names `scripts/normalize_webvowl_json.py` as the
  only thing that touches `docs/webvowl/data/ontology.json` after WIDOCO writes
  it, links [ADR-007](docs/adr/007-webvowl-duplicate-node-disambiguation.md), and
  records the `set -e` recipe and the CI drift gate. It had the same in-place
  rewrite as the tech-debt entry and described the behaviour without naming any
  code, so a reader could not tell which of the two scripts in `scripts/` was
  live.
- `gcdfo:RelativeSpawnerAbundance` is now a subclass of
  `smn:ObservedRateOrAbundance` instead of `gcdfo:SpawnerAbundance`, with
  `rdfs:seeAlso gcdfo:SpawnerAbundance` (#90). It is a ratio (generational
  average divided by a benchmark) and `gcdfo:SpawnerAbundance` is a count, so a
  subclass-aware query for counts returned ratios. **Query change:** a client
  that found the relative metrics through `gcdfo:SpawnerAbundance` must ask for
  `gcdfo:RelativeSpawnerAbundance` as well. The wild and hatchery variants stay
  under it, and no IRI or definition changes. `make alpha-lint` now checks this.
- **smn 0.0.5 is the pinned shared layer, and this ontology no longer describes
  smn's terms differently from smn** (hub item B-460). `SMN_PIN` and the mapping
  set's `object_source_version` moved from 0.0.3. No mapped smn term changed its
  label or definition between the two releases.
  - **Parents, domain and range.** Six statements about smn terms that smn does
    not make are now smn's own: `smn:IndicatorRiver` is under
    `smn:GeographicFeature`, not `smn:ReportingOrManagementStratum`, so a river
    is no longer also an information record; `smn:TotalExploitationRate` is under
    `smn:ExploitationRate`; `smn:SurveyEvent` is no longer a `prov:Activity` and
    `smn:EscapementEstimate` no longer a `sosa:Result`; and `smn:hasPopulation`
    and `smn:populationOf` point at `smn:ReportingOrManagementStratum`, so a stock
    with a population is no longer inferred to be a Conservation Unit.
  - **Definitions.** Ten smn terms had a second, different `iao:0000115` here.
    They now carry smn's definition, and each earlier DFO wording stays as an
    `rdfs:comment` that starts "DFO profile note". Two labels now match smn's
    capitals (`smn:EscapementSurveyEvent`, `smn:SalmonOriginScheme`).
  - **Earlier decisions that this replaces.** `smn:IndicatorRiver` as a stratum
    (#42); `smn:TotalExploitationRate` as an observed rate (#39, merged in #46);
    `gcdfo:ConservationUnit` as the domain of `smn:hasPopulation` and the range of
    `smn:populationOf` (#31); and the sentence "A stock is a management unit or
    reporting stratum, not a biological organism" in the definition of `smn:Stock`
    (#31), whose parent does not change.
  - **Limit reference point.** `smn:LimitReferencePoint` is now "A reference point
    that marks the stock status below which serious harm is occurring to the
    stock", which follows the DFO glossary that it cites. Our earlier text was the
    glossary's entry for "Serious harm".
  - **Lower fishery reference point.** `gcdfo:FisheriesReferencePointLower` is now
    a direct subclass of `smn:ReferencePoint`. It was under
    `smn:LimitReferencePoint`, which would now say that every lower fishery
    reference point marks serious harm. DFO's 2024/25 Southern BC salmon plan says
    that fishery reference points "are used to trigger fisheries, in contrast to
    biological reference points". **Query change:** a query for
    `smn:LimitReferencePoint` no longer returns it.
  - **Query change:** a query for `smn:ReportingOrManagementStratum` no longer
    returns `smn:IndicatorRiver`, and one for `gcdfo:ObservedExploitationRate` or
    `smn:ObservedRateOrAbundance` no longer returns `smn:TotalExploitationRate`.
    One for `prov:Activity` no longer returns the two survey event classes, and
    one for `sosa:Result` no longer returns `smn:EscapementEstimate`. smn 0.0.4
    itself moved `smn:ExploitationRate`, so one for
    `smn:TargetOrLimitRateOrAbundance` no longer returns that class,
    `smn:TotalExploitationRate` or `gcdfo:ObservedExploitationRate`.
- `gcdfo:RelativeSpawnerAbundanceChange` and
  `gcdfo:RelativeSpawnerAbundancePercentile` are now subclasses of
  `smn:ObservedRateOrAbundance`, with `rdfs:seeAlso` to the class they left, for
  the same reason as `gcdfo:RelativeSpawnerAbundance` above. **Query change:** ask
  for the relative class as well. `gcdfo:RelativeSpawnerAbundanceTrend` does not
  move: its definition is a ratio of two averages of plain spawner abundance. Its
  wild and hatchery subclasses are defined from relative abundance but stay under
  it, so a query for `gcdfo:SpawnerAbundanceTrend` still returns them.
- **The seven age classes are now a close match to smn's age values, not an exact
  one.** `mappings/gcdfo-to-smn.sssom.tsv` said `skos:exactMatch` for
  `gcdfo:Age1YearClass` to `gcdfo:Age7YearClass`, and smn's own file said
  `skos:closeMatch` for the same pairs. Our label says "year class", and smn says
  that its age values do not identify a year class. The entry
  above about the age and year terms also retires these seven.
- **`gcdfo:SpawnerAbundance` now says why it is not a kind of `smn:Abundance`.** It has `rdfs:seeAlso smn:Abundance` and a comment: the term is a whole measured variable, and `smn:Abundance` is its property. This is the ruling in the entry below (hub question Q-09), written on the term itself. The definition and the parent do not change.
- `gcdfo:GenerationalAverageAbundance` has `gcdfo:iadoptProperty smn:Abundance`
  instead of `gcdfo:SpawnerAbundance`. Ruled by Brett Johnson on 2026-12-23 (hub
  question Q-09): `smn:Abundance` is the property, and `gcdfo:SpawnerAbundance` is
  a whole variable. The constraint `smn:SpawnerStageContext` now says that the
  fish are spawners.
- The two alignment overlays carry only links from `gcdfo:` terms and the SOSA
  to PROV links. Their copies of smn's mapping rows are gone, because smn 0.0.4
  states them as `rdfs:seeAlso`, or for `smn:IndicatorRiver` as a parent class,
  and loading an overlay put the old `skos:closeMatch` back. One removed row was not a copy: `iadopt:Variable
  skos:closeMatch sosa:Property`, which smn's narrower link to
  `sosa:ObservableProperty` replaces. The links from `gcdfo:` classes are now
  `rdfs:seeAlso` too, and `docs/CONVENTIONS.md` says what such a link may do.
  `make check-modules` now fails on a `skos:*Match` on an OWL class (ADR-008).
- `make observed-target`, inside `make test`, fails when a class is both an
  observed value and a target or limit once smn is loaded. smn 0.0.3 and this
  ontology together had two such classes, and neither file showed it alone.
- Parallel runs of `scripts/check-term-kinds.sh` no longer share a result file.
- **Rapid status notes now match DFO's approved results.** No definition changes.
  - `gcdfo:LongTermTrendMetricStatus` gave its limits as 0.50 and 0.75, but the
    results give the metric in percent. Used as written, 317 of the 943 results
    get the wrong status. The note now says 50 and 75.
  - `gcdfo:PercentChangeMetricStatus` called -25% and -15% operational
    thresholds. They are the Wild Salmon Policy benchmarks; the algorithm uses
    -70%.
  - `gcdfo:RapidStatusScoreMetric` now says that 1 is Green and 5 is Red.
  - `gcdfo:RapidStatusConfidenceMedium` has the label "Moderate" too, because the
    results use that word.
  - The composite escapement view gives percent, not unitless, for `LongTrend`
    and `ProbDeclBelowLBM`.
- The five process queries in `docs/COMPETENCY_QUESTIONS.md` returned nothing,
  because they used `gcdfo:StockAssessment`, `gcdfo:SurveyEvent` and
  `smn:hasObservationResult`, which this ontology does not declare. They now use
  `smn:StockAssessment`, `smn:SurveyEvent` and `sosa:hasResult`.
- **The estimate types now match the updated NuSEDS guidance** (Guidance on an
  Updated Spawner Estimation Classification System, a DFO technical report in
  review).
  - `gcdfo:Type1` to `gcdfo:Type6` take their definitions from Table 1 of the
    draft, and Types 1 to 5 take its labels as alternative labels. The preferred
    labels stay, because they are the type names in the earlier NuSEDS table and
    are close to the values in NuSEDS records, such as `TRUE ABUNDANCE (TYPE-1)`.
  - The definitions no longer count visits. `gcdfo:Type3` said "typically 3 or
    more site visits" and `gcdfo:Type4` said "1-4 trips", so 3 or 4 visits fit
    both. Each type now has a history note with the guidance of the earlier
    NuSEDS table, which holds the trip counts for Types 2 to 5.
  - `gcdfo:CalibratedTimeSeries` said that a robust calibration gives Type 2. The
    draft says that a recalibrated or revised value should generally keep its
    type.
  - `gcdfo:VisualGroundCount` now covers boat and float surveys and lists the
    other NuSEDS method values that the draft maps to it.
    `gcdfo:FixedSiteCensusManual`, `gcdfo:FixedSiteCensusElectronic` and
    `gcdfo:HydroacousticSonarCount` also list the values that they lacked.
  - `gcdfo:EstimateTypeScheme` and `gcdfo:EstimateType` said that the types are
    Hyatt's 1997 types. They now say that the types were developed from Hyatt
    1997. `gcdfo:HydroacousticModelling` cites the updated guidance too.
- **`gcdfo:ProbabilityDeclineBelowLowerBenchmarkMetric` described the wrong
  quantity.** It said the risk that abundance is below the lower benchmark over a
  forecast or assessment horizon. DFO's approved results give the probability
  that the percent change in spawner abundance is at or below -25%.
  - The definition and sources are corrected. The old source, Science Response
    2024/004, does not describe this metric.
  - Its property is now probability (`ncit:C54154`), not spawner abundance, and
    `smn:SpawnerStageContext` keeps the link to spawners.
  - The note on the status field no longer says that the field is "not currently
    in use". DFO's variable descriptions say that about the metric.
- **`gcdfo:PercentChangeMetric` now gives the ten-year rule.** It said "three
  generations", but DFO uses ten years when that is longer (Research Document
  2009/058, section 3.2). Interior Fraser Coho and Fraser Pink use ten years in
  the approved results.
- **The four spawner abundance change terms give the same ten-year rule.**
  `gcdfo:SpawnerAbundanceChange` and its relative, relative wild and relative
  hatchery versions said "three generations" only. They now also cite Research
  Document 2009/058.
- **`gcdfo:DeviceConfiguration` now matches the draft technical report.** It said
  "Device not within operational specifications". The report's downgrade criteria
  table says "Device settings not documented or unstable".

### Fixed
- **The `ontology-ci` pre-push hook can fail now.** Its command ended in
  `git checkout -- docs/webvowl/data/ontology.json || true`, so the hook passed
  for every failing build, and on success it discarded the regenerated file that
  CI's clean-tree check then asks for. The build is now the last command. A
  deliberately broken ontology gives exit 2; the old hook gave exit 0.
- **`make prepare-import-catalog` fails when it cannot write the catalog.** It
  printed its success mark over a failed write and exited 0, so ROBOT could then
  resolve the smn import another way and nothing said so. The recipe now runs
  under `set -e`, and so does the last step of `ci-sync-artifacts`. The other
  success marks in the Makefile already follow commands that stop the recipe.
- **A failed `make docs-widoco` no longer re-baselines WebVOWL output to raw
  generator bytes.** The recipe snapshots the working-tree
  `docs/webvowl/data/ontology.json` as the normalizer baseline and then `rsync`
  overwrites that same path with fresh WIDOCO output, so a failure between the
  two left raw generator bytes in the tree. The *next* run adopted those raw
  bytes as its baseline, found the fresh raw output semantically equal to them,
  restored them, and exited 0 — a failed docs build turning itself into a green
  build over un-normalized output. The recipe now arms a shell `trap … EXIT` that
  puts the pre-run bytes back on any non-zero exit, and disarms it once the
  normalizer has succeeded. Local only; CI checks out clean, so its baseline was
  always the committed file.
  - **The working-tree baseline is kept deliberately**, because it is what makes
    repeated local refreshes compare against the previous local run rather than
    against the last commit. Sourcing the baseline from
    `git show HEAD:docs/webvowl/data/ontology.json` instead was considered and
    rejected for that reason; the comparison is recorded in
    [ADR-011](docs/adr/011-docs-widoco-restores-prerun-webvowl-baseline.md) so the
    discarded option is not re-proposed as an improvement.
  - Verified by reproduction rather than by a clean run, because a clean run never
    enters the failure path: with an injected normalizer abort, the unfixed recipe
    leaves raw bytes and the repaired re-run exits 0 over them (8219 lines changed
    against the committed artifact, `git status` dirty, and a different hash again
    on each run); with the trap, the failed run restores the pre-run bytes and the
    repaired re-run is green on a clean tree. Breaking the build proves nothing on
    its own here — both versions fail identically at that step.

## [0.0.9] - 2026-08-16

First release cut after the S9 step-3 shared-layer boundary work (PR #78). This
release **removes four `gcdfo:` object properties** and **moves one class
between namespaces**; consumers holding the old IRIs should read
`mappings/gcdfo-to-smn.sssom.tsv` for the replacements.

### Added
- `mappings/gcdfo-to-smn.sssom.tsv`: the smn/gcdfo boundary published as data —
  **32 reviewed rows** (19 `skos:exactMatch` for terms smn migrated verbatim,
  12 `skos:closeMatch` for terms smn adapted, 1 `skos:relatedMatch` for the one
  cross-category concept-to-property link). Four of the exactMatch rows are
  *replacement rows* for the `gcdfo:` properties removed in this release, so a
  dataset holding a retired IRI can resolve it. Mapping-set version `0.1.0`;
  subject source `0.0.8+s9-step3`; object source smn **0.0.3** (release tag,
  commit `f7205eea45817cc6a58e4f15b4f31f344da8434f`) — see the pin correction
  below. Validated out of band with sssom-py and metasalmon's
  `read_sssom_mapping_set()`.
- `scripts/verify_mappings.py` and a `make verify-mappings` target: a
  stdlib-only, CI-fatal structural check of the mapping set (byte contract,
  required metadata, fixed column set, row completeness, uniqueness, declared
  CURIE prefixes, reviewed-predicate vocabulary). Wired as the first
  prerequisite of `make test`.
- `SMN_PIN` in the `Makefile`: the smn commit the import closure resolves to
  when no sibling `../salmon-domain-ontology` checkout is present.
- `make check-modules`: the validation entrypoint for `ontology/modules/*.ttl`.
  Merges each optional overlay with core — the path `ontology/modules/README.md`
  tells contributors to use — and fails on terms the merge mints in the
  `gcdfo:`/`smn:` namespaces, on a pair carrying two different `skos:*Match`
  predicates, and on an inconsistent merged closure. Wired into `make test`, so
  the overlays are no longer excluded from validation; documented in
  `docs/entrypoints.md` and [ADR-008](docs/adr/008-alignment-overlays-follow-core-to-smn.md).

### Removed
- The four object properties that duplicated their smn twins verbatim (same
  label, definition, domain, and range) — `gcdfo:hasFeatureOfInterest`,
  `gcdfo:hasObservationResult`, `gcdfo:usesObservationProcedure`,
  `gcdfo:isSampleOfStratum`. Use `smn:hasFeatureOfInterest`,
  `smn:hasObservationResult`, `smn:usesObservationProcedure`, and
  `smn:isSampleOfStratum` directly. Each removal leaves a pointer comment in
  `ontology/dfo-salmon.ttl`, an `skos:exactMatch` replacement row in the
  mapping set, and the competency-question examples in
  `docs/COMPETENCY_QUESTIONS.md` now use the smn properties. The parallel
  exploratory declarations in `ontology/modules/alignment-research.ttl` (an
  unwired staging module) were removed in the same pass.

### Changed
- `gcdfo:ConservationUnit`'s definition now reads "A group of **wild salmon**
  sufficiently isolated from other groups…" instead of "A group of **fish**…",
  matching the Wild Salmon Policy glossary it already cites (#76). The string
  is authored in four places and every authored copy was updated in the same
  change: `ontology/dfo-salmon.ttl` (canonical), the curated
  `ontology/views/wsp-composite-escapement-view.ttl` (`skos:definition`), the
  `draft/dfo-salmon-draft.ttl` idea bank, and the generated `docs/` artifacts
  (`gcdfo.{ttl,owl,jsonld}`, `index.html`, `index-en.html`, WebVOWL data).
  `docs/releases/0.0.8/` and earlier snapshots are immutable and deliberately
  keep the old wording. See `docs/tech-debt.md` for the duplication itself.
- **Alignment overlays retargeted at `smn:`** after the core migration
  (`ADR-008`): eight axiom subjects in `ontology/modules/alignment-main.ttl` and
  `alignment-research.ttl` named `gcdfo:` terms core had retired, which a
  core+overlay merge silently re-minted. Both overlays also asserted
  `sosa:Sampling skos:closeMatch dwc:Event` where the shared layer asserts
  `skos:broadMatch`; they now mirror upstream. The overlays keep `skos:*Match`
  for class-to-class bridges — that is the shared layer's own idiom, which
  contributes 18 such rows to the import closure before any overlay loads;
  ADR-008 carries the measurements.
- **Re-namespaced** `smn:FisheriesReferencePointLower` to
  `gcdfo:FisheriesReferencePointLower` (and its `rdfs:isDefinedBy` from
  `https://w3id.org/smn` to `https://w3id.org/gcdfo/salmon`): the term was
  minted in the smn namespace but never declared upstream, and it is
  DFO-policy-scoped like its sibling reference-point terms. Upstream smn has
  since ratified the move — smn 0.0.3 re-points its `skos:closeMatch` to
  `gcdfo:FisheriesReferencePointLower`.
- MIREOT mirrors refreshed against smn `main` (post methods-as-SKOS migration):
  `smn:EnumerationMethod` is now instance-typed `sosa:Procedure` and a member
  of `smn:MethodScheme` as well as the local
  `gcdfo:EnumerationMethodScheme`; the `smn:EscapementMeasurement` mirror
  follows the upstream rename to `smn:EscapementEstimate` (which also updates
  the `gcdfo:hasYearBasis` domain union); the `smn:SurveyEvent` mirror drops
  the `sosa:Sampling` superclass smn deliberately demoted to a
  `skos:closeMatch`.
- The smn import now resolves to a **pinned commit** (`SMN_PIN`) when no
  sibling checkout exists, and **fails loudly** if that fetch fails, instead of
  silently writing an empty catalog and falling back to remote-latest
  resolution. This makes the import closure — and therefore the generated
  `docs/` artifacts — citable.
- `docs/ADR.md` gains a numbering-correspondence note declaring the per-decision
  files under `docs/adr/` canonical and mapping the inline ADR numbers onto
  them.
- `README.md` and `docs/entrypoints.md` describe `make test` as
  "mapping-set structure + theme coverage + alpha-lint + ELK reasoning".
- Regenerated `docs/` publication artifacts (`gcdfo.ttl`, `gcdfo.owl`,
  `gcdfo.jsonld`, `index.html`, `index-en.html`, WebVOWL data) against the new
  import closure.

### Fixed
- The WebVOWL output-stabilization gate was reporting success while doing nothing, and had
  been since PR #78. Three compounding faults: `scripts/normalize_webvowl_json.py` aborted
  on every run (`Non-unique semantic class key`) because the merged closure emits three
  `xsd:gYear` datatype nodes and the class key required `(type, iri)` to be unique; the
  `docs-widoco` recipe was one `;`-chained shell with no `set -e`, so make took the trailing
  `echo`'s exit status and printed a success mark over the crash; and CI excluded
  `docs/webvowl/data/ontology.json` from its uncommitted-changes check, so nothing
  downstream noticed. Colliding class keys are now widened with the node's property-wiring
  context, `docs-widoco` and `release-snapshot` run under `set -e`, and the CI exclusion is
  removed. See [ADR-007](docs/adr/007-webvowl-duplicate-node-disambiguation.md).
- `make ci-sync-artifacts` staged only `docs/gcdfo.{ttl,owl,jsonld}` and `docs/index*.html`,
  so a contributor who committed exactly what the supported helper prepared still pushed a
  tree CI rejects as dirty. `make ci` also rewrites `docs/webvowl/`, `docs/resources/` and
  `docs/provenance/` — 26 further tracked files, including the
  `docs/webvowl/data/ontology.json` the drift check now covers. The helper stages all of
  them, by directory pathspec so a WIDOCO upgrade cannot emit a file it skips, and reports
  what it staged instead of printing a success mark through `|| true`. The path list now
  exists only as `CI_ARTIFACT_PATHS` in the Makefile: CI's failure message and `README.md`
  each carried their own incomplete copy, which is how the copies drifted apart.
- `scripts/requirements.txt` allowed `rdflib>=6.2,<7` while CI installs `rdflib==7.2.1`, and
  the two do not agree on `docs/gcdfo.jsonld`: rdflib 6.3.2 drops `"@type": "xsd:integer"`
  from 20 `skos:notation` values that 7.2.1 keeps. A contributor following the repo's own
  dependency file therefore could not produce a tree CI accepts, whatever they committed.
  Pinned to the CI version; `docs/entrypoints.md` now names the install step, which nothing
  documented before.
- `docs/webvowl/data/ontology.json` is re-baselined from raw generator output to the
  normalizer's own rendering, which lands the corrections it was always meant to apply:
  `owl:inverseOf` edges OWL2VOWL drops (13 properties) and `skos:prefLabel` preference over
  `rdfs:label` (2 classes, one of which — `smn:EscapementSurveyEvent` — carries two
  competing English `rdfs:label` values upstream).

### Changed (release preparation)

- `docs/releases/0.0.9/` was re-cut after PR #77 merged. The snapshot had been
  taken before that merge, so it still carried the superseded "A group of fish…"
  `gcdfo:ConservationUnit` definition while `docs/gcdfo.*` carried the WSP
  wording; nothing in `make ci` compares the two, because `make ci` does not
  write `docs/releases/` at all. Re-cutting an *unpublished* snapshot is not the
  `FORCE=1` overwrite the README warns against — 0.0.9 is not tagged yet — but
  the gap that let it drift is recorded in `docs/tech-debt.md`.
- `SMN_PIN` and the mapping set's `object_source_version` now cite the smn
  **0.0.3 release tag** (commit `f7205ee`) instead of an intermediate `main`
  commit. A downstream resolving this import closure must be able to point at
  a tagged, immutable artifact — pinning an unreleased commit defeated the
  purpose. Verified safe: the pin-to-release diff touches only module ontology
  headers, the smn version stamp, and the FisheriesReferencePointLower
  `closeMatch` re-point, so none of the 32 mapped terms change. All gates
  re-run green against the release pin. The mapping set's own repository
  reference is unchanged: this ontology lives under `dfo-pacific-science`,
  unlike the `salmon-data-mobilization` siblings.

## [0.0.8] - 2026-03-29

### Added
- Added `gcdfo:RemovalReference` as a DFO-specific fisheries-management reference point.
- Added `gcdfo:AbsoluteAbundanceDataType` and `gcdfo:RelativeIndexDataType` under `gcdfo:AbundanceDataType`.
- Added `gcdfo:PopulationEnhancementStatusScheme`, `gcdfo:PopulationEnhancementStatus`, `gcdfo:EnhancedPopulation`, and `gcdfo:NonEnhancedPopulation` using the repo's standard SKOS scheme pattern.

### Changed
- Clarified the enhancement-status vocabulary as a population-level source-workflow classification, not individual fish-origin semantics and not a pHOS threshold.
- Narrowed PR #66 to the intended ontology additions only, removing unrelated TTL churn before release generation.

## [0.0.7] - 2026-03-27

*Backfilled 2026-08-16. These three bullets sat unreleased in `[Unreleased]`
from PR #56 (2026-03-13) through the 0.0.8 cut and were never promoted; they
describe the first gcdfo↔smn boundary pass, which shipped in 0.0.7, not in
0.0.9.*

### Changed
- Added explicit `owl:imports` linkage to shared `smn` and conservative boundary alignment axioms for safe overlap terms.
- Kept `Population`, `hasPopulation`/`populationOf`, `ReferencePoint`, and `MetricBenchmark` as intentional DFO-local semantics in the boundary pass.
- Documented `EnumerationMethod` as an intentionally SKOS-modeled concept root (no OWL-class equivalence cutover in this pass).

## [0.0.999] - 2026-01-30

### Changed
- Pre-1.0 “beta” versioning adopted (current working version: 0.0.999)

### Technical
- Docs pipeline includes JSON-LD serialization generation (so `make ci` can publish `docs/gcdfo.jsonld`)

## [0.0.2] - 2025-01-07

### Added
- Initial ontology structure with core classes and properties
- Stock status zone scheme (SKOS)
- COSEWIC status scheme (SKOS)
- Survey and estimate event classes
- Measurement and unit classes
- Management unit hierarchy classes
- Object and data properties for salmon data integration

### Changed
- Fixed Turtle syntax error in language tag (line 681)
- Corrected SKOS property names (prefLabel instead of preflabel)

### Technical
- Set up ROBOT toolchain for ontology validation and processing
- Organized directory structure for ontology development
- Added quality control scripts and documentation

## [0.0.1] - Initial Release
- Basic ontology framework established
