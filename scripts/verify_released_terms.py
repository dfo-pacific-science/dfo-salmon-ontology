#!/usr/bin/env python3
"""Fail the build when a published gcdfo term disappears or changes its kind.

Data outside this repository uses the terms that a release published, so a term
that vanishes, or that turns from a class into a concept, breaks that data
without a message. This check reads every docs/releases/<version>/gcdfo.ttl in
release order, then ontology/dfo-salmon.ttl as it is now, which is what the next
release will publish. It fails unless each published term is either still there
with the same kind, or has a row in ontology/released-term-changes.csv.

To retire a term, keep it and mark it owl:deprecated true (docs/CONVENTIONS.md,
section 6.7.3). That needs no row. The module files in ontology/modules/ do not
count, because no release publishes them.

A term is a gcdfo: IRI with an rdf:type. Its kind is class, object property,
datatype property, annotation property, concept or scheme. A release file can
give one term two kinds, because ROBOT declares a class for a concept that has
members. Such a term changed its kind only when it lost both.

The columns of the file are:

  term         the published term, such as gcdfo:BroodYear
  change       "removed", or the old and new kind, such as "class to concept"
  release      the first release with the change; for a change that no release
               has yet, the version of the release that will carry it
  replacement  for a removed term, a gcdfo: term that is declared now, the full
               http(s) IRI of a term outside gcdfo, or "none"; for a change of
               kind, the term itself, because its IRI stays

A row that is malformed, or that matches no change, is an error. When a removed
term comes back, for example as a deprecated term, delete its row: the term then
carries its own record.

The check also reads every dcterms:isReplacedBy of a gcdfo: term. A replacement
in gcdfo: or smn: must be declared, in this ontology or in the smn file that the
build uses, and must not be deprecated itself.

Before it reads the ontology, the check runs against a built-in fixture in which
a term vanishes, a term changes kind, a replacement does not exist and several
rows are wrong, and it must report exactly those.

This is the gcdfo form of scripts/verify_released_terms.py in
salmon-domain-ontology.
"""

from __future__ import annotations

import argparse
import csv
import re
from pathlib import Path
from urllib.parse import unquote, urlparse
from xml.etree import ElementTree

from rdflib import Graph, URIRef
from rdflib.namespace import DCTERMS, OWL, RDF, RDFS, SKOS

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "ontology" / "dfo-salmon.ttl"
RELEASES = ROOT / "docs" / "releases"
RECORDED = ROOT / "ontology" / "released-term-changes.csv"

GCDFO = "https://w3id.org/gcdfo/salmon#"
SMN = "https://w3id.org/smn/"
ONTOLOGY = URIRef("https://w3id.org/gcdfo/salmon")
SMN_ONTOLOGY = "https://w3id.org/smn"

COLUMNS = ["term", "change", "release", "replacement"]
KINDS = {
    OWL.Class: "class",
    RDFS.Class: "class",
    OWL.ObjectProperty: "object property",
    OWL.DatatypeProperty: "datatype property",
    OWL.AnnotationProperty: "annotation property",
    SKOS.Concept: "concept",
    SKOS.ConceptScheme: "scheme",
}
VERSION = re.compile(r"[0-9]+\.[0-9]+\.[0-9]+")
# Stands for the release that will publish the ontology as it is now.
NEXT = "next"

Kinds = frozenset[str]
Terms = dict[URIRef, Kinds]
Changes = dict[tuple[URIRef, str], tuple[str, str]]


def version_key(version: str) -> tuple[int, ...]:
    # 0.0.999 was published in January 2026, after 0.0.2 and before 0.0.8. The
    # note at the top of CHANGELOG.md explains this one anomaly.
    if version == "0.0.999":
        return (0, 0, 2, 999)
    return tuple(int(part) for part in version.split("."))


def curie(term: URIRef) -> str:
    for prefix, namespace in (("gcdfo:", GCDFO), ("smn:", SMN)):
        if str(term).startswith(namespace):
            return prefix + str(term)[len(namespace):]
    return str(term)


