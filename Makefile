# DFO Salmon Ontology Makefile
# Provides convenient commands for ontology development and quality checking

ROBOT_VERSION := 1.9.8
ROBOT_JAR := tools/robot.jar
ROBOT_URL := https://github.com/ontodev/robot/releases/download/v$(ROBOT_VERSION)/robot.jar
WIDOCO_VERSION := 1.4.25
WIDOCO_JAR := tools/widoco.jar
WIDOCO_URL := https://github.com/dgarijo/Widoco/releases/download/v$(WIDOCO_VERSION)/widoco-$(WIDOCO_VERSION)-jar-with-dependencies_JDK-17.jar
DSU_ONTOLOGY_DIR ?= ../data-stewardship-unit/data/ontology
# Every target reads the smn release in SMN_PIN. To build against another smn
# file, name it: make SMN_FLAT_TTL=../salmon-domain-ontology/salmon-domain-ontology.ttl test
# Do not commit generated files from such a build, because CI uses SMN_PIN. Until
# December 2026 a neighbouring smn checkout was used without asking.
SMN_FLAT_TTL ?=
# Pinned to an smn RELEASE, not an intermediate commit: a downstream that
# resolves this closure must be able to point at a tagged, immutable artifact.
# Bump deliberately; the SSSOM mapping set's object_source_version cites it.
SMN_PIN ?= d2bf2f153212184744a36429e3778121fe561d9e
# The smn release file. verify-mappings always reads this one, because the file in
# SMN_FLAT_TTL can hold terms that no smn release has.
SMN_PINNED_TTL := release/tmp/smn-$(SMN_PIN).ttl
ROBOT_CATALOG := release/tmp/robot-catalog.xml
WIDOCO_ONTOLOGY_INPUT := release/tmp/dfo-salmon-docs-input.ttl

.PHONY: help quality-check reason released-terms release-checksums term-kinds observed-target convert clean install-robot install-widoco theme-coverage alpha-lint check-modules declared-terms repeated-smn-terms shacl-validate competency-questions validation-selftest test ci-sync-artifacts docs-refresh docs-widoco docs-widoco-input docs-serializations docs-skos docs-postprocess published-modules version-header prepare-import-catalog release-snapshot

# Default target
help:
	@echo "DFO Salmon Ontology - Available Commands:"
	@echo ""
	@echo "Quality & Validation:"
	@echo "  quality-check    Run the ROBOT report on this ontology, alone and together with smn"
	@echo "  released-terms  Check that no published term vanished or changed kind without a record, and list the changed definitions"
	@echo "  release-checksums  Check that each release in docs/releases/ agrees with its MANIFEST.sha256"
	@echo "  term-kinds      Check that no IRI is both a class or property and a SKOS concept"
	@echo "  observed-target Check that no class is both an observed value and a target, with smn loaded"
	@echo "  reason          Check with the ELK reasoner that the ontology and smn do not contradict each other, and write the inferred ontology to release/artifacts/"
	@echo "  reason-all      Run all available reasoners (ELK, HermiT, JFact)"
	@echo "  theme-coverage  Run gcdfo:theme coverage SPARQL check (writes release/tmp/theme-coverage.tsv)"
	@echo "  alpha-lint      Run alpha migration SPARQL lints (year-basis scheme, variable decomposition, skos:*Match property lint) and check that every term has a label and a definition"
	@echo "  check-modules   Merge each ontology/modules/ overlay with core and check the result"
	@echo "  declared-terms  Check that the ontology, modules, shapes, example data and queries name only declared gcdfo: and smn: terms"
	@echo "  repeated-smn-terms  Check that smn says everything that this ontology repeats about smn terms"
	@echo "  published-modules  Check that every gcdfo: term a module uses is in a published file, and that the web page has an entry for every gcdfo: term"
	@echo "  version-header  Check that docs/gcdfo.ttl does not claim to be a release that it differs from"
	@echo "  shacl-validate  Run the SHACL shapes over ontology/examples/sample-survey-data.ttl (pyshacl)"
	@echo "  competency-questions  Execute each ontology/sparql/competency/*.rq separately; fail if one does not parse, finds nothing or does not give its stored answer"
	@echo "  validation-selftest   Prove every gate fails on its broken fixture under tests/fixtures/"
	@echo "  test            Run fast validation bundle: verify-mappings + released-terms + release-checksums + theme-coverage + alpha-lint + term-kinds + observed-target + reason + check-modules + declared-terms + repeated-smn-terms + shacl-validate + competency-questions + validation-selftest"
	@echo "  ci-sync-artifacts Run make ci, then stage every docs/ artifact it regenerates"
	@echo ""
	@echo "Format Conversion:"
	@echo "  convert-owl     Convert to OWL format"
	@echo "  convert-json    Convert to JSON-LD format"
	@echo ""
	@echo "Setup:"
	@echo "  install-robot   Download ROBOT JAR file"
	@echo "  install-widoco  Download WIDOCO JAR file"
	@echo "  clean          Remove generated files"
	@echo ""
	@echo "Documentation:"
	@echo "  docs           Open documentation in browser"
	@echo "  docs-widoco    Regenerate WIDOCO HTML docs into docs/"
	@echo "  docs-widoco-input  Build merged WIDOCO input with collapsed import closure"
	@echo "  release-snapshot VERSION=X.Y.Z  Create an immutable docs snapshot under docs/releases/VERSION/"

