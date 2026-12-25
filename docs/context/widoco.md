# WIDOCO in this repo (notes + guardrails)

This file is **repo-specific** guidance for using WIDOCO here. Upstream/reference docs:

- WIDOCO project docs: <https://dgarijo.github.io/Widoco/doc/tutorial/>
- WIDOCO source/releases: <https://github.com/dgarijo/Widoco>

## What WIDOCO is

**WIDOCO** (“Wizard for Documenting Ontologies”) is a tool that generates an HTML documentation site from an OWL ontology file.

## What this repo currently does (today)

- Canonical ontology source: `ontology/dfo-salmon.ttl`
- Published site/artifacts (GitHub Pages): everything under `docs/`
- Immutable version snapshots (per release): `docs/releases/<version>/` (GitHub Pages serves from `/docs`), each with a `MANIFEST.sha256` of its ontology files
- `make docs-refresh` regenerates:
  - `docs/` HTML via WIDOCO (`make docs-widoco`, uses `tools/widoco.jar`; runs with `-ignoreIndividuals` so SKOS concepts are not duplicated as “Named Individuals”, `-includeAnnotationProperties` so annotation properties such as `gcdfo:theme` have an entry, and `-webVowl` so a WebVOWL diagram is published under `docs/webvowl/`)
    - `make docs-widoco` first builds `release/tmp/dfo-salmon-docs-input.ttl` via ROBOT `merge --collapse-import-closure true`
    - import resolution is driven by `release/tmp/robot-catalog.xml`, which maps `https://w3id.org/smn` to the smn release pinned as `SMN_PIN` in the Makefile, or to the file in `SMN_FLAT_TTL` if you set that variable (it is empty by default)
    - after export, `scripts/normalize_webvowl_json.py` — the one thing that touches `docs/webvowl/data/ontology.json` after WIDOCO writes it — compares the generated file semantically against the baseline the recipe passes it, which is the **working-tree** copy of that same file taken before WIDOCO ran (so a local refresh compares against the previous local run, not against the last commit); if nothing meaningful changed it restores the exact baseline bytes, otherwise it normalizes ids/order to keep the diff deterministic and reviewer-friendly. See [ADR-007](../adr/007-webvowl-duplicate-node-disambiguation.md) for how it keys nodes, and `docs/entrypoints.md` for where it sits in the recipe
    - the recipe runs under `set -e`, so a normalizer failure fails the build; CI's post-`make ci` clean-tree check covers `docs/webvowl/`, so a run that leaves the artifact changed fails the PR
    - and because that one file is both the baseline source and the `rsync` target, the recipe arms a shell trap that restores its pre-run bytes on failure — otherwise a failed run leaves raw generator output exactly where the next run reads its baseline, and that next run goes green over it. See [ADR-011](../adr/011-docs-widoco-restores-prerun-webvowl-baseline.md)
  - `docs/gcdfo.ttl` + `docs/gcdfo.owl` (ROBOT convert)
  - `docs/gcdfo.jsonld` (Python `rdflib` conversion)
  - SKOS blocks inside `docs/index.html` (via `scripts/generate_skos_section.py`)

## Release workflow (what you do vs what automation does)

### Per release (every new version `X.Y.Z`)

1. Update ontology header fields in `ontology/dfo-salmon.ttl`:
   - `dcterms:modified`
   - `owl:versionInfo`
   - `owl:versionIRI` (example: `https://w3id.org/gcdfo/salmon/0.0.9`)
   - `owl:priorVersion` (previous version IRI; previous version means the immediate earlier release)
2. Create the immutable snapshot for that version (served by GitHub Pages):
   - `make release-snapshot VERSION=X.Y.Z` (or `devenv shell make release-snapshot VERSION=X.Y.Z`)
3. Regenerate and verify; this fails if the snapshot is missing:
   - `make ci` (or `devenv shell make ci` if using nix/devenv)
4. Commit and push the updated artifacts under `docs/` (including `docs/releases/X.Y.Z/`).
5. Promote `CHANGELOG.md` `## [Unreleased]` to `## [X.Y.Z] - YYYY-MM-DD`.
6. After the release PR merges, create an **annotated** Git tag (a tag is a Git label for a specific commit) named `X.Y.Z` — bare, no `v` prefix — on the merge commit, then publish a GitHub Release with `--prerelease` whose body is that changelog entry.
7. Open the next development version in its own commit: set `owl:versionInfo` to the next version with `-dev` (after `0.0.10`, `"0.0.11-dev"`), set `owl:priorVersion` to the version IRI of the release, set `dcterms:modified` to the date, and remove `owl:versionIRI`. Until then, `make version-header` fails on the first change to `docs/gcdfo.*` after the release.

**Manual vs automated:** These release steps are manual (manual means you must run them yourself); CI (pull requests to `main` + pushes to `main`) does **not** create release snapshots or tags.

### One-time (W3ID setup)

To make version IRIs dereferenceable and to support content negotiation at the ontology IRI, you must open a PR to the upstream W3ID repo (`perma-id/w3id.org`) updating `gcdfo/salmon/.htaccess`.

After the one-time W3ID PR is merged and deployed, you should **not** need another W3ID PR for each future release, as long as:

- the `.htaccess` rule matches all versions (e.g., a `X.Y.Z` pattern), and
- you keep publishing `docs/releases/X.Y.Z/` in this repo for each release.

### Development versions

Between releases the ontology has no `owl:versionIRI`. WIDOCO then leaves out "This version" and puts its output folder in `docs/provenance/`. `scripts/generate_skos_section.py` heads the page "Development version" and calls the previous version "Last release", and `scripts/postprocess_widoco_html.py` puts the ontology IRI in the provenance.

### WIDOCO changelog note

WIDOCO can generate a changelog by comparing the current ontology to the prior version IRI; this requires the prior version files to be reachable (reachable means the HTTP URL resolves) at `https://dfo-pacific-science.github.io/dfo-salmon-ontology/releases/<version>/gcdfo.owl`.

### Clarifying “merge PR”

- When working on this repo, “merge PR” refers to merging PRs in `dfo-pacific-science/dfo-salmon-ontology`.
- When working on w3id redirects, “merge PR” refers to the W3ID maintainers merging your PR in `perma-id/w3id.org`.

## Guardrails (avoid “ghost” behavior)

- Prefer adding/changing metadata in `ontology/dfo-salmon.ttl` rather than hand-editing `docs/index.html`.
- Any repo-specific HTML/CSS/JS tweaks should be applied **idempotently** (safe to rerun without duplicating markup).
- If WIDOCO regeneration is added to the pipeline, treat `docs/index.html` as **generated output** and keep customizations in:
  - post-processing scripts, and/or
  - standalone assets under `docs/resources/`

## Metadata best practices (how to stay compliant)

WIDOCO best-practices docs recommend embedding key metadata in the ontology itself, notably:

- `vann:preferredNamespaceUri` and `vann:preferredNamespacePrefix` (namespace URI + prefix)
- `owl:versionIRI` and `owl:versionInfo` (version IRI + version string)
- `dcterms:creator` / `dcterms:contributor` / `dcterms:publisher` (attribution)
- `dcterms:license` (license)

See the WIDOCO tutorial and README links above for the full checklist and accepted metadata properties.
