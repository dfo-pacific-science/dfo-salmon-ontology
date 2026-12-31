#!/usr/bin/env python3
"""Fail the build when a published gcdfo term disappears or changes its kind.

Data outside this repository uses the terms that a release published, so a term
that vanishes, or that turns from a class into a concept, breaks that data
without a message. This check reads the files of every release in
docs/releases/<version>/, in release order, then the source as it is now, which
is what the next release will publish. It fails unless each published term is
either still there with the same kind, or has a row in
ontology/released-term-changes.csv.

The files of a release are gcdfo.ttl and, if there are any, modules/*.ttl. The
source of the first is ontology/dfo-salmon.ttl, and of the others,
ontology/modules/*.ttl. The main file does not load the modules, so a term that
moves from the main file to a module counts as removed.

To retire a term, keep it and mark it owl:deprecated true (docs/CONVENTIONS.md,
section 6.7.3). That needs no row.

A term is a gcdfo: IRI with an rdf:type. Its kind is class, object property,
datatype property, annotation property, concept or scheme. A release file can
give one term two kinds, because ROBOT declares a class for a concept that has
members. Such a term changed its kind only when it lost both.

The columns of the file are:

  term         the published term, such as gcdfo:BroodYear
  change       "removed", or the old and new kind, such as "class to concept"
  release      the first release with the change; for a change that no release
               has yet, the version of the release that will carry it
  replacement  for a removed term, the term to use now: a gcdfo: term, the full
               http(s) IRI of a term outside gcdfo, or "none"; for a term that
               moved to a module and for a change of kind, the term itself,
               because its IRI stays

A row that is malformed, or that matches no change, is an error. When a removed
term comes back, for example as a deprecated term, delete its row: the term then
carries its own record.

A gcdfo: or smn: term that takes the place of another must be declared, in this
ontology or in the smn file that the build uses, and must not be deprecated
itself. That holds for the replacement in a row, for every dcterms:isReplacedBy
of a gcdfo: term, and for every rdfs:seeAlso of a deprecated one. The check has
no file for other vocabularies, such as SOSA, so it cannot judge their terms.

The check also prints the number and the names of the terms whose definition
differs from the last release. It does not fail on them, because only a person can
say if a new text is a correction or a new meaning, which needs a new address
(docs/CONVENTIONS.md, section 6.7.3).

Before it reads the ontology, the check runs against a built-in fixture in which
terms vanish from the main file and from a module, a term moves to a module, a
term changes kind, replacements do not exist, several rows are wrong and
definitions change, and it must report exactly those.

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

from rdflib import Graph, Literal, URIRef
from rdflib.namespace import DCTERMS, OWL, RDF, RDFS, SKOS

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "ontology" / "dfo-salmon.ttl"
MODULES = ROOT / "ontology" / "modules"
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
DEFINITIONS = (URIRef("http://purl.obolibrary.org/obo/IAO_0000115"), SKOS.definition)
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


def find_all_changes(
    main_files: dict[str, Terms], everything: dict[str, Terms], main_now: Terms, all_now: Terms
) -> Changes:
    """Every change in the main file alone, and in the main file together with its modules."""
    return find_changes(everything, all_now) | find_changes(main_files, main_now)


def dead_end(target: URIRef, build: Graph, smn: Graph) -> str | None:
    """Say why nobody can use target; None if somebody can, or if no file here can tell."""
    # smn owns its terms, so only the smn file can say that one exists.
    owner = build if target.startswith(GCDFO) else smn if target.startswith(SMN) else None
    if owner is None:
        return None
    if (target, RDF.type, None) not in owner:
        return "which is not declared"
    if is_deprecated(target, owner):
        return "which is deprecated"
    return None


def is_deprecated(term: URIRef, graph: Graph) -> bool:
    return any(value.toPython() is True for value in graph.objects(term, OWL.deprecated))


def check_rows(
    lines: list[str], changes: Changes, releases: dict[str, Terms], build: Graph, smn: Graph,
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
        elif replacement == "none":
            continue
        elif not re.match(r"gcdfo:|https?://[^\s/]", replacement) or replacement.startswith(GCDFO):
            problems.append(f"{where}: {name} needs a replacement: a gcdfo: term, the full IRI of "
                            f"a term outside gcdfo, or none, not {replacement!r}")
        elif reason := dead_end(URIRef(re.sub("^gcdfo:", GCDFO, replacement)), build, smn):
            problems.append(f"{where}: {name} names {replacement} as its replacement, {reason}")
    return recorded, problems


def check_links(build: Graph, smn: Graph) -> list[str]:
    """Return a problem for each link from a gcdfo: term to a replacement that nobody can use."""
    problems = []
    for link, words in ((DCTERMS.isReplacedBy, "is replaced by"), (RDFS.seeAlso, "sends readers to")):
        for term, target in sorted(build.subject_objects(link)):
            if not str(term).startswith(GCDFO) or not isinstance(target, URIRef):
                continue
            # On a term in use, rdfs:seeAlso is only a pointer and replaces nothing.
            if link == RDFS.seeAlso and not is_deprecated(term, build):
                continue
            if reason := dead_end(target, build, smn):
                problems.append(f"{curie(term)} {words} {curie(target)}, {reason}")
    return problems


def changed_definitions(release: Graph, now: Graph) -> tuple[list[str], int]:
    """The gcdfo: terms whose definition, with its language, is not that of the release, and how many were compared."""
    texts: list[dict[URIRef, set[Literal]]] = [{}, {}]
    for graph, found in zip((release, now), texts):
        for predicate in DEFINITIONS:
            for term, text in graph.subject_objects(predicate):
                if str(term).startswith(GCDFO):
                    found.setdefault(term, set()).add(text)
    before, after = texts
    # A term that is gone is a removal, which the rest of this check reports.
    compared = [term for term in before if (term, RDF.type, None) in now]
    return sorted(curie(term) for term in compared if before[term] != after.get(term)), len(compared)


PREFIXES = """
@prefix gcdfo: <https://w3id.org/gcdfo/salmon#> .
@prefix iao: <http://purl.obolibrary.org/obo/IAO_> .
@prefix smn: <https://w3id.org/smn/> .
@prefix dcterms: <http://purl.org/dc/terms/> .
@prefix owl: <http://www.w3.org/2002/07/owl#> .
@prefix rdfs: <http://www.w3.org/2000/01/rdf-schema#> .
@prefix skos: <http://www.w3.org/2004/02/skos/core#> .
"""
# In release order 0.0.2, 0.0.999, 0.0.10. gcdfo:Returned is missing from the
# middle one only, and gcdfo:Settled had two kinds and kept one of them.
FIXTURE_RELEASES = {
    "0.0.10": """
        gcdfo:Kept a owl:Class . gcdfo:Retired a owl:Class . gcdfo:Vanished a owl:Class .
        gcdfo:Retyped a owl:Class . gcdfo:RecordedRetype a skos:Concept .
        gcdfo:Returned a owl:Class . gcdfo:Settled a owl:Class , skos:Concept .
        gcdfo:Moved a skos:Concept .
        <https://w3id.org/gcdfo/salmon> a owl:Ontology .""",
    "0.0.2": """
        gcdfo:Kept a owl:Class . gcdfo:Vanished a owl:Class . gcdfo:RecordedRetype a owl:Class .
        gcdfo:RecordedRemoval a owl:ObjectProperty . gcdfo:Returned a owl:Class .""",
    "0.0.999": """
        gcdfo:Kept a owl:Class . gcdfo:Vanished a owl:Class . gcdfo:RecordedRetype a owl:Class .""",
}
# The modules of a release and of the source. Older releases have none.
FIXTURE_RELEASE_MODULES = {
    "0.0.10": """
        gcdfo:KeptInModule a skos:Concept . gcdfo:VanishedFromModule a skos:Concept .""",
}
FIXTURE_CURRENT_MODULES = "gcdfo:KeptInModule a skos:Concept . gcdfo:Moved a skos:Concept ."
FIXTURE_CURRENT = """
    gcdfo:Kept a owl:Class . gcdfo:Retyped a skos:Concept . gcdfo:RecordedRetype a skos:Concept .
    gcdfo:New a skos:Concept . gcdfo:Returned a owl:Class . gcdfo:Settled a skos:Concept .
    gcdfo:Retired a owl:Class ; owl:deprecated true ; dcterms:isReplacedBy smn:Real .
    gcdfo:BadOne dcterms:isReplacedBy smn:Invented . gcdfo:BadTwo dcterms:isReplacedBy smn:Old .
    gcdfo:BadThree dcterms:isReplacedBy gcdfo:Missing . gcdfo:BadFour dcterms:isReplacedBy gcdfo:Retired .
    gcdfo:Outside dcterms:isReplacedBy skos:Concept .
    gcdfo:BadFive owl:deprecated true ; rdfs:seeAlso smn:Invented , skos:Concept .
    gcdfo:InUse rdfs:seeAlso smn:Old .
    smn:Invented a owl:Class ."""