$(SMN_PINNED_TTL):
	@mkdir -p $(@D)
	@curl -sfL "https://raw.githubusercontent.com/salmon-data-mobilization/salmon-domain-ontology/$(SMN_PIN)/salmon-domain-ontology.ttl" -o $@.part \
	  || { echo "❌ Failed to fetch pinned smn commit $(SMN_PIN); stopping rather than checking against a missing file."; rm -f $@.part; exit 1; }
	@mv $@.part $@

prepare-import-catalog: $(if $(wildcard $(SMN_FLAT_TTL)),,$(SMN_PINNED_TTL))
	@mkdir -p release/tmp
	@set -e; \
	SMN_FILE="$(SMN_FLAT_TTL)"; \
	GCDFO_URI=$$(python3 -c 'import pathlib,sys; print(pathlib.Path(sys.argv[1]).resolve().as_uri())' ontology/dfo-salmon.ttl); \
	if [ -f "$$SMN_FILE" ]; then \
		SMN_URI=$$(python3 -c 'import pathlib,sys; print(pathlib.Path(sys.argv[1]).resolve().as_uri())' "$$SMN_FILE"); \
		printf '%s\n' \
			'<?xml version="1.0" encoding="UTF-8"?>' \
			'<catalog prefer="public" xmlns="urn:oasis:names:tc:entity:xmlns:xml:catalog">' \
			"  <uri name=\"https://w3id.org/smn\" uri=\"$$SMN_URI\"/>" \
			"  <uri name=\"https://w3id.org/smn/\" uri=\"$$SMN_URI\"/>" \
			"  <uri name=\"https://w3id.org/smn/smn.ttl\" uri=\"$$SMN_URI\"/>" \
			"  <uri name=\"https://w3id.org/smn/salmon-domain-ontology.ttl\" uri=\"$$SMN_URI\"/>" \
			"  <uri name=\"https://w3id.org/gcdfo/salmon\" uri=\"$$GCDFO_URI\"/>" \
			'</catalog>' \
			> "$(ROBOT_CATALOG)"; \
		echo "⚠️  ROBOT catalog maps smn import to $(SMN_FLAT_TTL), not to the pinned release; do not commit files that this build generates"; \
	else \
		if [ -n "$$SMN_FILE" ]; then echo "No file at SMN_FLAT_TTL=$$SMN_FILE; using the pinned smn release instead"; fi; \
		SMN_URI=$$(python3 -c 'import pathlib,sys; print(pathlib.Path(sys.argv[1]).resolve().as_uri())' $(SMN_PINNED_TTL)); \
		printf '%s\n' \
			'<?xml version="1.0" encoding="UTF-8"?>' \
			'<catalog prefer="public" xmlns="urn:oasis:names:tc:entity:xmlns:xml:catalog">' \
			"  <uri name=\"https://w3id.org/smn\" uri=\"$$SMN_URI\"/>" \
			"  <uri name=\"https://w3id.org/smn/\" uri=\"$$SMN_URI\"/>" \
			"  <uri name=\"https://w3id.org/gcdfo/salmon\" uri=\"$$GCDFO_URI\"/>" \
			> "$(ROBOT_CATALOG)"; \
		printf '%s\n' '</catalog>' >> "$(ROBOT_CATALOG)"; \
		echo "✅ ROBOT catalog maps smn import to pinned commit $(SMN_PIN)"; \
	fi