def published_terms(graph: Graph) -> Terms:
    """Every gcdfo: term in the graph with its kinds."""
    kinds: dict[URIRef, set[str]] = {}
    for term, rdf_type in graph.subject_objects(RDF.type):
        if isinstance(term, URIRef) and str(term).startswith(GCDFO):
            kinds.setdefault(term, set()).update({KINDS[rdf_type]} if rdf_type in KINDS else ())
    return {term: frozenset(names or {"other"}) for term, names in kinds.items()}


def find_changes(releases: dict[str, Terms], current: Terms) -> Changes:
    """Map each (term, release it changed in) to (what happened, last release before that)."""
    changes: Changes = {}
    last: dict[URIRef, tuple[Kinds, str]] = {}
    removed: dict[URIRef, str] = {}
    ordered = sorted(releases, key=version_key)
    for version, terms in [*((v, releases[v]) for v in ordered), (NEXT, current)]:
        for term, (kinds, seen) in last.items():
            if term not in terms:
                if term not in removed:
                    changes[term, version] = ("removed", seen)
                    removed[term] = version
                continue
            if term in removed:
                del changes[term, removed.pop(term)]
            if not terms[term] & kinds:
                before, after = (" and ".join(sorted(names)) for names in (kinds, terms[term]))
                changes[term, version] = (f"{before} to {after}", seen)
        for term, kinds in terms.items():
            last[term] = (kinds, version)
    return changes


def check_rows(
    lines: list[str], changes: Changes, releases: dict[str, Terms], current: Terms,
    coming: str | None,
) -> tuple[set[tuple[URIRef, str]], list[str]]:
    """Return the changes that a row records, and a problem for each row that is wrong.

    coming is the version of the release that is being made, or None when none is.
    """
    recorded: set[tuple[URIRef, str]] = set()
    problems: list[str] = []
    reader = csv.DictReader(lines)
    if reader.fieldnames != COLUMNS:
        return recorded, [f"the header must be exactly '{','.join(COLUMNS)}', not {reader.fieldnames!r}"]
    latest = max(map(version_key, releases))
    for row in reader:
        where = f"line {reader.line_num}"
        if None in row or None in row.values():
            problems.append(f"{where}: a row has exactly four fields, {', '.join(COLUMNS)}")
            continue
        name, change, release, replacement = (row[column].strip() for column in COLUMNS)
        if not name.startswith("gcdfo:") or name == "gcdfo:":
            problems.append(f"{where}: {name!r} is not a gcdfo: term")
            continue
        if not VERSION.fullmatch(release):
            problems.append(f"{where}: {name} names {release!r}, which is not a release version")
            continue
        if release not in releases and version_key(release) <= latest:
            problems.append(f"{where}: {name} names release {release}, which docs/releases/ does not have")
            continue
        if release not in releases and coming not in (None, release):
            problems.append(f"{where}: {name} names release {release}, but the release being made is {coming}")
            continue
        term = URIRef(GCDFO + name[len("gcdfo:"):])
        key = (term, release if release in releases else NEXT)
        if key not in changes:
            problems.append(f"{where}: stale row, {name} has no change to record in release {release}")
            continue
        if key in recorded:
            problems.append(f"{where}: {name} already has a row for release {release}")
            continue
        recorded.add(key)
        happened = changes[key][0]
        if change != happened:
            problems.append(f"{where}: {name} says {change!r}, but what happened is {happened!r}")
        if happened != "removed":
            if replacement != name:
                problems.append(f"{where}: {name} kept its IRI, so its replacement is {name} itself")
        elif replacement.startswith("gcdfo:"):
            if URIRef(GCDFO + replacement[len("gcdfo:"):]) not in current:
                problems.append(f"{where}: {name} names {replacement} as its replacement, "
                                "which the ontology does not declare")
        elif replacement != "none" and (
            not re.match(r"https?://[^\s/]", replacement) or replacement.startswith(GCDFO)
        ):
            problems.append(f"{where}: {name} needs a replacement: a gcdfo: term, the full IRI of "
                            f"a term outside gcdfo, or none, not {replacement!r}")
    return recorded, problems