FIXTURE_SMN = "smn:Real a owl:Class . smn:Old a owl:Class ; owl:deprecated true ."
FIXTURE_BAD_LINKS = [
    "gcdfo:BadFour is replaced by gcdfo:Retired, which is deprecated",
    "gcdfo:BadOne is replaced by smn:Invented, which is not declared",
    "gcdfo:BadThree is replaced by gcdfo:Missing, which is not declared",
    "gcdfo:BadTwo is replaced by smn:Old, which is deprecated",
    "gcdfo:BadFive sends readers to smn:Invented, which is not declared",
]
# The definitions of the last release and of now: one is the same, one moved to the
# other property, two changed, one is gone from a term that stays, one is now in another
# language, one lost its language, and one term is gone.
FIXTURE_DEFINITIONS = ("""
    gcdfo:Same skos:definition "A river."@en . gcdfo:OtherProperty skos:definition "A lake."@en .
    gcdfo:ChangedClass iao:0000115 "A group of units."@en . gcdfo:ChangedConcept skos:definition "A risk."@en .
    gcdfo:Undefined skos:definition "A count."@en . gcdfo:Vanished skos:definition "A boat."@en .
    gcdfo:French skos:definition "A site."@en . gcdfo:NoLanguage skos:definition "A crew."@en .""", """
    gcdfo:Same a skos:Concept ; skos:definition "A river."@en .
    gcdfo:OtherProperty a owl:Class ; iao:0000115 "A lake."@en .
    gcdfo:ChangedClass a owl:Class ; iao:0000115 "A fishing vessel."@en .
    gcdfo:ChangedConcept a skos:Concept ; skos:definition "A probability."@en .
    gcdfo:French a skos:Concept ; skos:definition "A site."@fr .
    gcdfo:NoLanguage a skos:Concept ; skos:definition "A crew." .
    gcdfo:Undefined a skos:Concept . gcdfo:New a skos:Concept ; skos:definition "A net."@en .""")
