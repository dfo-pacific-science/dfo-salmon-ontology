#!/usr/bin/env python3
"""Fail when docs/gcdfo.ttl says that it is a release and it is not.

GitHub Pages serves docs/gcdfo.ttl from main, so each merge changes it. From
2026-08-16 to 2026-12-24 it still said "0.0.9" while it differed from release
0.0.9, so two different files had one version. The rules (ADR-003):

- Between releases, owl:versionInfo is the next version with "-dev", for example
  "0.1.0-dev", and there is no owl:versionIRI, because a version IRI names an
  immutable release.
- For a release, owl:versionInfo is X.Y.Z and owl:versionIRI ends with it.
  docs/releases/X.Y.Z/ exists, and its gcdfo.{ttl,owl,jsonld} are the same bytes
  as those in docs/.
- owl:priorVersion is the release before. Release 0.0.999 is not in that sequence.
- A new version is higher than every version in docs/releases/, also 0.0.999, so a
  program that sorts the numbers finds the newest file.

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
# From an abandoned numbering, older than 0.0.8 (README.md). No release has it as its
# prior version, but a new version must be higher.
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

    published = sorted((p.name for p in (docs / "releases").iterdir() if VERSION.fullmatch(p.name)), key=key)
    releases = [release for release in published if release not in NOT_IN_SEQUENCE]
    problems: list[str] = []
    if dev and version_iri is not None:
        problems.append(f"{info} must have no owl:versionIRI, because it is not a release; it has {version_iri}")
    if not dev and str(version_iri) != f"{ONTOLOGY}/{version}":
        problems.append(f"release {version} must have owl:versionIRI {ONTOLOGY}/{version}, not {version_iri}")

    if not dev and version in releases:
        snapshot = docs / "releases" / version
        changed = [
            name
            for name in ("gcdfo.ttl", "gcdfo.owl", "gcdfo.jsonld")
            if (docs / name).exists()  # the fixtures have only the Turtle file
            and not ((snapshot / name).exists() and (snapshot / name).read_bytes() == (docs / name).read_bytes())
        ]
        if changed:
            problems.append(f"{', '.join(changed)} differs from release {version} but has its version")
    else:
        if not dev:
            problems.append(f"release {version} has no docs/releases/{version}/; run make release-snapshot VERSION={version}")
        if published and key(version) <= key(published[-1]):
            problems.append(f"{info} is not higher than {published[-1]}, the highest version in docs/releases/")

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
        print('   README.md, "CI + Release Workflow", says what to set in ontology/dfo-salmon.ttl. After a release,')
        print('   that is the next version with "-dev", owl:priorVersion for the release, and no owl:versionIRI.')
        return 1
    print("✅ Version header: docs/gcdfo.ttl is a development version, or the same as the release that it names")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