def check_replacements(build: Graph, smn: Graph) -> list[str]:
    """Return a problem for each dcterms:isReplacedBy that leads nowhere."""
    problems = []
    for term, target in sorted(build.subject_objects(DCTERMS.isReplacedBy)):
        if not str(term).startswith(GCDFO):
            continue
        # smn owns its terms, so only the smn file can say that one exists.
        owner = build if str(target).startswith(GCDFO) else smn if str(target).startswith(SMN) else None
        if owner is None:
            continue
        if (target, RDF.type, None) not in owner:
            problems.append(f"{curie(term)} is replaced by {curie(target)}, which is not declared")
        elif any(value.toPython() is True for value in owner.objects(target, OWL.deprecated)):
            problems.append(f"{curie(term)} is replaced by {curie(target)}, which is deprecated")
    return problems


PREFIXES = """
@prefix gcdfo: <https://w3id.org/gcdfo/salmon#> .
@prefix smn: <https://w3id.org/smn/> .
@prefix dcterms: <http://purl.org/dc/terms/> .
@prefix owl: <http://www.w3.org/2002/07/owl#> .
@prefix skos: <http://www.w3.org/2004/02/skos/core#> .
"""
# In release order 0.0.2, 0.0.999, 0.0.10. gcdfo:Returned is missing from the
# middle one only, and gcdfo:Settled had two kinds and kept one of them.
FIXTURE_RELEASES = {
    "0.0.10": """
        gcdfo:Kept a owl:Class . gcdfo:Retired a owl:Class . gcdfo:Vanished a owl:Class .
        gcdfo:Retyped a owl:Class . gcdfo:RecordedRetype a skos:Concept .
        gcdfo:Returned a owl:Class . gcdfo:Settled a owl:Class , skos:Concept .
        <https://w3id.org/gcdfo/salmon> a owl:Ontology .""",
    "0.0.2": """
        gcdfo:Kept a owl:Class . gcdfo:Vanished a owl:Class . gcdfo:RecordedRetype a owl:Class .
        gcdfo:RecordedRemoval a owl:ObjectProperty . gcdfo:Returned a owl:Class .""",
    "0.0.999": """
        gcdfo:Kept a owl:Class . gcdfo:Vanished a owl:Class . gcdfo:RecordedRetype a owl:Class .""",
}
FIXTURE_CURRENT = """
    gcdfo:Kept a owl:Class . gcdfo:Retyped a skos:Concept . gcdfo:RecordedRetype a skos:Concept .
    gcdfo:New a skos:Concept . gcdfo:Returned a owl:Class . gcdfo:Settled a skos:Concept .
    gcdfo:Retired a owl:Class ; owl:deprecated true ; dcterms:isReplacedBy smn:Real .
    gcdfo:BadOne dcterms:isReplacedBy smn:Invented . gcdfo:BadTwo dcterms:isReplacedBy smn:Old .
    gcdfo:BadThree dcterms:isReplacedBy gcdfo:Missing . gcdfo:BadFour dcterms:isReplacedBy gcdfo:Retired .
    gcdfo:Outside dcterms:isReplacedBy skos:Concept .
    smn:Invented a owl:Class ."""