FIXTURE_CHANGED_DEFINITIONS = (
    ["gcdfo:ChangedClass", "gcdfo:ChangedConcept", "gcdfo:French", "gcdfo:NoLanguage", "gcdfo:Undefined"], 7)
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
    "gcdfo:Vanished,removed,0.0.11,gcdfo:Vanished": "not declared",
    "gcdfo:Vanished,removed,0.0.11,gcdfo:Retired": "is deprecated",
    "gcdfo:Vanished,removed,0.0.11,https://w3id.org/smn/Invented": "not declared",
    "gcdfo:Vanished,removed,0.0.11,https://w3id.org/smn/Old": "is deprecated",
    "gcdfo:KeptInModule,removed,0.0.11,none": "stale row",
    "gcdfo:Vanished,removed,0.0.11,": "needs a replacement",
    "gcdfo:Vanished,removed,0.0.11,smn:Real": "needs a replacement",
    "gcdfo:Vanished,removed,0.0.11,https://w3id.org/gcdfo/salmon#Kept": "needs a replacement",
    "gcdfo:Retyped,removed,0.0.11,gcdfo:Retyped": "what happened is",
    "gcdfo:Retyped,class to concept,0.0.11,gcdfo:Kept": "kept its IRI",
    "gcdfo:RecordedRemoval,removed,0.0.999,none": "already has a row",
    "Vanished,removed,0.0.11,none": "not a gcdfo: term",
    "gcdfo:Vanished,removed,0.0.11": "exactly four fields",
}
FIXTURE_GOOD_REPLACEMENTS = ("gcdfo:New", "https://w3id.org/smn/Real", "https://example.org/other", "none")


