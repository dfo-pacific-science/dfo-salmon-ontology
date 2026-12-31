#!/usr/bin/env python3
"""Checks for mappings/gcdfo-to-smn.sssom.tsv (CI-fatal).

Usage: verify_mappings.py --smn SMN_TTL --smn-pin COMMIT
`make verify-mappings` gives it the smn file of the commit in SMN_PIN.

Deep validation is run out-of-band with sssom-py
(`uv run --prerelease=allow --with "sssom==0.4.21" -- sssom validate -V
JsonSchema mappings/gcdfo-to-smn.sssom.tsv`) and with metasalmon's
`read_sssom_mapping_set()`, both of which accepted this file when it was
authored. This CI check keeps the byte and structure contract from decaying:

- UTF-8, no BOM, LF-only line endings, trailing newline
- required metadata fields present (the superset metasalmon requires)
- fixed column set; every row fully populated
- one row for each pair of subject and object, so a pair has one match strength
- every CURIE prefix used is declared in the curie_map, and gcdfo, smn and skos stand
  for their real namespaces there
- at least one row
- predicates limited to the reviewed tier vocabulary

It also keeps the two sides true:

- object_source_version names the pinned smn commit
- every object is an smn: term that the smn release file of that commit declares.
  A term that is only in a module that this file leaves out, such as smn's
  exploratory alignment-research, is refused. A request to the address of a term
  proves nothing: it answers 200 for any name.
- every subject is a gcdfo: term that ontology/dfo-salmon.ttl declares. A retired
  term is declared there too, so it can keep its row.
- a row with another prefix than these two is refused, also if that prefix stands
  for the same namespace
- the row of a retired gcdfo: term agrees with the pointer of the term in the
  ontology: dcterms:isReplacedBy only when the meaning is the same, otherwise
  rdfs:seeAlso (docs/CONVENTIONS.md, section 6.7.3). If a retired term has a row,
  every smn: term that it points to has one. A retired term with no row is not
  compared, because many have none.

The check reads three known-bad mapping sets first, with a small ontology of their
own, so a green result means that it can still fail.
"""

import argparse
import csv
import io
from pathlib import Path

from rdflib import DCTERMS, OWL, RDF, RDFS, SKOS, Graph, URIRef

ROOT = Path(__file__).resolve().parents[1]
PATH = ROOT / "mappings" / "gcdfo-to-smn.sssom.tsv"
ONTOLOGY = ROOT / "ontology" / "dfo-salmon.ttl"
KNOWN_BAD = ROOT / "tests" / "fixtures" / "sssom"
GCDFO = "https://w3id.org/gcdfo/salmon#"
SMN = "https://w3id.org/smn/"
NAMESPACES = {"gcdfo": GCDFO, "smn": SMN, "skos": str(SKOS)}
REQUIRED_METADATA = [
    "curie_map:",
    "mapping_set_id:",
    "mapping_set_description:",
    "license:",
    "mapping_set_version:",
    "subject_source:",
    "subject_source_version:",
    "object_source:",
    "object_source_version:",
    "mapping_date:",
    "sssom_version:",
]
COLUMNS = [
    "subject_id",
    "subject_label",
    "predicate_id",
    "object_id",
    "object_label",
    "mapping_justification",
    "mapping_date",
    "comment",
]
ALLOWED_PREDICATES = {"skos:exactMatch", "skos:closeMatch", "skos:relatedMatch",
                      "skos:broadMatch", "skos:narrowMatch"}
REPLACED_BY = "dcterms:isReplacedBy"
SEE_ALSO = "rdfs:seeAlso"
NO_POINTER = f"neither {REPLACED_BY} nor {SEE_ALSO}"


def curies(nodes, prefix: str, namespace: str) -> set[str]:
    """CURIEs of the nodes that are a term of one namespace."""
    return {prefix + str(node)[len(namespace):] for node in nodes
            if isinstance(node, URIRef) and str(node).startswith(namespace)}


