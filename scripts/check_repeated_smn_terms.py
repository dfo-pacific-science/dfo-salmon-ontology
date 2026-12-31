#!/usr/bin/env python3
"""Fail when the copy of an smn term in this ontology says something that smn does not.

Usage: check_repeated_smn_terms.py
  ONTOLOGY_FILE default ontology/dfo-salmon.ttl
  ROBOT_CATALOG default release/tmp/robot-catalog.xml, which `make
                prepare-import-catalog` writes; it says where the smn file is

ontology/dfo-salmon.ttl imports smn and also repeats some smn terms, so that its
published files describe them. smn owns those terms. When smn changes one, the
copy here stays as it was, and a reader who loads both files gets two
definitions or two sets of parents. In December 2026, 17 such differences were
removed by hand.

The kind, definition, parents, domain, range, inverse, skos:broader,
skos:inScheme, skos:hasTopConcept and rdfs:isDefinedBy of each repeated term must
be in the smn file that the build uses.
Labels, themes, comments and notes are not compared, because this ontology adds
its own on purpose. smn can say more than the copy does.

`make quality-check` finds a second definition or a second label too, but only of an
smn class or property: ROBOT does not read the skos:definition and skos:prefLabel of
an smn concept. It does not find a different parent, domain, range, inverse, broader
concept, scheme, top concept or owner.

The check reads a built-in wrong example first, with one fault for each property
that it compares, so a green result means that it can still fail. Retires if this
ontology stops repeating smn terms.
"""

import os
import sys
from pathlib import Path

from rdflib import OWL, RDF, RDFS, SKOS, BNode, Graph, Literal, URIRef

from check_declared_terms import SMN, smn_file

ROOT = Path(__file__).resolve().parents[1]
COMPARED = {
    RDF.type: "kind",
    URIRef("http://purl.obolibrary.org/obo/IAO_0000115"): "definition",
    SKOS.definition: "definition",
    RDFS.subClassOf: "parent",
    RDFS.subPropertyOf: "parent",
    RDFS.domain: "domain",
    RDFS.range: "range",
    OWL.inverseOf: "inverse",
    SKOS.broader: "broader concept",
    SKOS.inScheme: "scheme",
    SKOS.hasTopConcept: "top concept",
    RDFS.isDefinedBy: "owner",
}

PREFIXES = """
@prefix ex: <https://example.org/> .
@prefix iao: <http://purl.obolibrary.org/obo/IAO_> .
@prefix owl: <http://www.w3.org/2002/07/owl#> .
@prefix rdfs: <http://www.w3.org/2000/01/rdf-schema#> .
@prefix skos: <http://www.w3.org/2004/02/skos/core#> .
@prefix smn: <https://w3id.org/smn/> .
"""
EXAMPLE_SMN = PREFIXES + """
smn:Good a owl:Class ; rdfs:label "Good"@en ; iao:0000115 "Same."@en ;
  rdfs:subClassOf ex:Parent, [ a owl:Restriction ; owl:onProperty ex:p ; owl:someValuesFrom ex:Q ] .
smn:Class a owl:Class ; iao:0000115 "The words of smn."@en ;
  rdfs:subClassOf ex:Parent, [ a owl:Restriction ; owl:onProperty ex:p ; owl:someValuesFrom ex:Q ] .
smn:property a owl:ObjectProperty ; rdfs:domain ex:A ; rdfs:range ex:B ; owl:inverseOf ex:back .
smn:Concept a skos:Concept ; skos:definition "The words of smn."@en ; skos:broader ex:Top ; skos:inScheme ex:Scheme .
smn:Scheme a skos:ConceptScheme ; skos:hasTopConcept smn:Concept ; rdfs:isDefinedBy <https://w3id.org/smn> .
"""
EXAMPLE_COPY = PREFIXES + """
smn:Good a owl:Class ; rdfs:label "Good"@en, "Another label"@en ; iao:0000115 "Same."@en ;
  rdfs:comment "A note of this ontology."@en ; ex:theme ex:Theme ;
  rdfs:subClassOf ex:Parent, [ owl:someValuesFrom ex:Q ; owl:onProperty ex:p ; a owl:Restriction ] .
smn:Class a owl:Class, skos:Concept ; iao:0000115 "Other words."@en ;
  rdfs:subClassOf ex:OtherParent, [ a owl:Restriction ; owl:onProperty ex:p ; owl:someValuesFrom ex:Other ] .
smn:property a owl:ObjectProperty ; rdfs:subPropertyOf ex:other ; rdfs:domain ex:Other ; rdfs:range ex:Other ; owl:inverseOf ex:other .
smn:Concept a skos:Concept ; skos:definition "The words of smn."@fr ; skos:broader ex:Other ; skos:inScheme ex:Other .
smn:Scheme a skos:ConceptScheme ; skos:hasTopConcept ex:Other ; rdfs:isDefinedBy <https://w3id.org/gcdfo/salmon> .
smn:Invented a owl:Class ; iao:0000115 "smn has no such term."@en .
"""
EXAMPLE_FAULTS = [
    "smn:Class, definition",
    "smn:Class, kind",
    "smn:Class, parent",
    "smn:Class, parent",
    "smn:Concept, broader concept",
    "smn:Concept, definition",
    "smn:Concept, scheme",
    "smn:Invented is not declared in smn",
    "smn:Scheme, owner",
    "smn:Scheme, top concept",
    "smn:property, domain",
    "smn:property, inverse",
    "smn:property, parent",
    "smn:property, range",
]