def self_test() -> list[str]:
    """Run the check on the fixture and return what it got wrong, which is nothing when it works."""
    def graph(turtle: str) -> Graph:
        return Graph().parse(data=PREFIXES + turtle, format="turtle")

    releases = {version: published_terms(graph(turtle)) for version, turtle in FIXTURE_RELEASES.items()}
    everything = {version: published_terms(graph(turtle + FIXTURE_RELEASE_MODULES.get(version, "")))
                  for version, turtle in FIXTURE_RELEASES.items()}
    build = graph(FIXTURE_CURRENT + FIXTURE_CURRENT_MODULES)
    smn = graph(FIXTURE_SMN)
    changes = find_all_changes(releases, everything, published_terms(graph(FIXTURE_CURRENT)), published_terms(build))
    rows = FIXTURE_ROWS.splitlines()
    errors = []

    recorded, problems = check_rows(rows, changes, releases, build, smn, "0.0.11")
    unrecorded = {(curie(term), version) for term, version in changes.keys() - recorded}
    expected_changes = {(f"gcdfo:{name}", NEXT) for name in ("Vanished", "Retyped", "Moved", "VanishedFromModule")}
    if unrecorded != expected_changes:
        errors.append(f"reported {sorted(unrecorded)} as changed with no row, expected {sorted(expected_changes)}")
    if problems:
        errors.append(f"reported correct rows: {problems}")

    for bad_row, expected in FIXTURE_BAD_ROWS.items():
        _, problems = check_rows([*rows, bad_row], changes, releases, build, smn, "0.0.11")
        if len(problems) != 1 or expected not in problems[0]:
            errors.append(f"the row {bad_row!r} gave {problems}, expected one problem with {expected!r}")

    for replacement in FIXTURE_GOOD_REPLACEMENTS:
        for coming in (None, "0.0.11"):
            good = [*rows, f"gcdfo:Vanished,removed,0.0.11,{replacement}",
                    "gcdfo:Retyped,class to concept,0.0.11,gcdfo:Retyped",
                    "gcdfo:Moved,removed,0.0.11,gcdfo:Moved",
                    "gcdfo:VanishedFromModule,removed,0.0.11,none"]
            recorded, problems = check_rows(good, changes, releases, build, smn, coming)
            if recorded != changes.keys() or problems:
                errors.append(f"with the replacement {replacement}, still reported problems after "
                              f"every change had a correct row: {problems}")

    problems = check_links(build, smn)
    if problems != FIXTURE_BAD_LINKS:
        errors.append(f"reported {problems} for the links, expected {FIXTURE_BAD_LINKS}")

    definitions = changed_definitions(*map(graph, FIXTURE_DEFINITIONS))
    if definitions != FIXTURE_CHANGED_DEFINITIONS:
        errors.append(f"reported {definitions} for the definitions, expected {FIXTURE_CHANGED_DEFINITIONS}")
    return errors


def smn_file(catalog: Path) -> Path:
    """The smn file that the ROBOT catalog gives to the build."""
    for entry in ElementTree.parse(catalog).iter("{urn:oasis:names:tc:entity:xmlns:xml:catalog}uri"):
        if entry.get("name") == SMN_ONTOLOGY:
            return Path(unquote(urlparse(entry.get("uri")).path))
    raise SystemExit(f"{catalog} has no entry for {SMN_ONTOLOGY}. Run 'make prepare-import-catalog'.")