def read_gcdfo(ttl: Path) -> tuple[set[str], dict[str, set[tuple[str, str]]]]:
    """The gcdfo: terms that the file declares, and the pointers of each retired one to smn."""
    graph = Graph().parse(ttl, format="turtle")
    links = ((REPLACED_BY, DCTERMS.isReplacedBy), (SEE_ALSO, RDFS.seeAlso))
    retired = {}
    for node, value in graph.subject_objects(OWL.deprecated):
        if value.toPython() is True and str(node).startswith(GCDFO):
            retired["gcdfo:" + str(node)[len(GCDFO):]] = {
                (name, target) for name, link in links
                for target in curies(graph.objects(node, link), "smn:", SMN)}
    return curies(graph.subjects(RDF.type), "gcdfo:", GCDFO), retired


def check(path: Path, gcdfo_terms: set[str], retired: dict[str, set[tuple[str, str]]],
          smn_terms: set[str], smn_pin: str) -> tuple[list[str], int, int]:
    """The faults in one mapping set, its number of unique rows, and the number of rows
    that it compared with the pointers of a retired term."""
    failures = []
    raw = path.read_bytes()
    if raw.startswith(b"\xef\xbb\xbf"):
        failures.append("file starts with a UTF-8 BOM")
    if b"\r" in raw:
        failures.append("file contains CR characters (must be LF-only)")
    if not raw.endswith(b"\n"):
        failures.append("file lacks a trailing newline")

    text = raw.decode("utf-8")
    meta = [l for l in text.splitlines() if l.startswith("# ")]
    joined = "\n".join(meta)
    for field in REQUIRED_METADATA:
        if field not in joined:
            failures.append(f"metadata missing required field: {field}")
    object_version = next((l for l in meta if l.startswith("# object_source_version:")), "")
    if smn_pin not in object_version:
        failures.append(f"object_source_version does not name the pinned smn commit {smn_pin}")

    prefixes: dict[str, str] = {}
    in_map = False
    for line in meta:
        if line.startswith("# curie_map:"):
            in_map = True
            continue
        if in_map:
            stripped = line[2:]
            if stripped.startswith("  ") and ":" in stripped:
                prefix, address = stripped.split(":", 1)
                prefixes[prefix.strip()] = address.strip().strip('"')
            else:
                in_map = False
    for prefix, namespace in NAMESPACES.items():
        if prefixes.get(prefix) != namespace:
            failures.append(f"curie_map: {prefix} is {prefixes.get(prefix)} and must be {namespace}")

    table = [l for l in text.splitlines() if not l.startswith("#")]
    reader = csv.reader(io.StringIO("\n".join(table)), delimiter="\t")
    header = next(reader)
    if header != COLUMNS:
        failures.append(f"column set mismatch: {header}")

    seen: dict[tuple[str, str], tuple[int, str]] = {}
    compared = 0
    for i, row in enumerate(reader, start=2):
        if len(row) != len(COLUMNS):
            failures.append(f"row {i}: expected {len(COLUMNS)} fields, got {len(row)}")
            continue
        rec = dict(zip(COLUMNS, row))
        if not all(rec[c] for c in COLUMNS):
            failures.append(f"row {i}: empty field(s)")
        subject, predicate, target = rec["subject_id"], rec["predicate_id"], rec["object_id"]
        if (subject, target) in seen:
            first, other = seen[subject, target]
            failures.append(f"row {i}: the table says {subject} {predicate} {target}, but row {first} "
                            f"already says {other} for this pair")
        seen.setdefault((subject, target), (i, predicate))
        if rec["predicate_id"] not in ALLOWED_PREDICATES:
            failures.append(f"row {i}: predicate {rec['predicate_id']} outside the reviewed set")
        for value in (rec["subject_id"], rec["object_id"], rec["predicate_id"],
                      rec["mapping_justification"]):
            prefix = value.split(":", 1)[0]
            if prefix not in prefixes:
                failures.append(f"row {i}: prefix '{prefix}' not in curie_map ({value})")
        if subject not in gcdfo_terms:
            failures.append(f"row {i}: {subject} is not declared in ontology/dfo-salmon.ttl")
        if target not in smn_terms:
            failures.append(f"row {i}: {target} is not in the pinned smn release")
        if subject in retired and target in smn_terms:
            compared += 1
            said = {name for name, term in retired[subject] if term == target}
            needed = REPLACED_BY if predicate == "skos:exactMatch" else SEE_ALSO
            # A skos:relatedMatch may stand without a pointer. The only one, gcdfo:CatchYear to
            # the property smn:catchYear, is a second row beside the closeMatch to
            # smn:CatchYearBasis, which is the term to use now. The meaning is not the same, so
            # dcterms:isReplacedBy is refused here too.
            if said != {needed} and (said or predicate != "skos:relatedMatch"):
                failures.append(f"row {i}: the table says {subject} {predicate} {target}, but the ontology "
                                f"says {' and '.join(sorted(said)) or NO_POINTER}")
    for subject in sorted(retired.keys() & {subject for subject, _ in seen}):
        for name, target in sorted(retired[subject]):
            if (subject, target) not in seen:
                failures.append(f"{subject}: the ontology says {name} {target}, but the table has rows "
                                "for this term and none for this pair")
    if not seen:
        failures.append("the table has no rows")
    elif not compared:
        failures.append("no row of a retired term was compared with the ontology")
    return failures, len(seen), compared


