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
- subject/predicate/object rows unique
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

The check reads two known-bad mapping sets first, so a green result means that it can
still fail.
"""

import argparse
import csv
import io
from pathlib import Path

from rdflib import RDF, SKOS, Graph, URIRef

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


def declared_terms(ttl: Path, prefix: str, namespace: str) -> set[str]:
    """CURIEs of the terms of one namespace that the file declares, not only mentions."""
    graph = Graph().parse(ttl, format="turtle")
    return {prefix + str(term)[len(namespace):] for term in graph.subjects(RDF.type, None)
            if isinstance(term, URIRef) and str(term).startswith(namespace)}


def check(path: Path, gcdfo_terms: set[str], smn_terms: set[str], smn_pin: str) -> tuple[list[str], int]:
    """The faults in one mapping set, and its number of unique rows."""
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

    seen = set()
    for i, row in enumerate(reader, start=2):
        if len(row) != len(COLUMNS):
            failures.append(f"row {i}: expected {len(COLUMNS)} fields, got {len(row)}")
            continue
        rec = dict(zip(COLUMNS, row))
        if not all(rec[c] for c in COLUMNS):
            failures.append(f"row {i}: empty field(s)")
        key = (rec["subject_id"], rec["predicate_id"], rec["object_id"])
        if key in seen:
            failures.append(f"row {i}: duplicate mapping {key}")
        seen.add(key)
        if rec["predicate_id"] not in ALLOWED_PREDICATES:
            failures.append(f"row {i}: predicate {rec['predicate_id']} outside the reviewed set")
        for value in (rec["subject_id"], rec["object_id"], rec["predicate_id"],
                      rec["mapping_justification"]):
            prefix = value.split(":", 1)[0]
            if prefix not in prefixes:
                failures.append(f"row {i}: prefix '{prefix}' not in curie_map ({value})")
        if rec["subject_id"] not in gcdfo_terms:
            failures.append(f"row {i}: {rec['subject_id']} is not declared in ontology/dfo-salmon.ttl")
        if rec["object_id"] not in smn_terms:
            failures.append(f"row {i}: {rec['object_id']} is not in the pinned smn release")
    if not seen:
        failures.append("the table has no rows")
    return failures, len(seen)


def main() -> None:
    parser = argparse.ArgumentParser(description="Check the gcdfo to smn mapping set.")
    parser.add_argument("--smn", type=Path, required=True,
                        help="smn Turtle file of the pinned commit")
    parser.add_argument("--smn-pin", required=True, help="the pinned smn commit")
    args = parser.parse_args()
    gcdfo_terms = declared_terms(ONTOLOGY, "gcdfo:", GCDFO)
    smn_terms = declared_terms(args.smn, "smn:", SMN)

    no_commit = f"object_source_version does not name the pinned smn commit {args.smn_pin}"
    known_bad = {
        "undeclared-terms.sssom.tsv": [
            no_commit,
            "row 3: smn:InventedTermXyz123 is not in the pinned smn release",
            "row 4: gcdfo:NoSuchSubject is not declared in ontology/dfo-salmon.ttl",
            "row 5: dfo:AgeBasis is not declared in ontology/dfo-salmon.ttl",
            "row 5: salmon:AgeDimension is not in the pinned smn release",
            "row 6: smn:AgeBasis is not declared in ontology/dfo-salmon.ttl",
            "row 6: gcdfo:AgeBasis is not in the pinned smn release",
        ],
        "no-rows.sssom.tsv": [
            no_commit,
            f"curie_map: gcdfo is https://w3id.org/gcdfo/salmonTypo# and must be {GCDFO}",
            "the table has no rows",
        ],
    }
    for name, expected in known_bad.items():
        reported, _ = check(KNOWN_BAD / name, gcdfo_terms, smn_terms, args.smn_pin)
        if reported != expected:
            print(f"The check does not report {(KNOWN_BAD / name).relative_to(ROOT)} correctly, "
                  "so its result cannot be trusted. It reported:", *reported, sep="\n")
            raise SystemExit(1)

    failures, row_count = check(PATH, gcdfo_terms, smn_terms, args.smn_pin)
    if failures:
        for failure in failures:
            print(failure)
        raise SystemExit(1)
    print(f"Mapping set verified: {row_count} unique rows, prefixes complete, "
          "byte contract holds, every gcdfo term is in the ontology, every smn term is in the pinned release.")


if __name__ == "__main__":
    main()
