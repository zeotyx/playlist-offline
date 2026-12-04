#!/usr/bin/env python3
"""Validate a Velocear tag against pubspec.yaml and extract its changelog notes."""

from __future__ import annotations

import argparse
import re
import sys
from datetime import date
from pathlib import Path

TAG = re.compile(r"^velocear-v(?P<version>\d+\.\d+\.\d+(?:-[0-9A-Za-z.-]+)?)$")
APP_VERSION = re.compile(r"^version:\s*(?P<version>\d+\.\d+\.\d+)\+(?P<build>\d+)\s*$", re.MULTILINE)


def notes_for(tag: str, pubspec: Path, changelog: Path) -> tuple[str, str]:
    match = TAG.fullmatch(tag)
    if not match:
        raise ValueError(f"Invalid release tag: {tag}. Expected velocear-v<version>.")
    version = match.group("version")
    version_match = APP_VERSION.search(pubspec.read_text(encoding="utf-8"))
    if not version_match:
        raise ValueError("pubspec.yaml must declare version: <major>.<minor>.<patch>+<build>.")
    if version.split("-", 1)[0] != version_match.group("version"):
        raise ValueError(
            f"Tag core version {version.split('-', 1)[0]} does not match app version "
            f"{version_match.group('version')}+{version_match.group('build')}."
        )

    text = changelog.read_text(encoding="utf-8")
    lines = text.splitlines()
    heading = re.compile(rf"^## \[{re.escape(version)}\] - (\d{{4}}-\d{{2}}-\d{{2}})$")
    start = next((index for index, line in enumerate(lines) if heading.match(line)), None)
    if start is None:
        raise ValueError(f"CHANGELOG.md has no section for [{version}].")
    date.fromisoformat(heading.match(lines[start]).group(1))
    end = next((index for index in range(start + 1, len(lines)) if lines[index].startswith("## ")), len(lines))
    notes = "\n".join(lines[start + 1 : end]).strip()
    if not notes:
        raise ValueError(f"The changelog section for [{version}] is empty.")
    return version, notes


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("tag")
    parser.add_argument("--pubspec", type=Path, default=Path("pubspec.yaml"))
    parser.add_argument("--changelog", type=Path, default=Path("CHANGELOG.md"))
    parser.add_argument("--write-notes", type=Path)
    args = parser.parse_args()
    try:
        version, notes = notes_for(args.tag, args.pubspec, args.changelog)
        if args.write_notes:
            args.write_notes.parent.mkdir(parents=True, exist_ok=True)
            args.write_notes.write_text(notes + "\n", encoding="utf-8")
        print(f"Validated {args.tag} against app version and changelog section {version}.")
    except (OSError, ValueError) as error:
        print(f"Release validation failed: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