# Quality checking with proper ROBOT configuration. docs-widoco-input writes this
# ontology and smn to one file, which the second of the two reports reads.
quality-check: docs-widoco-input
	@echo "🔍 Running ROBOT quality check..."
	@ROBOT_CATALOG=$(ROBOT_CATALOG) ./scripts/robot-quality-check.sh

# The logic check, and a part of `test`. It also writes the inferred file, for people
# who want to read it. It passes the usual mistakes, because core and smn declare
# nothing disjoint; term-kinds and observed-target find two of those.
reason: prepare-import-catalog
	@echo "🧠 Running OWL reasoner (ELK)..."
	@ROBOT_JAR=$(ROBOT_JAR) ROBOT_CATALOG=$(ROBOT_CATALOG) ./scripts/check-logic.sh ontology/dfo-salmon.ttl

# HermiT and JFact also read what ELK ignores, such as cardinalities. No check runs them.
reason-all: reason
	@echo "🧠 Running HermiT reasoner..."
	@java -jar $(ROBOT_JAR) reason \
		--catalog $(ROBOT_CATALOG) \
		--input ontology/dfo-salmon.ttl \
		--reasoner HermiT \
		--output release/artifacts/hermit-inferred.ttl
	@echo "🧠 Running JFact reasoner..."
	@java -jar $(ROBOT_JAR) reason \
		--catalog $(ROBOT_CATALOG) \
		--input ontology/dfo-salmon.ttl \
		--reasoner JFact \
		--output release/artifacts/jfact-inferred.ttl
	@echo "✅ All reasoners completed."

# Format conversion
convert-owl: prepare-import-catalog
	@echo "🔄 Converting to OWL format..."
	@mkdir -p release/artifacts
	@java -jar $(ROBOT_JAR) convert \
		--catalog $(ROBOT_CATALOG) \
		--input ontology/dfo-salmon.ttl \
		--output release/artifacts/dfo-salmon.owl
	@echo "✅ OWL conversion completed."

convert-json:
	@echo "🔄 Converting to JSON-LD format..."
	@mkdir -p release/artifacts
	@python3 scripts/convert_ttl_to_jsonld.py ontology/dfo-salmon.ttl release/artifacts/dfo-salmon.jsonld
	@echo "✅ JSON-LD conversion completed."

theme-coverage: check-robot prepare-import-catalog
	@echo "🔎 Running theme coverage check..."
	@mkdir -p release/tmp
	@java -jar $(ROBOT_JAR) query \
		--catalog $(ROBOT_CATALOG) \
		--input ontology/dfo-salmon.ttl \
		--query scripts/sparql/theme-coverage.rq \
		release/tmp/theme-coverage.tsv
	@if [ -s release/tmp/theme-coverage.tsv ]; then \
		echo "❌ Theme coverage found issues. Inspect release/tmp/theme-coverage.tsv."; \
		exit 1; \
	else \
		echo "✅ Theme coverage clean (release/tmp/theme-coverage.tsv is empty)."; \
	fi

alpha-lint: check-robot prepare-import-catalog
	@ROBOT_CATALOG=$(ROBOT_CATALOG) ./scripts/run-sparql-lint.sh ontology/dfo-salmon.ttl

term-kinds: check-robot prepare-import-catalog
	@ROBOT_JAR=$(ROBOT_JAR) ROBOT_CATALOG=$(ROBOT_CATALOG) ./scripts/check-term-kinds.sh ontology/dfo-salmon.ttl

observed-target: check-robot prepare-import-catalog
	@ROBOT_JAR=$(ROBOT_JAR) ROBOT_CATALOG=$(ROBOT_CATALOG) ./scripts/check-observed-target.sh ontology/dfo-salmon.ttl

verify-mappings: $(SMN_PINNED_TTL)
	@python3 scripts/verify_mappings.py --smn $(SMN_PINNED_TTL) --smn-pin $(SMN_PIN)

# Compares ontology/dfo-salmon.ttl with every file in docs/releases/. It runs its
# own known-bad fixture first, so a green result means that it can still fail.
released-terms: prepare-import-catalog
	@python3 scripts/verify_released_terms.py --catalog $(ROBOT_CATALOG)