FIXTURE_SMN = "smn:Real a owl:Class . smn:Old a owl:Class ; owl:deprecated true ."
FIXTURE_BAD_REPLACEMENTS = [
    "gcdfo:BadFour is replaced by gcdfo:Retired, which is deprecated",
    "gcdfo:BadOne is replaced by smn:Invented, which is not declared",
    "gcdfo:BadThree is replaced by gcdfo:Missing, which is not declared",
    "gcdfo:BadTwo is replaced by smn:Old, which is deprecated",
]
FIXTURE_ROWS = """term,change,release,replacement
gcdfo:RecordedRemoval,removed,0.0.999,none
gcdfo:RecordedRetype,class to concept,0.0.10,gcdfo:RecordedRetype"""
# Each bad row with the words its problem must contain.
FIXTURE_BAD_ROWS = {
    "gcdfo:Kept,removed,0.0.10,none": "stale row",
    "gcdfo:Returned,removed,0.0.999,none": "stale row",
    "gcdfo:Settled,class to concept,0.0.11,gcdfo:Settled": "stale row",
    "gcdfo:Vanished,removed,0.0.10,none": "stale row",
    "gcdfo:Vanished,removed,0.0.9,none": "does not have",
    "gcdfo:Vanished,removed,soon,none": "not a release version",
    "gcdfo:Vanished,removed,0.0.12,none": "the release being made is 0.0.11",
    "gcdfo:Vanished,removed,0.0.11,gcdfo:Missing": "does not declare",
    "gcdfo:Vanished,removed,0.0.11,": "needs a replacement",
    "gcdfo:Vanished,removed,0.0.11,smn:Real": "needs a replacement",
    "gcdfo:Vanished,removed,0.0.11,https://w3id.org/gcdfo/salmon#Kept": "needs a replacement",
    "gcdfo:Retyped,removed,0.0.11,gcdfo:Retyped": "what happened is",
    "gcdfo:Retyped,class to concept,0.0.11,gcdfo:Kept": "kept its IRI",
    "gcdfo:RecordedRemoval,removed,0.0.999,none": "already has a row",
    "Vanished,removed,0.0.11,none": "not a gcdfo: term",
    "gcdfo:Vanished,removed,0.0.11": "exactly four fields",
}
FIXTURE_GOOD_REPLACEMENTS = ("gcdfo:New", "https://w3id.org/smn/Real", "none")


def self_test() -> list[str]:
    """Run the check on the fixture and return what it got wrong, which is nothing when it works."""
    def graph(turtle: str) -> Graph:
        return Graph().parse(data=PREFIXES + turtle, format="turtle")

    releases = {version: published_terms(graph(turtle)) for version, turtle in FIXTURE_RELEASES.items()}
    build = graph(FIXTURE_CURRENT)
    current = published_terms(build)
    changes = find_changes(releases, current)
    rows = FIXTURE_ROWS.splitlines()
    errors = []

    recorded, problems = check_rows(rows, changes, releases, current, "0.0.11")
    unrecorded = {(curie(term), version) for term, version in changes.keys() - recorded}
    if unrecorded != {("gcdfo:Vanished", NEXT), ("gcdfo:Retyped", NEXT)}:
        errors.append(f"reported {sorted(unrecorded)} as changed with no row, "
                      "expected gcdfo:Vanished and gcdfo:Retyped")
    if problems:
        errors.append(f"reported correct rows: {problems}")

    for bad_row, expected in FIXTURE_BAD_ROWS.items():
        _, problems = check_rows([*rows, bad_row], changes, releases, current, "0.0.11")
        if len(problems) != 1 or expected not in problems[0]:
            errors.append(f"the row {bad_row!r} gave {problems}, expected one problem with {expected!r}")

    for replacement in FIXTURE_GOOD_REPLACEMENTS:
        for coming in (None, "0.0.11"):
            good = [*rows, f"gcdfo:Vanished,removed,0.0.11,{replacement}",
                    "gcdfo:Retyped,class to concept,0.0.11,gcdfo:Retyped"]
            recorded, problems = check_rows(good, changes, releases, current, coming)
            if recorded != changes.keys() or problems:
                errors.append(f"with the replacement {replacement}, still reported problems after "
                              f"every change had a correct row: {problems}")

    problems = check_replacements(build, graph(FIXTURE_SMN))
    if problems != FIXTURE_BAD_REPLACEMENTS:
        errors.append(f"reported {problems} for the replacements, expected {FIXTURE_BAD_REPLACEMENTS}")
    return errors


