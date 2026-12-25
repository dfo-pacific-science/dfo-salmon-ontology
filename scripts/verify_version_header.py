#!/usr/bin/env python3
"""Fail when docs/gcdfo.ttl says that it is a release and it is not.

GitHub Pages serves docs/gcdfo.ttl from main, so each merge changes it. From
2026-08-16 to 2026-12-24 it still said "0.0.9" while it differed from release
0.0.9, so two different files had one version. The rules (ADR-003):

- Between releases, owl:versionInfo is the next version with "-dev", for example
  "0.0.10-dev", and there is no owl:versionIRI, because a version IRI names an
  immutable release.
- For a release, owl:versionInfo is X.Y.Z and owl:versionIRI ends with it. When
  docs/releases/X.Y.Z/ exists, docs/gcdfo.{ttl,owl,jsonld} are the same bytes.
- owl:priorVersion is the release before.

Usage: verify_version_header.py [docs directory]

scripts/validation-selftest.sh proves that it can fail. Retires if the website
stops serving the current state of main at the ontology IRI.
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

from rdflib import Graph, URIRef
from rdflib.namespace import OWL

ONTOLOGY = URIRef("https://w3id.org/gcdfo/salmon")
VERSION = re.compile(r"(\d+)\.(\d+)\.(\d+)(-dev)?")
# A documented anomaly from an abandoned numbering, older than 0.0.8 (README.md).
NOT_IN_SEQUENCE = {"0.0.999"}


def key(version: str) -> tuple[int, ...]:
    return tuple(int(part) for part in version.split("."))


def check(docs: Path) -> list[str]:
    graph = Graph().parse(docs / "gcdfo.ttl", format="turtle")
    info = str(graph.value(ONTOLOGY, OWL.versionInfo))
    version_iri = graph.value(ONTOLOGY, OWL.versionIRI)
    prior_iri = graph.value(ONTOLOGY, OWL.priorVersion)

    match = VERSION.fullmatch(info)
    if not match:
        return [f'owl:versionInfo "{info}" is not X.Y.Z or X.Y.Z-dev']
    version, dev = info.removesuffix("-dev"), bool(match.group(4))

    releases = sorted(
        (p.name for p in (docs / "releases").iterdir() if VERSION.fullmatch(p.name) and p.name not in NOT_IN_SEQUENCE),
        key=key,
    )
    problems: list[str] = []
    if dev and version_iri is not None:
        problems.append(f"{info} must have no owl:versionIRI, because it is not a release; it has {version_iri}")
    if not dev and str(version_iri) != f"{ONTOLOGY}/{version}":
        problems.append(f"release {version} must have owl:versionIRI {ONTOLOGY}/{version}, not {version_iri}")

    if not dev and version in releases:
        changed = [
            f"gcdfo.{suffix}"
            for suffix in ("ttl", "owl", "jsonld")
            if (docs / "releases" / version / f"gcdfo.{suffix}").exists()
            and (docs / "releases" / version / f"gcdfo.{suffix}").read_bytes() != (docs / f"gcdfo.{suffix}").read_bytes()
        ]
        if changed:
            problems.append(f"{', '.join(changed)} differs from release {version} but has its version")
    elif releases and key(version) <= key(releases[-1]):
        problems.append(f"{info} is not later than the last release, {releases[-1]}")

    earlier = [release for release in releases if key(release) < key(version)]
    if earlier and str(prior_iri) != f"{ONTOLOGY}/{earlier[-1]}":
        problems.append(f"owl:priorVersion must be {ONTOLOGY}/{earlier[-1]}, not {prior_iri}")
    return problems


def main() -> int:
    docs = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(__file__).resolve().parents[1] / "docs"
    problems = check(docs)
    if problems:
        print(f"❌ Version header of {docs / 'gcdfo.ttl'}:")
        for problem in problems:
            print(f" - {problem}")
        print('   After a release, set owl:versionInfo in ontology/dfo-salmon.ttl to the next version with "-dev",')
        print("   set owl:priorVersion to the release and remove owl:versionIRI. See README.md, CI + Release Workflow.")
        return 1
    print("✅ Version header: docs/gcdfo.ttl is a release that it matches, or a development version")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