release-checksums:
	@python3 scripts/verify_release_checksums.py

# The optional modules in ontology/modules/ are not imported by core, so most
# targets in this file load core without them. This one merges each module with
# core the way ontology/modules/README.md tells contributors to, and checks what
# that merge produces. declared-terms, released-terms and published-modules read
# the module files alone. It is part of `test` on purpose: before it existed,
# the overlays were excluded from validation and a defect in them could not fail
# any build.
check-modules: check-robot prepare-import-catalog
	@ROBOT_JAR=$(ROBOT_JAR) ROBOT_CATALOG=$(ROBOT_CATALOG) ./scripts/check-modules.sh

# The SHACL shapes, the competency queries and the self-test that proves both
# (and the ROBOT gate) can fail. Until 2026-09-10 none of the three ran
# anywhere: the shapes were never executed (and, once executed, rejected the
# repo's own example data), the competency file held three queries in one
# .rq so no engine could parse it, and robot-profile.yaml replaced ROBOT's
# default profile with two INFO rules. They are part of `test` on purpose;
# a gate outside `make ci` is a gate nothing runs.
declared-terms: prepare-import-catalog
	@ROBOT_CATALOG=$(ROBOT_CATALOG) python3 scripts/check_declared_terms.py

# quality-check finds a second definition or label of an smn class or property. This
# one also reads smn concepts, and it also finds another kind, parent, domain, range,
# inverse, broader concept or scheme. It does not compare labels.
repeated-smn-terms: prepare-import-catalog
	@ROBOT_CATALOG=$(ROBOT_CATALOG) python3 scripts/check_repeated_smn_terms.py

shacl-validate:
	@./scripts/shacl-validate.sh

competency-questions: check-robot prepare-import-catalog
	@ROBOT_JAR=$(ROBOT_JAR) ROBOT_CATALOG=$(ROBOT_CATALOG) ./scripts/run-competency-questions.sh

validation-selftest: check-robot prepare-import-catalog
	@ROBOT_JAR=$(ROBOT_JAR) ROBOT_CATALOG=$(ROBOT_CATALOG) ./scripts/validation-selftest.sh

test: verify-mappings released-terms release-checksums theme-coverage alpha-lint term-kinds observed-target reason check-modules declared-terms repeated-smn-terms shacl-validate competency-questions validation-selftest
	@echo "✅ Test bundle completed (mapping-set structure + released terms + release checksums + theme coverage + alpha-lint + term kinds + observed and target + logic + module overlays + declared terms + repeated smn terms + SHACL + competency questions + validation self-test)."

ci:
	@echo "🔁 Running full CI bundle (tests, quality, docs)..."
	@$(MAKE) test
	@$(MAKE) quality-check
	@$(MAKE) docs-refresh
	@$(MAKE) published-modules
	@$(MAKE) version-header
	@echo "✅ CI bundle completed."

# Every tracked path `make ci` regenerates. This is the single list of that
# set: `.github/workflows/ci.yml` rejects *any* uncommitted change left after
# `make ci` across the whole worktree, and deliberately does not repeat these
# paths, because two copies of one list is how they drifted apart before.
#
# Directory pathspecs for the three WIDOCO-owned trees are deliberate.
# `docs-widoco` rsyncs each of them wholesale, so naming individual files lets
# a WIDOCO upgrade emit one this helper silently skips — which is exactly how
# `docs/webvowl/data/ontology.json` stayed out of the helper while CI enforced
# it. `docs/resources/gcdfo-*.{css,js}` are repo-authored overrides that live
# inside a generated tree; they are staged too when edited, which is intended,
# since they ship as part of the same docs build.
#
# `.gitattributes` marks these paths as generated, except docs/resources, so that
# GitHub folds them in a review. A new path here needs a line there too.
CI_ARTIFACT_PATHS := \
	docs/gcdfo.ttl docs/gcdfo.owl docs/gcdfo.jsonld \
	docs/index.html docs/index-en.html \
	docs/modules docs/provenance docs/resources docs/webvowl