def meaning(graph, node):
    """A value that is equal in two files: an anonymous class has another name in each."""
    if isinstance(node, BNode):
        return frozenset((p, meaning(graph, o)) for p, o in graph.predicate_objects(node))
    return node


def shown(graph, node):
    if isinstance(node, BNode):
        return "an anonymous class"
    if isinstance(node, Literal):
        return f'"{node[:120]}{"..." if len(node) > 120 else ""}"@{node.language}'
    return node.n3(graph.namespace_manager)


def compare(copy, smn):
    """The faults in the copy, and how many terms and statements were read."""
    faults, statements = [], 0
    terms = sorted({s for s in copy.subjects() if isinstance(s, URIRef) and s.startswith(SMN)})
    for term in terms:
        name = f"smn:{term[len(SMN):]}"
        if (term, RDF.type, None) not in smn:
            faults.append(f"{name} is not declared in smn")
            continue
        for predicate, what in COMPARED.items():
            in_smn = {meaning(smn, value) for value in smn.objects(term, predicate)}
            for value in copy.objects(term, predicate):
                statements += 1
                if meaning(copy, value) not in in_smn:
                    faults.append(f"{name}, {what}: {shown(copy, value)}")
    return sorted(faults), len(terms), statements


def main():
    example, _, _ = compare(Graph().parse(data=EXAMPLE_COPY), Graph().parse(data=EXAMPLE_SMN))
    reported = [fault.split(": ")[0] for fault in example]
    if reported != EXAMPLE_FAULTS:
        print(f"❌ Repeated smn terms: the check does not report its built-in wrong example correctly, so its result cannot be trusted. Expected {EXAMPLE_FAULTS}, reported {example}", file=sys.stderr)
        return 1

    catalog = ROOT / os.environ.get("ROBOT_CATALOG", "release/tmp/robot-catalog.xml")
    ontology = ROOT / os.environ.get("ONTOLOGY_FILE", "ontology/dfo-salmon.ttl")
    if not catalog.is_file():
        print(f"❌ {catalog} not found; run 'make prepare-import-catalog'.", file=sys.stderr)
        return 1
    source = smn_file(catalog)
    faults, terms, statements = compare(Graph().parse(ontology, format="turtle"), Graph().parse(source, format="turtle"))
    name = os.path.relpath(ontology, ROOT)
    if not statements:
        print(f"❌ Repeated smn terms: {name} holds {terms} smn terms and nothing about them to compare. If it repeats none on purpose, retire this check.")
        return 1
    if faults:
        print(f"❌ Repeated smn terms: {name} says {len(faults)} thing(s) about smn terms that smn does not say:")
        for fault in faults:
            print(f" - {fault}")
        print(f"   smn owns these terms. Copy what {source.rsplit('/', 1)[-1]} says, or change smn first. Put a DFO wording in an rdfs:comment.")
        return 1
    print(f"✅ Repeated smn terms: compared {statements} statements about {terms} smn terms in {name}; smn says each of them")
    return 0


if __name__ == "__main__":
    sys.exit(main())