def smn_file(catalog: Path) -> Path:
    """The smn file that the ROBOT catalog gives to the build."""
    for entry in ElementTree.parse(catalog).iter("{urn:oasis:names:tc:entity:xmlns:xml:catalog}uri"):
        if entry.get("name") == SMN_ONTOLOGY:
            return Path(unquote(urlparse(entry.get("uri")).path))
    raise SystemExit(f"{catalog} has no entry for {SMN_ONTOLOGY}. Run 'make prepare-import-catalog'.")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--catalog", type=Path, default=ROOT / "release" / "tmp" / "robot-catalog.xml",
                        help="the ROBOT catalog that names the smn file (make prepare-import-catalog)")
    args = parser.parse_args()

    errors = self_test()
    if errors:
        print("The released term check failed its own fixture, so its verdict "
              "on the ontology cannot be trusted:")
        for error in errors:
            print(f"  {error}")
        return 1

    releases: dict[str, Terms] = {}
    for folder in sorted(path for path in RELEASES.glob("*") if path.is_dir()):
        path = folder / "gcdfo.ttl"
        if not VERSION.fullmatch(folder.name) or not path.exists():
            print(f"{folder.relative_to(ROOT).as_posix()}/ is not a release: it needs a name "
                  "such as 0.0.9 and a gcdfo.ttl file.")
            return 1
        releases[folder.name] = published_terms(Graph().parse(path, format="turtle"))
    build = Graph().parse(SOURCE, format="turtle")
    current = published_terms(build)
    # A development version such as 0.0.10-dev names the release 0.0.10.
    version = VERSION.match(str(build.value(ONTOLOGY, OWL.versionInfo)))
    coming = version.group() if version and version.group() not in releases else None

    published = {term for terms in releases.values() for term in terms}
    if not published or not current:
        print(f"Found {len(published)} terms in {len(releases)} release files and {len(current)} in "
              "the ontology. The check is not reading what it thinks it is, so it cannot pass.")
        return 1

    changes = find_changes(releases, current)
    recorded_path = RECORDED.relative_to(ROOT).as_posix()
    lines = RECORDED.read_text(encoding="utf-8").splitlines() if RECORDED.exists() else []
    recorded, problems = check_rows(lines, changes, releases, current, coming)
    unrecorded = sorted(changes.keys() - recorded, key=lambda key: (str(key[0]), key[1]))
    replacements = check_replacements(build, Graph().parse(smn_file(args.catalog), format="turtle"))

    if unrecorded or problems or replacements:
        print("❌ Released term check failed.")
        if unrecorded:
            print(f"\nPublished terms that are gone or changed kind, with no row in {recorded_path}: "
                  f"{len(unrecorded)}")
            print("Outside data may use them. Restore the term (to retire it, mark it "
                  "owl:deprecated true), or add a row that records the change.")
            for term, version in unrecorded:
                happened, seen = changes[term, version]
                now = "ontology/dfo-salmon.ttl" if version == NEXT else f"release {version}"
                print(f"  {curie(term)}: {happened} in {now}, last published before that in release {seen}")
        if problems:
            print(f"\nWrong rows in {recorded_path}: {len(problems)}")
            for problem in problems:
                print(f"  {problem}")
        if replacements:
            print(f"\nReplacements that lead nowhere: {len(replacements)}")
            for problem in replacements:
                print(f"  {problem}")
        return 1

    gone = sum(happened == "removed" for happened, _ in changes.values())
    retired = sum(1 for term in current if any(v.toPython() is True for v in build.objects(term, OWL.deprecated)))
    print(f"✅ Released terms: {len(published)} terms published in {len(releases)} releases, compared with "
          f"{len(current)} now ({retired} of them deprecated); {gone} removed and {len(changes) - gone} "
          f"changed kind, all recorded in {recorded_path}.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