# No `|| true` here: a `git add` that fails must not print a success mark over
# the failure, which is the same fault this target's own `make ci` dependency
# was fixed for.
ci-sync-artifacts: ci
	@git add -- $(CI_ARTIFACT_PATHS)
	@set -e; \
	STAGED="$$(git diff --cached --name-only -- $(CI_ARTIFACT_PATHS))"; \
	if [ -n "$$STAGED" ]; then \
		echo "✅ Staged generated docs artifacts after make ci:"; \
		printf '%s\n' "$$STAGED" | sed 's/^/   /'; \
	else \
		echo "✅ make ci changed no generated docs artifacts; nothing to stage."; \
	fi

# Setup
install-robot:
	@echo "📥 Downloading ROBOT..."
	@mkdir -p tools
	@if command -v curl >/dev/null 2>&1; then \
		curl -fL --retry 3 --retry-delay 2 $(ROBOT_URL) -o $(ROBOT_JAR); \
	elif command -v wget >/dev/null 2>&1; then \
		wget -O $(ROBOT_JAR) $(ROBOT_URL); \
	else \
		echo "Neither curl nor wget is available; please install one to fetch ROBOT."; \
		exit 1; \
	fi
	@echo "✅ ROBOT installed at $(ROBOT_JAR)"

# WIDOCO setup
install-widoco:
	@echo "📥 Downloading WIDOCO..."
	@mkdir -p tools
	@if command -v curl >/dev/null 2>&1; then \
		curl -fL --retry 3 --retry-delay 2 $(WIDOCO_URL) -o $(WIDOCO_JAR); \
	elif command -v wget >/dev/null 2>&1; then \
		wget -O $(WIDOCO_JAR) $(WIDOCO_URL); \
	else \
		echo "Neither curl nor wget is available; please install one to fetch WIDOCO."; \
		exit 1; \
	fi
	@echo "✅ WIDOCO installed at $(WIDOCO_JAR)"

