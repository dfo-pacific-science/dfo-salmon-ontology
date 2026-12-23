# Tech Debt Log

This file tracks active technical debt in the DFO Salmon Ontology repo.
Keep it short, specific, and tied to real boundary/publishing risks.

## Active Technical Debt

### 2026-09-10 — The shapes, the example data and the competency queries name terms the ontology does not declare

**What**: now that the SHACL shapes and the competency queries actually run
(see `CHANGELOG.md`, Unreleased), what they run *against* is visible.
`ontology/shapes/dfo-salmon-shapes.ttl` targets two classes and eleven
properties in the `gcdfo:` namespace that `ontology/dfo-salmon.ttl` does not
declare: `gcdfo:EscapementSurveyEvent`, `gcdfo:EscapementMeasurement`,
`gcdfo:usesEnumerationMethod`, `gcdfo:usesEstimateMethod`,
`gcdfo:measuredVisits`, `gcdfo:measuredReachCoverage`,
`gcdfo:measuredVisibility`, `gcdfo:measuredObserverEfficiency`,
`gcdfo:percentRiverSwam`, `gcdfo:aboutStock`, `gcdfo:observedDuring`,
`gcdfo:countValue`, `gcdfo:countUnitIRI`. `ontology/examples/sample-survey-data.ttl`
types its instances with the same two classes (plus `gcdfo:taxonIRI`,
`gcdfo:hasDocumentation`, `gcdfo:hasQAReport`, also undeclared). The three
competency queries name `gcdfo:StockStatusZone`, `gcdfo:SurveyEvent`,
`gcdfo:ManagementUnit` and `gcdfo:hasMember`, none declared, and so return
zero rows against the example data.

**Why it happened**: the shapes, data and queries were written against an
early draft vocabulary and never executed, so they never had to track the
ontology. The two event classes moved to `smn:` on 2026-08-13
(`smn:SurveyEvent`, `smn:EscapementSurveyEvent`; `smn:EscapementEstimate`
was `gcdfo:EscapementMeasurement`); `gcdfo:StockStatusZoneScheme` is a legacy
alias whose canonical scheme is `gcdfo:WSPBiologicalStatusZoneScheme`;
`gcdfo:StockManagementUnit` exists where the query says
`gcdfo:ManagementUnit`. The eleven survey/measurement properties have never
existed in any namespace.

**Impact**: the SHACL gate validates the example data against shapes whose
vocabulary the ontology does not own, so it is a consistency check between
two files rather than against the ontology; the competency gate proves the
queries parse and run, and nothing more. Both are honest about this — the
runner prints the zero row counts — but neither is yet the gate ADR-009 in
`docs/ADR.md` describes.

