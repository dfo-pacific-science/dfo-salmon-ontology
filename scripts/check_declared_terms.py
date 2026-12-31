#!/usr/bin/env python3
"""Refuse a salmon term that nobody declares, in the ontology, shapes, example data and queries.

Usage: check_declared_terms.py [FILE ...]
  FILE          Turtle (.ttl) or SPARQL (.rq) files to read; the default is every
                file in DEFAULT_GLOBS
  ONTOLOGY_FILE default ontology/dfo-salmon.ttl
  ROBOT_CATALOG default release/tmp/robot-catalog.xml, which `make
                prepare-import-catalog` writes; it says where the pinned smn is

A query, a target class or an example record that names a term nobody declares is
not an error to any engine. It matches nothing, and the gate around it passes.
Until December 2026 all three example questions, both shape targets and every
example record had that fault. In the ontology itself, an invented parent, match or
broader concept went out with the published files.

Each term is looked up where it belongs: a gcdfo: term in ontology/dfo-salmon.ttl,
an smn: term in the pinned smn file. This ontology restates some smn terms, so an
smn: term is never accepted because it appears here. A retired term is refused,
and so is a salmon address under a wrong namespace. A term of a standard
vocabulary is refused if rdflib's closed copy of that vocabulary does not have it.
Other names (Darwin Core, units, taxa, URNs, example records) are counted and not
judged. So is the address of a namespace or of an ontology version, but only where one
belongs: in a prefix line, in a text of a query, and as the value of the four
properties in ADDRESS_LINKS. There, one that looks like a salmon vocabulary must be the
real one, and as the value of any other property it is refused. The address of an ontology
has no "#" or "/" at the end, so it is not the address of its terms. Of the four, only
owl:imports may have it, and a text of a query may not. The prefixes gcdfo: and smn:
must stand for their real addresses.

Two rules are different for the ontology and its modules. They may name a term that
only a module declares, because core points readers to the lists in the modules. And
the ontology may name its own retired terms, because it keeps them (docs/CONVENTIONS.md,
section 6.7.3). In a module only a term that the module itself retires may do that,
because it keeps its statements; a term in use may not. No file may retire a term that
the ontology or another module has in use, and the ontology may not name a term that only
a module retires.

Terms that stay undeclared for a stated reason are in
scripts/config/undeclared-terms.known.tsv, each with the files that may name it. In
any other file the same term is refused, so an old name that a query exists to
refuse cannot come back in the shapes. The result must equal that list: an
exception that is no longer needed fails too.

The check reads its known-bad files first, so a green result means that it can
still fail.
"""

import csv
import os
import re
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

from rdflib import OWL, RDF, Graph, Literal, URIRef
from rdflib.namespace import DCTERMS, FOAF, PROV, RDFS, SH, SKOS, SOSA, VANN, XSD

ROOT = Path(__file__).resolve().parents[1]
GCDFO = "https://w3id.org/gcdfo/salmon#"
SMN = "https://w3id.org/smn/"
NAMESPACES = {"gcdfo": GCDFO, "smn": SMN}
KNOWN = ROOT / "scripts/config/undeclared-terms.known.tsv"
KNOWN_BAD = ROOT / "tests/fixtures/declared-terms"
# The first four are read as the shapes are, the next as the ontology is, and the last as a module.
KNOWN_BAD_FILES = ["undeclared.rq", "ontology-address.rq", "undeclared.ttl", "wrong-prefix.ttl", "undeclared-in-ontology.ttl", "retired-in-module.ttl"]
KNOWN_BAD_MODULE = KNOWN_BAD / "retired-in-module.ttl"
ONTOLOGY = "ontology/dfo-salmon.ttl"
MODULES = "ontology/modules/*.ttl"
DEFAULT_GLOBS = [
    ONTOLOGY,
    MODULES,
    "ontology/shapes/*.ttl",
    "ontology/examples/*.ttl",
    "ontology/sparql/**/*.rq",
    "scripts/sparql/*.rq",
    # The first is broken on purpose, but only in the ways that its comments name.
    "tests/fixtures/shacl/invalid-survey-data.ttl",
    "tests/fixtures/shacl/correct-surveys.ttl",
]
STANDARD = [DCTERMS, FOAF, OWL, PROV, RDF, RDFS, SH, SKOS, SOSA, XSD]
# Any address that looks like a salmon vocabulary, right or wrong. With no "/" or "#" at the
# end of a prefix, the name of a term comes directly after it.
SALMON_LIKE = re.compile(r"https?://(www\.)?w3id\.org/(gcdfo|smn|salmon|dfo)", re.I)
# The address of a namespace, of a version of this ontology, and of the two ontologies.
ADDRESS = re.compile(r".*[#/]")
VERSION = re.compile(r"https://w3id\.org/gcdfo/salmon/[0-9]+\.[0-9]+\.[0-9]+")
ONTOLOGIES = {GCDFO.rstrip("#"), SMN.rstrip("/")}
# The properties that ask for an address, and what one that looks like ours must be there. An
# import may name smn with or without its "/", as the catalog does.
IMPORT = re.compile(rf"https://w3id\.org/(gcdfo/salmon|smn/?)|{VERSION.pattern}")
NAMESPACE = re.compile(r"https://w3id\.org/(gcdfo/salmon#|smn/)")
ADDRESS_LINKS = {
    OWL.imports: ("the gcdfo or smn ontology", IMPORT),
    OWL.priorVersion: ("a version", VERSION),
    OWL.versionIRI: ("a version", VERSION),
    VANN.preferredNamespaceUri: ("a namespace", NAMESPACE),
}

