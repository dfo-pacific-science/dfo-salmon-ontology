#!/usr/bin/env python3
"""Fail when a release has no checksums, or when they do not agree with its files.

Each release folder, docs/releases/X.Y.Z/, has a MANIFEST.sha256 that `make
release-snapshot` writes in the format of sha256sum: one line per file, with its
SHA-256 and its name in the folder. metasalmon and metasalmonpy read it and refuse
a release file that differs from it, or that it does not list. To check a folder
by hand, run `sha256sum -c MANIFEST.sha256` in it.

The manifest must list gcdfo.ttl, gcdfo.owl, gcdfo.jsonld and each other file in
the folder, each once, and nothing else. The page index.html, which no program
reads, and hidden files are not listed. A release does not change. If a file
differs from its line, restore the file; do not write the manifest again.

Usage: verify_release_checksums.py [releases directory]

The check reads a built-in wrong example first, so a green result means that it
can still fail. Retires if the website stops serving docs/releases/.
"""

from __future__ import annotations

import re
import sys
import tempfile
from hashlib import sha256
from pathlib import Path

RELEASES = Path(__file__).resolve().parents[1] / "docs" / "releases"
MANIFEST = "MANIFEST.sha256"
FILES = {"gcdfo.ttl", "gcdfo.owl", "gcdfo.jsonld"}
# metasalmon's reader accepts the same lines (.ms_read_sha256_manifest).
LINE = re.compile(r"([0-9A-Fa-f]{64}) [ *](.+)")


def check(releases: Path) -> tuple[list[str], int, int]:
    """The faults, the number of release folders and the number of files compared."""
    faults: list[str] = []
    folders = sorted(path for path in releases.iterdir() if path.is_dir())
    compared = 0
    for folder in folders:
        manifest = folder / MANIFEST
        if not manifest.is_file():
            faults.append(f"{folder.name}: no {MANIFEST}")
            continue
        listed: dict[str, str] = {}
        for line in manifest.read_text(encoding="utf-8").splitlines():
            match = LINE.fullmatch(line)
            if not match:
                faults.append(f"{folder.name}: not a sha256sum line: {line[:100]}")
            elif match[2] in listed:
                faults.append(f"{folder.name}: listed twice: {match[2]}")
            else:
                listed[match[2]] = match[1].lower()
        published = FILES | {
            path.relative_to(folder).as_posix()
            for path in folder.rglob("*")
            if path.is_file() and path.name not in {MANIFEST, "index.html"} and not path.name.startswith(".")
        }
        faults += [f"{folder.name}: listed, but not a release file: {name}" for name in sorted(listed.keys() - published)]
        for name in sorted(published):
            path = folder / name
            if not path.is_file():
                faults.append(f"{folder.name}: missing file: {name}")
            elif name not in listed:
                faults.append(f"{folder.name}: not listed: {name}")
            else:
                compared += 1
                if sha256(path.read_bytes()).hexdigest() != listed[name]:
                    faults.append(f"{folder.name}: differs from its checksum: {name}")
    return faults, len(folders), compared


def example_is_refused() -> str | None:
    """Check a good release, one without a manifest and one with each other fault."""
    expected = [
        "0.0.2: no MANIFEST.sha256",
        "0.0.3: not a sha256sum line: gcdfo.jsonld",
        "0.0.3: listed twice: gcdfo.ttl",
        "0.0.3: listed, but not a release file: docs/releases/0.0.3/gcdfo.owl",
        "0.0.3: missing file: gcdfo.jsonld",
        "0.0.3: not listed: gcdfo.nt",
        "0.0.3: not listed: gcdfo.owl",
        "0.0.3: differs from its checksum: gcdfo.ttl",
        "0.0.3: not listed: modules/new.ttl",
    ]
    digest = sha256(b"as released").hexdigest()
    with tempfile.TemporaryDirectory() as temporary:
        releases = Path(temporary)
        for version in ("0.0.1", "0.0.2", "0.0.3"):
            (releases / version / "modules").mkdir(parents=True)
            for name in (*FILES, "modules/new.ttl"):
                (releases / version / name).write_bytes(b"as released")
        (releases / "0.0.1" / "index.html").write_bytes(b"a page")
        (releases / "0.0.3" / "gcdfo.nt").write_bytes(b"a new format")
        (releases / "0.0.1" / MANIFEST).write_text("".join(f"{digest}  {name}\n" for name in (*FILES, "modules/new.ttl")))
        (releases / "0.0.3" / "gcdfo.ttl").write_bytes(b"changed after the release")
        (releases / "0.0.3" / "gcdfo.jsonld").unlink()
        (releases / "0.0.3" / MANIFEST).write_text(
            f"{digest}  gcdfo.ttl\n{digest}  docs/releases/0.0.3/gcdfo.owl\ngcdfo.jsonld\n{digest}  gcdfo.ttl\n"
        )
        faults, folders, compared = check(releases)
    if (faults, folders, compared) != (expected, 3, 5):
        return f"expected {expected}, reported {faults} ({folders} releases, {compared} files)"
    return None


def main() -> int:
    wrong = example_is_refused()
    if wrong:
        print(f"❌ Release checksums: the check does not report its built-in wrong example correctly, so its result cannot be trusted: {wrong}", file=sys.stderr)
        return 1

    releases = Path(sys.argv[1]) if len(sys.argv) > 1 else RELEASES
    faults, folders, compared = check(releases)
    if not folders:
        print(f"❌ Release checksums: no release folder in {releases}.")
        return 1
    if faults:
        print(f"❌ Release checksums: {len(faults)} fault(s) in {folders} releases:")
        for fault in faults:
            print(f" - {fault}")
        print("   A release does not change. Restore a file that differs; `make release-snapshot` writes the manifest of a new release.")
        return 1
    print(f"✅ Release checksums: {compared} files in {folders} releases agree with their {MANIFEST}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