def main() -> None:
    parser = argparse.ArgumentParser(description="Check the gcdfo to smn mapping set.")
    parser.add_argument("--smn", type=Path, required=True,
                        help="smn Turtle file of the pinned commit")
    parser.add_argument("--smn-pin", required=True, help="the pinned smn commit")
    args = parser.parse_args()
    smn_terms = curies(Graph().parse(args.smn, format="turtle").subjects(RDF.type), "smn:", SMN)

    no_commit = f"object_source_version does not name the pinned smn commit {args.smn_pin}"
    known_bad = {
        "undeclared-terms.sssom.tsv": [
            no_commit,
            "row 3: smn:InventedTermXyz123 is not in the pinned smn release",
            "row 4: gcdfo:NoSuchSubject is not declared in ontology/dfo-salmon.ttl",
            "row 5: dfo:InUse is not declared in ontology/dfo-salmon.ttl",
            "row 5: salmon:AgeDimension is not in the pinned smn release",
            "row 6: smn:AgeBasis is not declared in ontology/dfo-salmon.ttl",
            "row 6: gcdfo:InUse is not in the pinned smn release",
            "no row of a retired term was compared with the ontology",
        ],
        "no-rows.sssom.tsv": [
            no_commit,
            f"curie_map: gcdfo is https://w3id.org/gcdfo/salmonTypo# and must be {GCDFO}",
            "the table has no rows",
        ],
        "retired-terms.sssom.tsv": [
            no_commit,
            "row 6: the table says gcdfo:InUse skos:exactMatch smn:AgeBasis, but row 5 already says "
            "skos:closeMatch for this pair",
            "row 7: the table says gcdfo:PointsToClose skos:exactMatch smn:YearBasis, but the ontology "
            "says rdfs:seeAlso",
            "row 8: the table says gcdfo:PointsToSame skos:closeMatch smn:AgeDimension, but the ontology "
            "says dcterms:isReplacedBy",
            "row 9: the table says gcdfo:PointsToNothing skos:broadMatch smn:AgeNotation, but the ontology "
            f"says {NO_POINTER}",
            "row 10: the table says gcdfo:PointsTwice skos:exactMatch smn:AgeClassValue, but the ontology "
            "says dcterms:isReplacedBy and rdfs:seeAlso",
            "row 11: the table says gcdfo:RelatedAndSame skos:relatedMatch smn:broodYear, but the ontology "
            "says dcterms:isReplacedBy",
            "gcdfo:SecondPointer: the ontology says dcterms:isReplacedBy smn:BroodYearBasis, but the table "
            "has rows for this term and none for this pair",
        ],
    }
    fixture_terms = read_gcdfo(KNOWN_BAD / "ontology.ttl")
    for name, expected in known_bad.items():
        reported, _, _ = check(KNOWN_BAD / name, *fixture_terms, smn_terms, args.smn_pin)
        if reported != expected:
            print(f"The check does not report {(KNOWN_BAD / name).relative_to(ROOT)} correctly, "
                  "so its result cannot be trusted. It reported:", *reported, sep="\n")
            raise SystemExit(1)

    failures, row_count, compared = check(PATH, *read_gcdfo(ONTOLOGY), smn_terms, args.smn_pin)
    if failures:
        for failure in failures:
            print(failure)
        raise SystemExit(1)
    print(f"Mapping set verified: {row_count} unique rows, prefixes complete, "
          "byte contract holds, every gcdfo term is in the ontology, every smn term is in the pinned release, "
          f"and the ontology agrees with the {compared} rows of retired terms.")


if __name__ == "__main__":
    main()