# SPARQL tokens. The order matters: an IRI or a string can hold a '#'. A prefix line is one
# token, and it is the same in Turtle.
TOKEN = re.compile(
    r"(?P<line>(?<![\w:?$-])@?(?i:prefix)(?:\s|#[^\n]*\n)+(?P<name>[A-Za-z][\w-]*)?:(?:\s|#[^\n]*\n)*<(?P<address>[^>]*)>)"
    r'|(?P<iri><[^<>"{}|^`\\\x00-\x20]*>)'
    r"|(?P<string>\"\"\"(?:\\.|[^\\])*?\"\"\"|'''(?:\\.|[^\\])*?'''|\"(?:[^\"\\\n]|\\.)*\"|'(?:[^'\\\n]|\\.)*')"
    r"|(?P<comment>#[^\n]*)"
    r"|(?P<pname>(?<![\w:?$@])(?P<prefix>[A-Za-z][\w-]*)?:(?P<local>\w(?:[\w.-]*[\w-])?)?)"
)


def smn_file(catalog):
    for uri in ET.parse(catalog).getroot().iter():
        if uri.get("name") == "https://w3id.org/smn":
            return uri.get("uri")
    raise SystemExit(f"❌ {catalog} does not say where smn is; run 'make prepare-import-catalog'.")


def declared(graph):
    """Every typed name in the graph, and the retired ones among them."""
    names = {str(s) for s in graph.subjects(RDF.type) if isinstance(s, URIRef)}
    retired = {str(s) for s, o in graph.subject_objects(OWL.deprecated) if o.toPython() is True}
    return names, retired


def is_address(iri):
    """Is this the address of a namespace or of a version, and a real one if it looks like ours?"""
    if SALMON_LIKE.match(iri):
        return iri in (GCDFO, SMN) or bool(VERSION.fullmatch(iri))
    return bool(ADDRESS.fullmatch(iri))


def names_in_turtle(path):
    """The names in the file, the addresses in a place that asks for one, the wrong ones there
    with what is wrong, the names that are only in statements about a term that the file itself
    retires, and those terms."""
    graph = Graph().parse(path, format="turtle")
    # A shapes file declares its own shapes and its own document.
    own = {s for kind in (SH.NodeShape, SH.PropertyShape, OWL.Ontology) for s in graph.subjects(RDF.type, kind)}
    retired = declared(graph)[1]
    names, addresses, wrong, kept = set(), set(), set(), set()
    for subject, link, value in graph:
        found = kept if str(subject) in retired else names
        found.update(str(node) for node in (subject, link) if isinstance(node, URIRef) and node not in own)
        if isinstance(value, Literal) and value.datatype:
            found.add(str(value.datatype))
        if link in ADDRESS_LINKS and isinstance(value, (URIRef, Literal)):
            kind, right = ADDRESS_LINKS[link]
            if SALMON_LIKE.match(value) and not right.fullmatch(value):
                wrong.add((str(value), f"not the address of {kind}"))
            else:
                (addresses if right.fullmatch(value) or is_address(value) else found).add(str(value))
        elif isinstance(value, URIRef) and value not in own:
            found.add(str(value))
    return names | kept, addresses, wrong, kept - names, retired