**Intended fix path**: a term-by-term decision, not a bulk retarget (the
same rule as `AGENTS.md`'s red list). For each undeclared IRI: retarget the
shape/data/query to the term that now exists (`smn:EscapementSurveyEvent`,
`gcdfo:StockManagementUnit`, `skos:inScheme gcdfo:WSPBiologicalStatusZoneScheme`,
…), mint the term in `gcdfo:` if it is DFO-specific survey metadata, or
delete the constraint/query. Then flip `scripts/run-competency-questions.sh`
to fail on zero rows (its header says where), and widen
`scripts/validation-selftest.sh` to assert every `sh:targetClass` and
`sh:path` in the shapes is declared by the import closure.

**Retires when**: every IRI the shapes, the example data and the competency
queries use is declared by `ontology/dfo-salmon.ttl` or its import closure,
each competency query returns at least one row against the example data, and
the runner fails on zero rows.

### 2026-08-16 — Nothing checks that `docs/releases/<version>/` still matches `docs/`

**What**: `make release-snapshot` copies `docs/gcdfo.{ttl,owl,jsonld}` into
`docs/releases/<version>/` once. Nothing re-checks the copy afterwards. A merge
into the release branch after the snapshot is cut leaves the snapshot holding
superseded bytes, and every gate stays green: CI's clean-tree check only
verifies that `make ci` regenerates `docs/` reproducibly, and `make ci` does not
write `docs/releases/` at all.

**Impact**: caught on this release. `docs/releases/0.0.9/` was cut before PR #77
merged, so it carried the pre-WSP "A group of fish…" `gcdfo:ConservationUnit`
definition while `docs/gcdfo.ttl` carried "A group of wild salmon…". Publishing
that would have frozen a known-superseded definition into an immutable release
snapshot — the exact outcome the decision to land #77 before 0.0.9 was meant to
prevent. Re-cut with `FORCE=1`; the diff was one line per serialization.

**Why it is debt rather than a fixed bug**: the re-cut fixes this release. The
next release branch that takes a merge after snapshotting has the same hole, and
the failure is silent, so it will be found by inspection or not at all.

**Intended fix path**: a CI check comparing each `docs/releases/<version>/` file
against `docs/` **only when `<version>` equals the current `owl:versionInfo`** —
older snapshots must keep diverging, that is what makes them snapshots. Cheap,
and it fails exactly when a release branch has moved under its own snapshot.

**Retires when**: a gate in `make ci` fails on a `docs/releases/<current
version>/` file that does not match its `docs/` counterpart.

### 2026-08-16 — Term definitions are authored in four places, not derived

**What**: a `gcdfo:` term definition string exists as four independently
authored copies. `gcdfo:ConservationUnit` is the worked example: `iao:0000115`
in `ontology/dfo-salmon.ttl` (canonical), `skos:definition` in the curated
`ontology/views/wsp-composite-escapement-view.ttl`, `iao:0000115` in the
`draft/dfo-salmon-draft.ttl` idea bank, and the `docs/` publication artifacts.

**Why it happened**: only the `docs/` copies are derived. `make docs-refresh`
regenerates `docs/gcdfo.{ttl,owl,jsonld}`, `docs/index*.html`, and
`docs/webvowl/data/ontology.json` from `ontology/dfo-salmon.ttl`, and the CI
drift gate enforces that. Nothing derives or checks the view or the draft, so
they drift silently and a definition edit looks complete when it is not.

**Impact**: PR #77 shipped the WSP wording fix to the canonical file alone and
the drift gate failed on the unregenerated `docs/` artifacts; the two authored
TTL copies would have kept the superseded "A group of fish…" wording with no
signal at all. Anyone loading the WSP composite-escapement view gets a
definition that contradicts the ontology it annotates.

**Intended fix path**: the view is the copy worth removing — it re-states a
definition it does not own, so either generate its `skos:definition` from
`ontology/dfo-salmon.ttl` at build time or drop the predicate and let consumers
dereference the term. The draft is a documented idea bank
(`README.md`, `CONTRIBUTING.md`) and stays authored; a lint that flags
definition strings differing between the draft and the canonical file would
make its drift visible. Do the view first — it is published material.

**Retires when**: no file outside `ontology/dfo-salmon.ttl`, the generated
`docs/` tree, and the immutable `docs/releases/*/` snapshots authors an
`iao:0000115`/`skos:definition` string for a `gcdfo:` term, or a CI check fails
when one diverges from the canonical file.

### 2026-08-16 — `ontology/views/` review artifacts regenerate nondeterministically

**What**: `scripts/generate_wsp_composite_escapement_review_artifacts.py`
writes a different `ontology/views/wsp-composite-escapement-review.graphml` on
every run. Three consecutive runs on an unchanged input produced three distinct
files (edge blocks re-ordered; the `.md` output is stable).

**Why it happened**: the graphml edge emission iterates unordered collections,
so ordering follows set/dict iteration rather than an explicit sort.

**Impact**: the script cannot be used to verify that a view edit propagated —
every run reports a change. It is not wired into `make ci`, so it does not
break the drift gate; it just makes the artifact untrustworthy as a diff, and
regenerating it buries a real edit under thousands of columns of churn. PR #77
therefore updated the view TTL without regenerating the graphml.

**Intended fix path**: sort the edge (and node) emission by a stable key —
IRI/label under C ordering — before writing, then regenerate once so the
committed artifact matches a deterministic run.

**Retires when**: two consecutive runs of the script on an unchanged
`ontology/views/wsp-composite-escapement-view.ttl` produce byte-identical
`.graphml` output.

### 2026-12-23 — The estimate type definitions come from a draft report

**What**: `gcdfo:Type1` to `gcdfo:Type6` take their definitions from Table 1 of "Guidance on an Updated Spawner Estimation Classification System", a DFO technical report that is still in review. They cite the version of 27 October 2026 (commit `44e4d1f` of `dfo-pacific-science/escapement-estimate-type-tech-report`).

**Why**: the earlier definitions of Types 3 and 4 overlapped at 3 and 4 visits, and Table 1 of the draft gives wording without visit counts.

**Impact**: the published text can differ from these definitions, and the citation has no report number or DOI.

**Intended fix path**: when the report is published, compare Table 1 with the six definitions, correct any difference, and replace `iao:0000119` and the GitHub link in `dcterms:source` with the published citation.

**Retires when**: the six types cite the published report.

### 2026-08-25 — Regulation-derived value lists are hand-committed, and nothing re-checks them against the source

**What**: the repo now carries 652 SKOS concepts transcribed from one external
legal instrument — the 48 Pacific fishery management Areas in
`ontology/dfo-salmon.ttl` (PR #86) and the 604 Subareas in
`ontology/modules/vocabulary-pfma-subareas.ttl` — and no code in this repo can
regenerate or re-verify them. The extraction ran once, out of tree, against the
Justice Laws XML; what landed is the output, not the recipe. `make ci` checks
that the committed TTL is internally consistent and that `docs/` derives from
it. It cannot check that the TTL still matches SOR/2007-77.

**Why it happened**: the Area vocabulary set the precedent of committing TTL
only, on the reasonable ground that an unwired generator script is a second live
path (see AGENTS.md, "one clear active path"). That trade was cheap at 48
concepts and is no longer obviously cheap at 652.

**Impact**: two silent failure modes. (1) **Amendment drift** — Schedule 2 has
already been amended twice since registration (its historical note cites
SOR/2011-39 and SOR/2017-58), so amendment is a live possibility, not a
hypothetical. The next one would leave this vocabulary asserting IRIs for
Subareas that no longer exist, and missing ones that do, with every gate green.
(2) **Transcription error** — a wrong `skos:broader` parent or a dropped
identifier is invisible to review at this volume; the checks that caught such
errors during minting (three renderings of the instrument agreeing on the
identifier set, one parent per Subarea, no dangling parents) ran once and left
no artifact that runs again.

**Intended fix path**: a checked-in extractor plus a `make` target that fetches
the current consolidation, re-derives the identifier set and the parent map, and
diffs both against the committed TTL — reporting, not rewriting, since minting
stays a reviewed decision. It should be **network-optional and non-blocking in
`make ci`** (Justice Laws availability must not gate the build) but runnable on
demand and worth scheduling. The generator would then be wired, not ghost code,
because the diff is its consumer.

**Retires when**: a command in this repo can answer "does the committed PFMA
vocabulary still match the current consolidation of SOR/2007-77?" without
someone re-doing the extraction by hand.

### 2026-08-25 — 604 `gcdfo:` IRIs are not retrievable from the `gcdfo:` document

**What**: the PFMA Subarea concepts are `gcdfo:` IRIs
(`https://w3id.org/gcdfo/salmon#PacificFisheryManagementSubarea12-14`) that live
in `ontology/modules/vocabulary-pfma-subareas.ttl`, which
`ontology/dfo-salmon.ttl` does not import. Dereferencing the ontology IRI
returns a document that does not contain them. Each concept nonetheless carries
`rdfs:isDefinedBy <https://w3id.org/gcdfo/salmon>` — kept on purpose, so the two
halves of one vocabulary agree about their own governance, but it is now a claim
about who owns the term rather than about where to fetch it.

**Why it happened**: the module cannot be imported by core, because
`https://w3id.org/gcdfo/salmon/modules/<anything>` returns 404 — the W3ID
`.htaccess` matches the ontology IRI and a `X.Y.Z` version pattern and nothing
else (verified 2026-08-25 with `curl -I`). Importing an unresolvable IRI from
the published `docs/gcdfo.ttl` would break every consumer that loads the
ontology without this repo's ROBOT catalog, which is a worse defect than this
one. See ADR-009 and `docs/context/w3id.md`.

**Impact**: a consumer that resolves `gcdfo:` IRIs to find their definitions
finds nothing for 604 of the 652 PFMA concepts, and has no machine-readable
pointer to the module — `rdfs:isDefinedBy` points them back at the document that
does not have it. The signposting is prose: a `skos:scopeNote` on
`gcdfo:PacificFisheryManagementSubarea` names the module file.

**Intended fix path**: a PR to `perma-id/w3id.org` adding a redirect for
`https://w3id.org/gcdfo/salmon/modules/…`, then publishing the module under
`docs/` and having core import it. That is a change to the W3ID publication
contract, which `AGENTS.md` puts under explicit instruction, so it is not made
here. Note the follow-on: importing the module puts its 604 concepts back into
`release/tmp/dfo-salmon-docs-input.ttl` (built with
`merge --collapse-import-closure true`) and therefore back into the WebVOWL
graph, so that PR needs a WebVOWL exclusion step to land with it.

**Retires when**: `curl -I https://w3id.org/gcdfo/salmon/modules/pfma-subarea-vocabulary`
resolves and core imports the module — or when some other mechanism makes a
Subarea IRI dereference to a document containing it.

### 2026-08-25 — The published HTML does not say where the Subarea values are

**What**: `gcdfo:PacificFisheryManagementSubarea` carries a `skos:scopeNote`
naming `ontology/modules/vocabulary-pfma-subareas.ttl` and an `rdfs:seeAlso`
linking to it on GitHub. Both reach `docs/gcdfo.ttl`, `docs/gcdfo.owl` and
`docs/gcdfo.jsonld`. **Neither reaches `docs/index.html`.** WIDOCO renders a
class's definition, its `iao:0000119` sources and its superclasses, and renders
`skos:scopeNote` and `rdfs:seeAlso` for classes not at all — verified by reading
the generated entity block. So a human on the documentation site is told the
class exists and is given no route to its 604 values.

**Why it happened**: the values moved out of `ontology/dfo-salmon.ttl` into a
module (ADR-009), which is what keeps the docs navigable; the signpost left
behind was written as ontology annotation on the assumption that the docs
renderer would show it. It does not. Recording the assumption because it is the
kind that looks satisfied — the annotation is present, correct, and published in
three RDF serializations — while being false where it matters.

**Impact**: bounded but real. It affects the two PFMA classes, which are the
only classes in this ontology carrying `skos:scopeNote` (five statements between
them), so this is not an ontology-wide loss of guidance. It is a dead end for
the one vocabulary a reader is most likely to go looking for a value of.

**Intended fix path**: the standalone vocabulary page designed in ADR-009 —
`docs/vocabularies/pfma-subareas.html`, generated by extending
`scripts/generate_skos_section.py` to take a source ontology and an output
target, and linked from the class entry by `scripts/postprocess_widoco_html.py`.
The link and the page are one job: linking from the entity block needs
post-processing whether or not the page exists, so build them together. Do
**not** solve it by moving the pointer into the class's definition — a
definition defines a term, it does not give file paths.

**Retires when**: a reader on <https://w3id.org/gcdfo/salmon> can get from
`gcdfo:PacificFisheryManagementSubarea` to a list of its values without opening
the repository.

## Resolved Technical Debt

### 2026-08-16 — Alignment overlays restate mappings the shared layer already owns

**Resolved Date**: 2026-12-23
**Resolution**: smn 0.0.4 changed the class-to-class `skos:*Match` rows of its default build to `rdfs:seeAlso`, so the
copies in `alignment-main.ttl` and `alignment-research.ttl` no longer agreed with upstream. The
copies are removed, except `gcdfo:FisheriesReferencePointLower rdfs:seeAlso iadopt:Constraint`,
which smn states too, and the overlays carry only links from `gcdfo:` terms and the SOSA to PROV
links, which smn's flat file does not carry. One removed row was not a copy: `iadopt:Variable
skos:closeMatch sosa:Property`. smn's narrower `iadopt:Variable rdfs:seeAlso
sosa:ObservableProperty` replaces it. `make check-modules` fails if a `skos:*Match` on an OWL
class comes back.

### 2026-09-14 — A failed `make docs-widoco` could re-baseline WebVOWL output to raw generator bytes

**Resolved Date**: 2026-09-14

**What it was**: `docs-widoco` snapshots the working-tree `docs/webvowl/data/ontology.json` as the
normalizer baseline, then `rsync` overwrites that same path with fresh WIDOCO output before the
normalizer runs. A failure after the rsync — which since 2026-08-16 fails loudly rather than
silently — left the working tree holding raw generator bytes. The next `make docs-widoco` then
adopted those raw bytes as its baseline, found the fresh raw output semantically equal to them,
restored them, and went green over un-normalized output. Local only: CI checks out clean, so its
baseline is always the committed file.

**Resolution**: the recipe keeps the working-tree baseline and arms a shell `trap … EXIT` that puts
the pre-run bytes of `docs/webvowl/data/ontology.json` back on any non-zero exit. It can restore them
exactly, because the baseline copy the recipe already takes *is* those bytes — the property that made
the defect possible is the one that makes the repair free. The trap is disarmed as soon as the
normalizer succeeds, since from that point the file holds normalized output and every remaining
command is cleanup. It does not cover a shell killed by a signal, where no `EXIT` trap runs at all and
`git checkout -- docs/webvowl/data/ontology.json` is still the repair. Decision, alternative and
verification: [ADR-011](adr/011-docs-widoco-restores-prerun-webvowl-baseline.md).

**The `Intended fix` this entry used to carry was rejected, and is recorded here rather than
deleted** so that the repository is not left teaching a discarded option. That intended fix was to
take the baseline from `git show HEAD:docs/webvowl/data/ontology.json` — the fallback
`scripts/normalize_webvowl_json.py` already implements in `load_git_head_text` — instead of from the
working-tree copy. Brett ruled against it on 2026-09-14. The working-tree baseline is deliberate: it
is what makes repeated local refreshes compare against the previous local run rather than against the
last commit, and closing a failure window by discarding a wanted property is the wrong trade when a
trap closes the same window and keeps it. ADR-011 has the full comparison.

**Lessons Learned**: when one file is both the baseline a later step compares against and the target
an earlier step overwrites, a failure between the two does not merely fail — it silently changes what
"unchanged" means for the next run, so the second run is the one that reports success. The repair
belongs in the failure path rather than in the comparison. Note also which half of this the
2026-08-16 `set -e` fix bought: it made the failure visible, and a visible failure that still leaves
its output in the tree is exactly what this entry then described.

### 2026-08-16 — WebVOWL output-stabilization gate was reporting success while doing nothing

**Resolved Date**: 2026-08-16
**Resolution**: three compounding faults, all in the path guarding
`docs/webvowl/data/ontology.json`. (1) `scripts/normalize_webvowl_json.py` aborted on every run
since PR #78 because the merged import closure emits three `xsd:gYear` datatype nodes and the
class key required `(type, iri)` to be unique; colliding keys are now widened with the node's
property-wiring context instead ([ADR-007](adr/007-webvowl-duplicate-node-disambiguation.md)).
(2) The `docs-widoco` recipe was one `;`-separated shell command with no `set -e`, so make took
the exit status of its trailing `echo` and printed success over the crash; the recipe now runs
under `set -e`, as does `release-snapshot`, which had the same shape. (3) `.github/workflows/ci.yml`
excluded the file from its uncommitted-changes check, so nothing downstream noticed; the
exclusion is removed now that the file is byte-stable across consecutive `make ci` runs. The
committed artifact was re-baselined once from raw generator output to the normalizer's own
rendering, so the next real ontology change produces a readable diff rather than a whole-file
reformat.

**Lessons Learned**: a quality gate needs a test that it can still fail. All three faults were
individually visible and individually survivable; what made them a placebo was that each one
hid the next. When a recipe chains commands with `;`, make only ever sees the last one — and an
exclusion added to silence pre-fix churn outlives the churn unless something forces the question.


### 2026-03-15 — Shared-vs-DFO bridge guidance canonicalized

**Resolved Date**: 2026-03-15
**Resolution**: kept `README.md#namespace-boundary-and-shared-layer-preference` as the canonical boundary policy, and reduced `docs/entrypoints.md` plus `docs/context/w3id.md` to scope/reference notes that link back to it.
**Lessons Learned**: keep namespace policy in one high-visibility maintainer doc; contextual docs should point at it rather than paraphrasing it.

### 2026-03-15 — `make ci` / `make docs-refresh` WebVOWL churn stabilized (first attempt; superseded)

**Resolved Date**: 2026-03-15, but **the fix did not hold** — see the 2026-08-16 entry above.
Read the two together; this one alone overstates the state of the repo between
2026-08-14 (PR #78) and 2026-08-16 (PR #82).

**What was actually done on 2026-03-15**: `make docs-widoco` fingerprinted the deterministic
merged ontology input plus the pinned WIDOCO version into `docs/webvowl/data/ontology.stamp`
and, whenever that fingerprint was unchanged, restored the pre-run
`docs/webvowl/data/ontology.json` bytes via `scripts/stabilize_webvowl_output.py`. Byte-restore
on an unchanged-input hash — not a semantic comparison.

**What superseded it**: PR #78 replaced that script with `scripts/normalize_webvowl_json.py`,
which compares the generated file against the tracked baseline *semantically*, restores the
exact baseline bytes for true no-op refreshes, and normalizes ids/order when the graph meaning
changes ([ADR-007](adr/007-webvowl-duplicate-node-disambiguation.md)). PR #78 removed the
stabilizer from the `docs-widoco` recipe and left both files behind as unreferenced ghost
code; `docs/webvowl/data/ontology.stamp` and `scripts/stabilize_webvowl_output.py` are both
deleted now, leaving one active path.

**Why this went unnoticed for five months**: the docs did not go stale — going stale leaves a
visible mismatch. PR #78 rewrote this entry's *Resolution* text **in place**, and
`docs/context/widoco.md` with it, so both read as accurate descriptions of the normalizer while
keeping the 2026-03-15 heading that had resolved a different implementation. That is the actual
defect. A stale doc says something the code no longer does and invites the question; an
in-place rewrite says something the code *does* do and destroys the only record that a
replacement ever happened, so nothing invites the question — the superseded approach keeps
looking current, its leftover files keep looking wired, and the log offers no seam where a
reader could notice the substitution.

**What made the claim false in the interim**: the replacement crashed on every run and the
build reported success anyway, so between PR #78 and PR #82 nothing stabilized the artifact at
all — while this entry sat in the Resolved section asserting that something did.

**Re-verification hook**: do not trust this entry on its own wording; it has been wrong before.
Run `SMN_FLAT_TTL=/nonexistent/smn.ttl make ci` twice and confirm
`git status --porcelain --untracked-files=all` is empty both times. Since PR #82 removed the
`docs/webvowl/data/ontology.json` exclusion from `.github/workflows/ci.yml`, CI runs that same
check on every PR, so a regression here fails the build rather than needing anyone to re-read
this file.

**Lessons Learned**: when a mechanism is replaced, do not edit the entry that resolved the old
one — append a new entry and mark the old one superseded. Rewriting in place is not
documentation maintenance; it is overwriting the evidence that a replacement happened, which
is why nobody went looking for the files the replacement orphaned. Keep the original date
attached to the original mechanism, name the successor, and attach a command that re-checks
the claim — otherwise the log reads as evidence of a working gate during exactly the window
when the gate was a placebo.

### 2026-03-15 — Shared-term overlap cleanup completed

**Resolved Date**: 2026-03-15
**Resolution**: overlapping shared terms in `ontology/dfo-salmon.ttl` now use `smn:` directly, eliminating duplicated local `gcdfo:` subjects for those shared identifiers.
**Lessons Learned**: use explicit boundary exceptions instead of broad textual substitution, and run overlap/self-loop checks immediately after migration.

### 2026-03-13 — Agent/doc scaffold files were being left gitignored in some repos

**Resolved Date**: 2026-03-13
**Resolution**: updated the shared `update-agent.sh` cleanup rules and removed stale ignore entries from this repo.
**Lessons Learned**: exact-line cleanup is too brittle for repo-template drift; remove common legacy variants, not just one spelling.