def read(*files: Path) -> Graph:
    graph = Graph()
    for path in files:
        graph.parse(path, format="turtle")
    return graph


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
    everything: dict[str, Terms] = {}
    for folder in sorted(path for path in RELEASES.glob("*") if path.is_dir()):
        path = folder / "gcdfo.ttl"
        if not VERSION.fullmatch(folder.name) or not path.exists():
            print(f"{folder.relative_to(ROOT).as_posix()}/ is not a release: it needs a name "
                  "such as 0.0.9 and a gcdfo.ttl file.")
            return 1
        releases[folder.name] = published_terms(read(path))
        everything[folder.name] = published_terms(read(path, *sorted((folder / "modules").glob("*.ttl"))))
    main_file = read(SOURCE)
    main_now = published_terms(main_file)
    build = read(SOURCE, *sorted(MODULES.glob("*.ttl")))
    current = published_terms(build)
    smn = read(smn_file(args.catalog))
    # A development version such as 0.0.10-dev names the release 0.0.10.
    version = VERSION.match(str(main_file.value(ONTOLOGY, OWL.versionInfo)))
    coming = version.group() if version and version.group() not in releases else None

    published = {term for terms in everything.values() for term in terms}
    if not published or not main_now:
        print(f"Found {len(published)} terms in {len(releases)} releases and {len(main_now)} in "
              "the ontology. The check is not reading what it thinks it is, so it cannot pass.")
        return 1

    last = max(releases, key=version_key)
    redefined, compared = changed_definitions(
        read(RELEASES / last / "gcdfo.ttl", *sorted((RELEASES / last / "modules").glob("*.ttl"))), build)
    if not compared:
        print(f"Found no definition in release {last} to compare, so the check cannot pass.")
        return 1
    print(f"Definitions: compared {compared} with release {last}; {len(redefined)} differ"
          + (f": {', '.join(redefined)}. A person decides for each one: a correction keeps the address and is in "
             "CHANGELOG.md; a new meaning needs a new address (docs/CONVENTIONS.md, section 6.7.3)." if redefined else "."))

    changes = find_all_changes(releases, everything, main_now, current)
    recorded_path = RECORDED.relative_to(ROOT).as_posix()
    lines = RECORDED.read_text(encoding="utf-8").splitlines() if RECORDED.exists() else []
    recorded, problems = check_rows(lines, changes, releases, build, smn, coming)
    unrecorded = sorted(changes.keys() - recorded, key=lambda key: (str(key[0]), key[1]))
    links = check_links(build, smn)

    if unrecorded or problems or links:
        print("❌ Released term check failed.")
        if unrecorded:
            print(f"\nPublished terms that are gone or changed kind, with no row in {recorded_path}: "
                  f"{len(unrecorded)}")
            print("Outside data may use them. Restore the term (to retire it, mark it "
                  "owl:deprecated true), or add a row that records the change.")
            for term, version in unrecorded:
                happened, seen = changes[term, version]
                now = "the source" if version == NEXT else f"release {version}"
                moved = " (it moved to a module)" if happened == "removed" and term in current else ""
                print(f"  {curie(term)}: {happened} in {now}{moved}, last published before that in release {seen}")
        if problems:
            print(f"\nWrong rows in {recorded_path}: {len(problems)}")
            for problem in problems:
                print(f"  {problem}")
        if links:
            print(f"\nLinks to a replacement that lead nowhere: {len(links)}")
            for problem in links:
                print(f"  {problem}")
        return 1

    gone = sum(happened == "removed" for happened, _ in changes.values())
    retired = sum(is_deprecated(term, build) for term in current)
    print(f"✅ Released terms: {len(published)} terms published in {len(releases)} releases, compared with "
          f"{len(current)} now ({retired} of them deprecated); {gone} removed and {len(changes) - gone} "
          f"changed kind, all recorded in {recorded_path}.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