# Cleanup
clean:
	@echo "🧹 Cleaning generated files..."
	@rm -rf release/artifacts/*.ttl
	@rm -rf release/artifacts/*.owl
	@rm -rf release/artifacts/*.jsonld
	@rm -rf release/artifacts/*.html
	@rm -rf release/artifacts/*.log
	@echo "✅ Cleanup completed."

# Documentation
docs:
	@echo "📚 Opening documentation..."
	@open docs/CONVENTIONS.md || xdg-open docs/CONVENTIONS.md || echo "Please open docs/CONVENTIONS.md manually"

# Refresh docs artifacts (serializations + index.html SKOS section)
docs-widoco-input: check-robot prepare-import-catalog
	@echo "📦 Building WIDOCO input with collapsed import closure..."
	@mkdir -p release/tmp
	@java -jar $(ROBOT_JAR) merge \
		--catalog $(ROBOT_CATALOG) \
		--input ontology/dfo-salmon.ttl \
		--collapse-import-closure true \
		--output $(WIDOCO_ONTOLOGY_INPUT)
	@echo "✅ Wrote $(WIDOCO_ONTOLOGY_INPUT)"

# The normalizer's baseline is the WORKING-TREE copy of
# docs/webvowl/data/ontology.json, deliberately: repeated local refreshes then
# compare against the previous local run rather than against the last commit.
# The cost of that choice is that one file is both the baseline source and the
# rsync target, so a failure anywhere between the rsync and a successful
# normalize would leave raw generator bytes sitting exactly where the next run
# reads its baseline — and that next run finds the raw output semantically equal
# to its (raw) baseline, restores it, and goes green over un-normalized output.
#
# The trap closes that window by putting the pre-run bytes back on failure. It
# can do so exactly, because $$BASELINE already IS a copy of those bytes; the
# property that makes the defect possible is the one that makes the repair free.
# It is disarmed the moment the normalizer succeeds: from there the file holds
# normalized output and every remaining command is cleanup.
#
# What it covers: any non-zero exit under `set -e`. What it does not: the shell
# being killed by a signal, where no EXIT trap runs at all and
# `git checkout -- docs/webvowl/data/ontology.json` is still the repair.
#
# Retires when: docs-widoco stops overwriting the file it uses as its own
# baseline — e.g. if the normalizer runs inside $$OUT and only normalized bytes
# are ever copied into docs/. It does NOT retire by taking the baseline from
# `git show HEAD:`: that was considered and rejected, because it discards the
# local-refresh comparison above (ADR-011, ruled 2026-09-14).
docs-widoco: check-widoco docs-widoco-input
	@echo "🧙 Regenerating WIDOCO docs..."
	@set -e; \
	OUT="release/tmp/widoco"; \
	BASELINE="release/tmp/webvowl-baseline.json"; \
	WEBVOWL_JSON="docs/webvowl/data/ontology.json"; \
	rm -rf "$$OUT"; \
	mkdir -p "$$OUT"; \
	if [ -f "$$WEBVOWL_JSON" ]; then cp "$$WEBVOWL_JSON" "$$BASELINE"; PRERUN="$$BASELINE"; else rm -f "$$BASELINE"; PRERUN=""; fi; \
	trap 'st=$$?; [ "$$st" -eq 0 ] || { echo "↩️  docs-widoco failed (status $$st); restoring the pre-run $$WEBVOWL_JSON rather than leaving raw WIDOCO output in the tree" >&2; if [ -n "$$PRERUN" ]; then cp "$$PRERUN" "$$WEBVOWL_JSON"; else rm -f "$$WEBVOWL_JSON"; fi; }; exit $$st' EXIT; \
		java -jar $(WIDOCO_JAR) \
			-ontFile $(WIDOCO_ONTOLOGY_INPUT) \
			-outFolder "$$OUT" \
			-ignoreIndividuals \
			-includeAnnotationProperties \
			-uniteSections \
			-webVowl \
			-rewriteAll \
			-noPlaceHolderText; \
	if [ -f "$$OUT/index-en.html" ] && [ ! -f "$$OUT/index.html" ]; then \
		cp "$$OUT/index-en.html" "$$OUT/index.html"; \
	fi; \
	rsync -a --exclude "/ontology.*" --exclude "/readme.md" "$$OUT/" docs/; \
	if [ -n "$$PRERUN" ]; then \
		python3 scripts/normalize_webvowl_json.py "$$WEBVOWL_JSON" --baseline "$$PRERUN" --ontology $(WIDOCO_ONTOLOGY_INPUT); \
	else \
		python3 scripts/normalize_webvowl_json.py "$$WEBVOWL_JSON" --ontology $(WIDOCO_ONTOLOGY_INPUT); \
	fi; \
	trap - EXIT; \
	rm -f docs/ontology.jsonld docs/ontology.nt docs/ontology.owl docs/ontology.ttl; \
	rm -f "$$BASELINE"; \
	rm -rf "$$OUT"; \
	echo "✅ WIDOCO regenerated into docs/"

docs-serializations: check-robot prepare-import-catalog
	@echo "🔄 Regenerating docs/ downloadable serializations..."
	@mkdir -p docs
	@java -jar $(ROBOT_JAR) convert --catalog $(ROBOT_CATALOG) --input ontology/dfo-salmon.ttl --output docs/gcdfo.ttl
	@java -jar $(ROBOT_JAR) convert --catalog $(ROBOT_CATALOG) --input ontology/dfo-salmon.ttl --output docs/gcdfo.owl
	@python3 scripts/convert_ttl_to_jsonld.py ontology/dfo-salmon.ttl docs/gcdfo.jsonld
	@echo "✅ Wrote docs/gcdfo.ttl, docs/gcdfo.owl, docs/gcdfo.jsonld"

docs-skos:
	@echo "🧾 Refreshing SKOS sections in docs/index.html, and docs/modules/..."
	@python3 scripts/generate_skos_section.py
	@echo "✅ Updated docs/index.html SKOS section (and enforced OWL-before-SKOS ordering) and docs/modules/"

docs-postprocess:
	@echo "🧩 Applying project-specific WIDOCO post-processing..."
	@python3 scripts/postprocess_widoco_html.py
	@echo "✅ WIDOCO post-processing complete."

docs-refresh: docs-widoco docs-serializations docs-skos docs-postprocess
	@echo "✅ Docs refresh complete."

# Runs in `make ci` after docs-refresh, and not in `make test`, because it reads what
# docs-refresh has just written: before that, a new module has no published file.
published-modules:
	@python3 scripts/verify_published_modules.py

# Also after docs-refresh, because it compares docs/gcdfo.* with the release.
version-header:
	@python3 scripts/verify_version_header.py

# Create an immutable snapshot of the current published artifacts under docs/releases/<version>/.
#
# This is intended for GitHub Pages publishing when Pages is configured to serve from /docs.
# Snapshots are treated as immutable: by default, the target refuses to overwrite an existing folder.
#
# Usage:
#   make release-snapshot VERSION=0.1.0
#   make release-snapshot VERSION=0.1.0 FORCE=1   # overwrite (not recommended)
release-snapshot: docs-refresh
	@if [ -z "$(VERSION)" ]; then \
		echo "❌ VERSION is required (e.g., make release-snapshot VERSION=0.1.0)"; \
		exit 1; \
	fi
	@set -e; \
	DEST="docs/releases/$(VERSION)"; \
	if [ -d "$$DEST" ] && [ "$(FORCE)" != "1" ]; then \
		echo "❌ Snapshot already exists: $$DEST (set FORCE=1 to overwrite)"; \
		exit 1; \
	fi; \
	mkdir -p "$$DEST"; \
		cp docs/gcdfo.ttl "$$DEST/gcdfo.ttl"; \
		cp docs/gcdfo.owl "$$DEST/gcdfo.owl"; \
		cp docs/gcdfo.jsonld "$$DEST/gcdfo.jsonld"; \
		mkdir -p "$$DEST/modules"; \
		cp docs/modules/*.ttl "$$DEST/modules/"; \
		if command -v sha256sum >/dev/null 2>&1; then SHA256="sha256sum"; else SHA256="shasum -a 256"; fi; \
		(cd "$$DEST" && $$SHA256 gcdfo.ttl gcdfo.owl gcdfo.jsonld modules/*.ttl > MANIFEST.sha256); \
		MODULE_LINKS="$$(cd docs/modules && for f in *.ttl; do printf '      <li><a href="modules/%s">Module %s (TTL)</a></li>\n' "$$f" "$${f%.ttl}"; done)"; \
		printf '%s\n' \
			'<!DOCTYPE html>' \
			'<html lang="en">' \
			'<head>' \
				'  <meta charset="UTF-8" />' \
				'  <meta name="viewport" content="width=device-width, initial-scale=1" />' \
				'  <link rel="canonical" href="https://w3id.org/gcdfo/salmon/$(VERSION)" />' \
				'  <title>DFO Salmon Ontology — Version $(VERSION)</title>' \
				'</head>' \
				'<body>' \
				'  <main>' \
			'    <h1>DFO Salmon Ontology — Version $(VERSION)</h1>' \
			'    <p>This is an immutable release snapshot hosted from GitHub Pages.</p>' \
			'    <h2>Download</h2>' \
			'    <ul>' \
			'      <li><a href="gcdfo.ttl">Turtle (TTL)</a></li>' \
			'      <li><a href="gcdfo.owl">RDF/XML (OWL)</a></li>' \
			'      <li><a href="gcdfo.jsonld">JSON-LD</a></li>' \
			"$$MODULE_LINKS" \
			'    </ul>' \
			'    <h2>Links</h2>' \
			'    <ul>' \
			'      <li>Latest documentation: <a href="https://w3id.org/gcdfo/salmon">https://w3id.org/gcdfo/salmon</a></li>' \
			'      <li>Repository: <a href="https://github.com/dfo-pacific-science/dfo-salmon-ontology">https://github.com/dfo-pacific-science/dfo-salmon-ontology</a></li>' \
			'    </ul>' \
			'  </main>' \
			'</body>' \
			'</html>' \
			> "$$DEST/index.html"
	@echo "✅ Wrote snapshot: docs/releases/$(VERSION)/ (index.html + gcdfo.{ttl,owl,jsonld} + modules/*.ttl + MANIFEST.sha256)"

# Check if ROBOT is installed
check-robot:
	@if [ ! -f "$(ROBOT_JAR)" ]; then \
		echo "❌ ROBOT not found at $(ROBOT_JAR). Run 'make install-robot' first."; \
		exit 1; \
	fi

# Check if WIDOCO is installed
check-widoco:
	@if [ ! -f "$(WIDOCO_JAR)" ]; then \
		echo "❌ WIDOCO not found at $(WIDOCO_JAR). Run 'make install-widoco' first."; \
		exit 1; \
	fi

# Ensure ROBOT is installed before running commands that need it
quality-check reason reason-all convert-owl convert-json: check-robot
