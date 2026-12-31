# ADR-012: Validation gates run in CI, use SHACL core only, and amend rather than replace the ROBOT profile

## Status

Accepted (2026-09-10)

## Context

`docs/attic/ADR-2025.md` (ADR-005, ADR-009, ADR-010 there) describes a quality-assurance
framework of ROBOT report, SHACL validation and SPARQL competency-question
tests. On 2026-08-10 a read-only verification in the metasalmon hub (queue
item B-44) found all three inert: the SHACL shapes had never been executed
and, once executed, rejected the repo's own example data; the competency
file held three queries in one `.rq`, which no engine parses; and
`robot-profile.yaml` replaced ROBOT's default report profile with two INFO
rules, so `--fail-on ERROR` had nothing it could fail on. Each had been green
for months.

Three choices had to be made to make the gates real, and each had a
competing option worth recording.

## Decision

1. **SHACL runs under pyshacl, pinned, inside `make test`.** ROBOT 1.9.8
   bundles Jena ARQ but not Jena SHACL (checked by listing the jar), so no
   Java-only path existed. pyshacl is pinned to `0.31.0` in
   `scripts/requirements.txt`, the newest release that resolves against the
   `rdflib==7.2.1` pin CI already relies on for the bytes of
   `docs/gcdfo.jsonld`; CI now installs from that file so there is one copy
   of the pins. The alternative — keeping SHACL out of `make ci` and
   documenting how to run it by hand — is what the repo had, in effect, and
   it is a gate nothing runs.

2. **The shapes use SHACL core only.** The two method-specific shapes need
   conditional targeting (constraints that apply only to snorkel surveys, or
   only to aerial ones). A SHACL-AF SPARQL-based target (`sh:target [ a
   sh:SPARQLTarget ]`) expresses that directly and keeps per-property
   messages, and pyshacl supports it under `--advanced`. It was rejected
   because an engine that does not implement SHACL-AF, or a pyshacl run
   without `--advanced`, ignores such a target **silently** and reports a
   vacuous pass — measured: the same shapes, same data, `Conforms: True`
   without the flag and `Conforms: False` with it. A silently vacuous shape
   is the defect being fixed. The core idiom used instead is an implication:
   `sh:or ( [ not this method ] [ this method's constraints ] )`. Its cost is
   a coarser report — engines report an `sh:or` failure at the shape, not
   the property — mitigated by a shape-level `sh:message` that names every
   constraint the branch holds.

3. **`robot-profile.yaml` carries the whole default profile with two rules
   changed, and a test pins that.** ROBOT offers no way to amend the default
   profile; `--profile` replaces it. So the file is `report_profile.txt` from
   the pinned jar with `missing_label` and `missing_definition` at INFO, and
   `scripts/validation-selftest.sh` fails if it differs from the jar's
   default by anything else — including after a ROBOT upgrade, which is the
   moment the file must be re-derived. The alternative of listing only the
   overrides is not available in ROBOT, and the alternative of a longer
   hand-curated list is how the two-line file came to be.

4. **Every gate has a fixture that makes it fail, and the self-test runs in
   `make test`.** `tests/fixtures/{shacl,sparql,robot}/` hold data broken on
   purpose; the self-test asserts each gate fails on its fixture *for the
   documented reason* (message present, control node absent, exact ERROR
   rule), not merely that it exits non-zero. The self-test was shown to go
   red against the pre-fix shapes and the pre-fix profile before it was
   wired in.

5. **A competency query that finds nothing fails.** When the gates first ran, this was only reported, because all three shipped queries named terms that the ontology does not declare. They were pointed at declared terms on 2026-12-24, each now finds an answer in the ontology or the example data, and zero rows is a failure. For the same reason a shape whose target class matches no record in the example data is a failure: an engine calls that a pass. Another file that a person gives to `scripts/shacl-validate.sh` fails only if no shape finds a record in it, because a file of surveys without estimates is correct data. Since 2026-12-25 each question must also give its stored answer, `cq-*.expected.tsv`.

6. **The ontology, its modules, the shapes, the example data and the queries may name only declared terms.** `scripts/check_declared_terms.py` (`make declared-terms`, inside `make test`) looks up each `gcdfo:` name in this ontology and each `smn:` name in the pinned smn. `scripts/config/undeclared-terms.known.tsv` lists the exceptions, with the reason for each and the files that it covers.

7. **Rules exist only for declared properties, and the ontology is part of the data that the engine reads (added 2026-12-25).** The shapes had rules for eleven `gcdfo:` properties that the ontology does not declare. The two method properties are now `sosa:usedProcedure`, with one rule for each method list. The rules for the other nine are deleted until a data set needs them; they are in the shapes file at commit `8a31d2c`. That leaves no rule for one method, so the two conditional shapes in decision 2 are gone, and `docs/CONVENTIONS.md` section 2.5 keeps the pattern. `scripts/shacl-validate.sh` writes the ontology and the data into one file, because pyshacl copies only class and property statements from `--ont-graph`, and then no method is in a list.

8. **A reasoner is a check again, since 2026-12-31: HermiT.** `make test`, and therefore `make ci`, runs `make reason` (`scripts/check-logic.sh`), so a contradiction that HermiT finds in this ontology read together with smn stops a pull request. The ELK reasoner had left the bundle earlier in December 2026, because neither ontology says that two classes exclude each other and ELK passed all ten planted mistakes. That has not changed: today a pass says little about a new term, and `make term-kinds` and `make observed-target` stay because they find mistakes that HermiT passes. The check is there for the first change here, or the first smn release, that adds such a statement. HermiT takes the place of ELK because it is as fast here and finds clashes that ELK ignores, such as two properties that exclude each other, or at least 2 and at most 1 value of the same property. JFact stays a manual step (`make reason-all`), because it finds only one mistake more, a wrong value for `xsd:date`, and misses an object property that can never be used. `docs/ROBOT_SETUP.md` lists what was tested.

## Consequences

### Positive

- `make ci` now executes the shapes, the queries and all 32 default ROBOT
  rules, and fails if any of the three gates stops being able to fail.
- The first run of the re-enabled ROBOT checks found a genuine defect
  (`duplicate_label` on `gcdfo:WildSalmonPolicy` / `gcdfo:WildSalmonPolicyTheme`).
  The theme is relabelled "Wild Salmon Policy Assessment" in the same pull request.

### Negative

- One Python gate in an otherwise Java toolchain; contributors need
  `pip install -r scripts/requirements.txt`.
- SHACL reports for the conditional shapes name the shape, not the failing
  property.

### Neutral

- `ontology/sparql/example-competency-questions.rq` is gone; its three
  queries live one per file under `ontology/sparql/competency/`, unchanged
  in what they ask.

## More Information

- The verification that found the gates inert:
  metasalmon `knowledge/plans/2026-08-10-gcdfo-validation-layer-verification.md`.
- The before/after evidence for each gate is in the pull request that landed
  this ADR and in `CHANGELOG.md` (Unreleased).
- `docs/ROBOT_SETUP.md` carries the profile's provenance and the current
  baseline; `docs/tech-debt.md` carries what the running gates found.

## Related

- [ADR-007](007-webvowl-duplicate-node-disambiguation.md) — the previous
  placebo gate in this repo, and the lesson that a gate needs a test it can
  fail.
- `docs/attic/ADR-2025.md` ADR-005, ADR-009, ADR-010 — the framework these gates
  implement.