def names_in_sparql(path):
    """The names in the file, the addresses in its prefix lines and strings, and the wrong ones in
    its strings. A query retires nothing."""
    prefixes, names, addresses, wrong = {}, set(), set(), set()
    for token in TOKEN.finditer(path.read_text(encoding="utf-8")):
        if token["line"]:
            prefixes[token["name"] or ""] = token["address"]
            addresses.add(token["address"])
        elif token["iri"]:
            names.add(token["iri"][1:-1])
        elif token["string"]:
            for iri in re.findall(r"https?://[^\s\"'\\]+", token["string"]):
                if iri in ONTOLOGIES:
                    wrong.add((iri, "not the address of a namespace"))
                else:
                    (addresses if is_address(iri) else names).add(iri)
        elif token["local"] is not None:
            prefix = token["prefix"] or ""
            names.add(prefixes[prefix] + token["local"] if prefix in prefixes else token["pname"])
    return names, addresses, wrong, set(), set()


def problem(name, vocabularies, may_be_retired):
    """Say what is wrong with one name; None if nothing is, '' if it is not judged."""
    if name.startswith("urn:"):
        return ""
    for start, (names, retired, where) in vocabularies.items():
        if name.startswith(start) or name == start.rstrip("#/"):
            if name not in names:
                return f"not declared in {where}"
            return f"retired in {where}" if name in retired and not may_be_retired else None
    if SALMON_LIKE.match(name):
        return "not in the gcdfo or smn namespace"
    if "://" not in name:
        return "its prefix is not declared in the file"
    for vocabulary in STANDARD:
        if name.startswith(str(vocabulary)) and name != str(vocabulary):
            return None if URIRef(name) in vocabulary else f"not a term of {vocabulary}"
    return ""


def check(paths, vocabularies_for, in_use_elsewhere):
    """Map each faulty name to its problem and files, and count what was judged."""
    faults, judged, skipped = {}, set(), set()
    for path in paths:
        vocabularies = vocabularies_for(path)
        names, addresses, wrong, kept, retired = names_in_turtle(path) if path.suffix == ".ttl" else names_in_sparql(path)
        if not names:
            raise SystemExit(f"❌ {path}: no names found, so the check cannot judge it.")
        skipped |= addresses
        not_its_own = retired & in_use_elsewhere(path)
        prefixes = [(token["name"], token["address"]) for token in TOKEN.finditer(path.read_text(encoding="utf-8")) if token["name"] in NAMESPACES]
        verdicts = [*wrong, *((address, f"the prefix {prefix} stands for {NAMESPACES[prefix]}") for prefix, address in prefixes if address != NAMESPACES[prefix])]
        for name in names:
            verdicts.append((name, "retired here, but in use in another file" if name in not_its_own else problem(name, vocabularies, name in kept)))
        for name, fault in verdicts:
            if fault == "":
                skipped.add(name)
                continue
            judged.add(name)
            if fault:
                faults.setdefault((name, fault), []).append(path.relative_to(ROOT).as_posix() if path.is_relative_to(ROOT) else str(path))
    if not judged:
        raise SystemExit(f"❌ Declared terms: read {len(paths)} files and judged 0 terms, so the check proves nothing.")
    return faults, judged, skipped


def exceptions():
    """Map each (term, file) that the list of exceptions allows to its status."""
    allowed = {}
    with KNOWN.open(encoding="utf-8", newline="") as handle:
        for row in csv.DictReader(handle, delimiter="\t"):
            prefix, local = row["term"].split(":", 1)
            for file in row["files"].split():
                allowed[NAMESPACES[prefix] + local, file] = row["status"]
    return allowed


def refused(faults, allowed):
    """Keep the faults, and the files of each, that no exception covers."""
    left = {(name, fault): [f for f in files if (name, f) not in allowed] for (name, fault), files in faults.items()}
    return {key: files for key, files in left.items() if files}


