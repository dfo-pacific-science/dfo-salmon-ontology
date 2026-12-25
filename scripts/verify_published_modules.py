#!/usr/bin/env python3
"""Fail when the website misses a gcdfo: term that a module uses, or an entry for a term.

The modules in ontology/modules/ are not in docs/gcdfo.ttl, because core does
not import them. Until 2026-12-24 nothing published them, so the 604 fishery
subareas had addresses that opened a file without them. This check reads the
modules and the files that the website serves for the current version
(docs/gcdfo.ttl and docs/modules/), and requires that:

1. each module has its file, docs/modules/<last part of its ontology IRI>.ttl;
2. each gcdfo: IRI that a module uses is declared, with an rdf:type, in at least
   one of the published files;
3. each concept that a module declares is an anchor in the module's page, so that
   a person who opens the address of the concept finds it;
4. each gcdfo: term that docs/gcdfo.ttl declares is an anchor in docs/index.html,
   for the same reason. Until 2026-12-25 five annotation properties were not.

Usage: verify_published_modules.py [module directory [web page]]

scripts/validation-selftest.sh proves that it can fail. If core imports the
modules, docs/gcdfo.ttl holds everything and only 4 is still necessary.
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

from rdflib import Graph, URIRef
from rdflib.namespace import RDF, SKOS

from generate_skos_section import INDEX_PATH, MODULE_DOCS_DIR, MODULE_SOURCE_DIR, PREFIX_IRI_MAP, ROOT, module_name

GCDFO = PREFIX_IRI_MAP["gcdfo"]


def names(iris: set[str]) -> str:
    listed = sorted(f"gcdfo:{iri[len(GCDFO):]}" for iri in iris)
    more = f" and {len(listed) - 10} more" if len(listed) > 10 else ""
    return ", ".join(listed[:10]) + more


def absent(iris: set[str], page: Path) -> set[str]:
    """The gcdfo: IRIs that are not an anchor in the page."""
    anchors = set(re.findall(r'\bid="([^"]+)"', page.read_text(encoding="utf-8")))
    return {iri for iri in iris if iri[len(GCDFO):] not in anchors}


def main() -> int:
    module_dir = Path(sys.argv[1]) if len(sys.argv) > 1 else MODULE_SOURCE_DIR
    index = Path(sys.argv[2]) if len(sys.argv) > 2 else INDEX_PATH
    sources = sorted(module_dir.glob("*.ttl"))
    if not sources:
        print(f"❌ No modules found in {module_dir}.")
        return 1

    core = {str(s) for s in Graph().parse(INDEX_PATH.with_name("gcdfo.ttl"), format="turtle").subjects(RDF.type, None)}
    published = set(core)
    for path in sorted(MODULE_DOCS_DIR.glob("*.ttl")):
        published |= {str(s) for s in Graph().parse(path, format="turtle").subjects(RDF.type, None)}

    problems: list[str] = []
    core_terms = {iri for iri in core if iri.startswith(GCDFO)}
    if not core_terms:
        problems.append("gcdfo.ttl: declares no gcdfo: term, so the check cannot judge the web page")
    if no_entry := absent(core_terms, index):
        problems.append(f"gcdfo.ttl: no entry on the page {index.name}: {names(no_entry)}")
    used_total: set[str] = set()
    for source in sources:
        module = Graph().parse(source, format="turtle")
        name = module_name(module, source)
        target = MODULE_DOCS_DIR / f"{name}.ttl"
        if not target.exists():
            problems.append(f"{source.name}: no published file {target.relative_to(ROOT)}")

        used = {str(t) for triple in module for t in triple if isinstance(t, URIRef) and str(t).startswith(GCDFO)}
        used_total |= used
        if used - published:
            problems.append(f"{source.name}: in no published file: {names(used - published)}")

        concepts = {str(c) for c in module.subjects(RDF.type, SKOS.Concept) if str(c).startswith(GCDFO)}
        page = target.with_suffix(".html")
        if concepts and page.exists():
            if no_entry := absent(concepts, page):
                problems.append(f"{source.name}: not on its page {page.relative_to(ROOT)}: {names(no_entry)}")
        elif concepts and target.exists():
            problems.append(f"{source.name}: no published page {page.relative_to(ROOT)}")

    if problems:
        print("❌ Published modules: the website misses a term or an entry:")
        for problem in problems:
            print(f" - {problem}")
        print("   Run 'make docs-refresh'. If a term of a module is still named, core no longer declares it: correct the module.")
        return 1
    print(f"✅ Published modules: {len(sources)} modules, {len(used_total)} gcdfo: terms, all in a published file; "
          f"{len(core_terms)} terms of gcdfo.ttl, each with an entry on the web page")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
