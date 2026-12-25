#!/usr/bin/env python3
"""Compare this ontology with the smn release that the build uses.

Usage: compare_with_smn.py --smn SMN_TTL [--ontology TTL] [--mappings TSV] [--known TSV]
`make compare-with-smn` gives it the smn file of the commit in SMN_PIN. It does not
use a sibling checkout, because that can hold statements that no smn release has.

It reports three things:

1. An error if a pair of terms has more than one SKOS match. It reads the mapping
   file, the ontology and the smn file, in both directions: skos:broadMatch from
   here is the same statement as skos:narrowMatch from smn. A match to a term that
   smn has retired is an error too.
2. An error if the copy of an smn term in the ontology makes a statement that smn
   does not make, such as another label, definition or parent. A copy may leave
   statements out, except that smn has retired the term, and may add the ones in
   MAY_ADD. docs/CONVENTIONS.md, section 2.3.11.1, has the rule. An unnamed class,
   such as an OWL restriction, is compared by what it says.
3. A warning if a gcdfo term and an smn term, both in use, have the same label and
   the mapping file has no row for that pair.

Differences that stay for a stated reason are in
scripts/config/smn-differences.known.tsv. A line there covers one difference, with
its exact values. A line that is no longer needed is an error too, and so is a line
that does not say why it is there or when it goes.
"""

import argparse
import csv
import sys
from pathlib import Path

from rdflib import OWL, RDFS, SKOS, BNode, Graph, Literal, Namespace, URIRef

ROOT = Path(__file__).resolve().parents[1]
GCDFO = "https://w3id.org/gcdfo/salmon#"
SMN = "https://w3id.org/smn/"
DEFINITION = URIRef("http://purl.obolibrary.org/obo/IAO_0000115")

# Each match, and the same statement read from the other term.
INVERSE = {
    SKOS.exactMatch: SKOS.exactMatch,
    SKOS.closeMatch: SKOS.closeMatch,
    SKOS.relatedMatch: SKOS.relatedMatch,
    SKOS.broadMatch: SKOS.narrowMatch,
    SKOS.narrowMatch: SKOS.broadMatch,
}
# A copy may repeat the label or definition of smn with the other property.
TWIN = {SKOS.prefLabel: RDFS.label, SKOS.definition: DEFINITION}
# What a copy may add: the DFO theme, notes, and other names.
MAY_ADD = {URIRef(GCDFO + "theme"), RDFS.comment, SKOS.scopeNote, SKOS.altLabel}

NAMES = Graph().namespace_manager
for prefix, namespace in {"gcdfo": GCDFO, "smn": SMN, "obo": "http://purl.obolibrary.org/obo/"}.items():
    NAMES.bind(prefix, Namespace(namespace), replace=True)


def show(values):
    """The values in a fixed order, on one line."""
    return "; ".join(sorted(value.n3(NAMES) for value in values)) or "nothing"


def mapping_rows(path):
    """The statements of an SSSOM file."""
    with path.open(encoding="utf-8", newline="") as handle:
        rows = csv.DictReader((line for line in handle if not line.startswith("#")), delimiter="\t")
        return [tuple(NAMES.expand_curie(row[part]) for part in ("subject_id", "predicate_id", "object_id")) for row in rows]


def matches(statements):
    """Map each (gcdfo term, smn term) pair to its matches, read from the gcdfo term."""
    pairs = {}
    for subject, predicate, value in statements:
        if predicate not in INVERSE:
            continue
        if subject.startswith(GCDFO) and value.startswith(SMN):
            pairs.setdefault((subject, value), set()).add(predicate)
        elif subject.startswith(SMN) and value.startswith(GCDFO):
            pairs.setdefault((value, subject), set()).add(INVERSE[predicate])
    return pairs


def different_matches(here, there):
    """One difference for each pair that has more than one match."""
    return {
        (term.n3(NAMES), f"match to {twin.n3(NAMES)}", show(found), show(there.get((term, twin), ())))
        for (term, twin), found in here.items()
        if len(found | there.get((term, twin), set())) > 1
    }


def is_retired(graph, term):
    return any(value.toPython() is True for value in graph.objects(term, OWL.deprecated))


def retired_in_smn(ontology, smn, here, copies):
    """One difference for each copy that does not say that smn retired its term, and for each match to a retired smn term."""
    silent = {
        (term.n3(NAMES), "owl:deprecated", show(ontology.objects(term, OWL.deprecated)), show(smn.objects(term, OWL.deprecated)))
        for term in copies
        if is_retired(smn, term) and not is_retired(ontology, term)
    }
    matched = {
        (term.n3(NAMES), f"match to {twin.n3(NAMES)}", show(found), "a retired term")
        for (term, twin), found in here.items()
        if is_retired(smn, twin)
    }
    return silent | matched