def rules(core, core_retired, smn, ontology, modules):
    """Say what each file may name, and which terms the other files have in use."""
    everything = core.union(*(names for names, _ in modules.values()))
    retired = core_retired.union(*(names for _, names in modules.values()))
    in_ontology = {GCDFO: (everything, retired - core_retired, "gcdfo"), SMN: smn}
    in_module = {GCDFO: (everything, retired, "gcdfo"), SMN: smn}
    elsewhere = {GCDFO: (core, core_retired, "gcdfo"), SMN: smn}

    def vocabularies_for(path):
        if path in (ontology, KNOWN_BAD / "undeclared-in-ontology.ttl"):
            return in_ontology
        return in_module if path in modules else elsewhere

    def in_use_elsewhere(path):
        files = {ontology: (core, core_retired), **modules}
        return (smn[0] - smn[1]).union(*(names - gone for file, (names, gone) in files.items() if file != path))

    return vocabularies_for, in_use_elsewhere


def known_bad_is_refused(vocabularies_for, in_use_elsewhere, allowed):
    """Each known-bad file lists, in its `# expect:` lines, exactly what must be refused."""
    for path in (KNOWN_BAD / name for name in KNOWN_BAD_FILES):
        if not path.is_file():
            return f"{path} is missing"
        expected = set(re.findall(r"^# expect: (\S+) \| (.+)$", path.read_text(encoding="utf-8"), re.M))
        found = set(refused(check([path], vocabularies_for, in_use_elsewhere)[0], allowed))
        if not expected or found != expected:
            return f"{path}: expected {expected}, found {found}"
    return None


def main(arguments):
    catalog = ROOT / os.environ.get("ROBOT_CATALOG", "release/tmp/robot-catalog.xml")
    ontology = ROOT / os.environ.get("ONTOLOGY_FILE", ONTOLOGY)
    if not catalog.is_file():
        print(f"❌ {catalog} not found; run 'make prepare-import-catalog'.", file=sys.stderr)
        return 1
    core, core_retired = declared(Graph().parse(ontology, format="turtle"))
    smn = (*declared(Graph().parse(smn_file(catalog), format="turtle")), "the pinned smn")
    modules = {path: declared(Graph().parse(path, format="turtle")) for path in ROOT.glob(MODULES)}
    vocabularies_for, in_use_elsewhere = rules(core, core_retired, smn, ontology, modules)
    allowed = exceptions()

    # For the known-bad files, one of them is a module too. What the real modules retire does not
    # count there: a fault in a real module must not look like a fault in a known-bad file.
    with_bad_module = {path: (names, set()) for path, (names, _) in modules.items()}
    with_bad_module[KNOWN_BAD_MODULE] = declared(Graph().parse(KNOWN_BAD_MODULE, format="turtle"))
    broken = known_bad_is_refused(*rules(core, core_retired, smn, ontology, with_bad_module), allowed)
    if broken:
        print(f"❌ Declared terms: the check does not report a known-bad file correctly, so its result cannot be trusted. {broken}", file=sys.stderr)
        return 1

    paths = [Path(a).resolve() for a in arguments]
    if not paths:
        for pattern in DEFAULT_GLOBS:
            matches = sorted(ROOT.glob(pattern))
            if not matches:
                print(f"❌ Declared terms: {pattern} matches no file.", file=sys.stderr)
                return 1
            paths += matches
    faults, judged, skipped = check(paths, vocabularies_for, in_use_elsewhere)

    new = refused(faults, allowed)
    found = {(name, file) for (name, _), files in faults.items() for file in files}
    # An exception is out of date only against the full set of files.
    stale = [] if arguments else sorted(set(allowed) - found)
    for (name, fault), files in sorted(new.items()):
        print(f"❌ {name}: {fault} (in {', '.join(files)})")
    for name, file in stale:
        print(f"❌ {name}: is now declared, or {file} does not name it. Take that file out of its line in {KNOWN.relative_to(ROOT)}, or delete the line.")
    if new or stale:
        print(f"❌ Declared terms: {len(new)} new fault(s), {len(stale)} exception(s) out of date in {KNOWN.relative_to(ROOT)}.")
        return 1

    waiting = len({name for name, file in found if allowed[name, file] == "awaiting-decision"})
    print(
        f"✅ Declared terms: read {len(paths)} files and judged {len(judged)} terms; no new undeclared or retired term. "
        f"{waiting} still wait for a decision, {len({name for name, _ in found}) - waiting} are named so that a query can refuse them, "
        f"{len(skipped)} other names were not judged."
    )
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