def meaning(graph, value):
    """A value that is equal in two files: an unnamed class has another name in each, so its statements stand for it."""
    if not isinstance(value, BNode):
        return value
    return Literal("unnamed class: " + "; ".join(sorted(f"{p.n3(NAMES)} {meaning(graph, o).n3(NAMES)}" for p, o in graph.predicate_objects(value))))


def statements_about(graph, term):
    return {(TWIN.get(predicate, predicate), meaning(graph, value)) for predicate, value in graph.predicate_objects(term)}


def different_copies(ontology, smn, copies):
    """One difference for each property of a copy with a value that smn does not have."""
    found = set()
    for term in copies:
        there = statements_about(smn, term)
        extra = {(p, value) for p, value in statements_about(ontology, term) - there if p not in MAY_ADD}
        for predicate in {p for p, _ in extra}:
            found.add((
                term.n3(NAMES),
                predicate.n3(NAMES),
                show(value for p, value in extra if p == predicate),
                show(value for p, value in there if p == predicate),
            ))
    return found


def labels_in_use(graph, namespace):
    """Map each label, without regard to capitals and spaces, to its terms that are not retired."""
    labels = {}
    for predicate in (RDFS.label, SKOS.prefLabel):
        for term, label in graph.subject_objects(predicate):
            if isinstance(term, URIRef) and term.startswith(namespace) and not is_retired(graph, term):
                labels.setdefault(" ".join(label.casefold().split()), set()).add(term)
    return labels


def known_differences(path):
    """The differences in the list, and each empty reason or retires_when."""
    with path.open(encoding="utf-8", newline="") as handle:
        rows = list(csv.DictReader(handle, delimiter="\t", quoting=csv.QUOTE_NONE))
    known = {(row["term"], row["statement"], row["here"], row["in_smn"]) for row in rows}
    unexplained = [
        (row["term"], row["statement"], column)
        for row in rows
        for column in ("reason", "retires_when")
        if not (row.get(column) or "").strip()
    ]
    return known, unexplained


def main():
    parser = argparse.ArgumentParser(description="Compare this ontology with the smn release that the build uses.")
    parser.add_argument("--smn", type=Path, required=True, help="smn Turtle file of the pinned commit")
    parser.add_argument("--ontology", type=Path, default=ROOT / "ontology/dfo-salmon.ttl")
    parser.add_argument("--mappings", type=Path, default=ROOT / "mappings/gcdfo-to-smn.sssom.tsv")
    parser.add_argument("--known", type=Path, default=ROOT / "scripts/config/smn-differences.known.tsv")
    args = parser.parse_args()

    smn = Graph().parse(args.smn, format="turtle")
    ontology = Graph().parse(args.ontology, format="turtle")
    rows = mapping_rows(args.mappings)

    mapped = matches(rows)
    here, there = matches([*rows, *ontology]), matches(smn)
    copies = {term for term in ontology.subjects() if term.startswith(SMN)}
    labels, smn_labels = labels_in_use(ontology, GCDFO), labels_in_use(smn, SMN)
    compared = {
        "pairs in the mapping file": len(mapped),
        "pairs that both sides map": len(here.keys() & there.keys()),
        "copies of smn terms": len(copies),
        "labels of gcdfo terms in use": len(labels),
        "labels of smn terms in use": len(smn_labels),
    }
    empty = [what for what, count in compared.items() if count == 0]
    if empty:
        print(f"❌ Comparison with smn: found no {' and no '.join(empty)}, so the check cannot judge the files.")
        return 1

    found = different_matches(here, there) | different_copies(ontology, smn, copies) | retired_in_smn(ontology, smn, here, copies)
    known, unexplained = known_differences(args.known)
    for term, statement, ours, theirs in sorted(found - known):
        print(f"❌ {term}, {statement}: here {ours}, in smn {theirs}")
    for term, statement, ours, theirs in sorted(known - found):
        print(f"❌ {term}, {statement}: the difference 'here {ours}, in smn {theirs}' is gone. Delete its line in {args.known.name}.")
    for term, statement, column in unexplained:
        print(f"❌ {term}, {statement}: its line in {args.known.name} has no {column}.")

    same_name = sorted(
        (label, term, twin)
        for label in labels.keys() & smn_labels.keys()
        for term in labels[label]
        for twin in smn_labels[label]
        if (term, twin) not in mapped
    )
    for label, term, twin in same_name:
        print(f"⚠️  {term.n3(NAMES)} and {twin.n3(NAMES)} have the same label, '{label}', and the mapping file has no row for them.")

    counts = ", ".join(f"{count} {what}" for what, count in compared.items())
    result = f"{len(found - known)} new difference(s), {len(found & known)} known, {len(known - found)} out of date, {len(unexplained)} empty cell(s) in the list, {len(same_name)} warning(s)"
    failed = found != known or bool(unexplained)
    print(f"{'❌' if failed else '✅'} Comparison with smn: compared {counts}; {result}.")
    return int(failed)


if __name__ == "__main__":
    sys.exit(main())
