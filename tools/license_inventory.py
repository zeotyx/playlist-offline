#!/usr/bin/env python3
"""Generate a review-oriented inventory from Flutter's resolved package graph."""

from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path
from urllib.parse import unquote, urlparse

LICENSE_NAME = re.compile(r"^(license|copying|notice)(?:[-_. ].*)?$", re.IGNORECASE)
REQUIRED_PROJECT_NOTICES = (
    Path("LICENSE"),
    Path("THIRD_PARTY_NOTICES.md"),
    Path("assets/fonts/OFL.txt"),
    Path("packaging/bundle-audio-tools.py"),
    Path("packaging/windows/NSIS-NOTICE.txt"),
    Path("docs/release-license-audit.md"),
)


def package_root(root_uri: str, config_dir: Path) -> Path | None:
    parsed = urlparse(root_uri)
    if parsed.scheme == "file":
        return Path(unquote(parsed.path))
    if parsed.scheme:
        return None
    return (config_dir / unquote(root_uri)).resolve()


def license_files(root: Path | None, sdk_package: bool) -> list[str]:
    if root is None:
        return []
    candidates = [root]
    if sdk_package:
        candidates.extend((root.parent, root.parent.parent))
    for candidate in candidates:
        try:
            found = sorted(
                path.name
                for path in candidate.iterdir()
                if path.is_file() and LICENSE_NAME.match(path.name)
            )
        except OSError:
            continue
        if found:
            return found
    return []


def make_report(deps_path: Path, package_config_path: Path, repo_root: Path) -> str:
    dependency_data = json.loads(deps_path.read_text(encoding="utf-8"))
    package_config = json.loads(package_config_path.read_text(encoding="utf-8"))
    roots = {
        package["name"]: package_root(package["rootUri"], package_config_path.parent)
        for package in package_config.get("packages", [])
        if "name" in package and "rootUri" in package
    }
    packages = [item for item in dependency_data["packages"] if item.get("kind") != "root"]
    packages.sort(key=lambda item: item.get("name", "").casefold())

    missing: list[str] = []
    rows: list[str] = []
    for item in packages:
        name = item.get("name", "unknown")
        files = license_files(roots.get(name), item.get("source") == "sdk")
        if not files:
            missing.append(name)
        filenames = ", ".join(f"`{value}`" for value in files) if files else "**Not found**"
        rows.append(
            f"| `{name}` | `{item.get('version', 'unknown')}` | "
            f"{item.get('source', 'unknown')} / {item.get('kind', 'unknown')} | "
            f"{filenames} | Review the file contents and shipped notices |"
        )

    absent_notices = [str(path) for path in REQUIRED_PROJECT_NOTICES if not (repo_root / path).is_file()]
    result = [
        "# Generated dependency license inventory",
        "",
        "Generated from `pubspec.lock` using Flutter `pub deps --json` and `.dart_tool/package_config.json`.",
        "A listed filename only confirms that a notice file exists; it does not identify a legal license or establish compliance.",
        "Review package text, native dependencies, and the actual release archives before making licensing claims.",
        "",
        f"Resolved non-root Dart packages: **{len(packages)}**. Packages without a top-level license/notice file: **{len(missing)}**.",
        "",
        "| Package | Locked version | Source / scope | Top-level license or notice files | Review status |",
        "| --- | --- | --- | --- | --- |",
        *rows,
        "",
        "## Project and runtime-distributed components",
        "",
        "| Component | Delivery path | Notice/source tracking | Review status |",
        "| --- | --- | --- | --- |",
        "| Velocear source | Application and platform packages | `LICENSE` | Maintainer review |",
        "| DM Sans | Bundled font asset | `assets/fonts/OFL.txt` | Verify notice accompanies each release |",
        "| FFmpeg / ffprobe | Optional Linux and Windows tool download; pins in `lib/tool_manager.dart` | `packaging/bundle-audio-tools.py` extracts upstream notices when bundling | Corresponding-source and exact-build review remains open |",
        "| yt-dlp | Optional Linux and Windows tool download; pins in `lib/tool_manager.dart` | Bundler retrieves `LICENSE` and `THIRD_PARTY_LICENSES.txt` | Bundled component/source review remains open |",
        "| Deno | Optional Linux and Windows tool download; pins in `lib/tool_manager.dart` | Bundler retrieves upstream `LICENSE.md` | Third-party notice/source review remains open |",
        "| Flutter engine and native plugins | Generated in platform releases | Flutter-generated `NOTICES.Z`; `THIRD_PARTY_NOTICES.md` | Inspect each release archive and platform-native notices |",
        "| NSIS | 3.13 installer compiler | Windows setup executable | zlib/libpng licensed installer runtime; compression uses zlib mode | Preserve the NSIS notice with the Windows installer and verify the exact generated artifact |",
        "",
        "The current release workflow does not call `packaging/bundle-audio-tools.py`; the Linux archive, Windows installer, Android APK, and iPhone IPA are core app builds. Desktop tools can still be downloaded by the app at runtime.",
        "See [`docs/release-license-audit.md`](../docs/release-license-audit.md) for known open review items.",
        "",
        "## Inventory warnings",
        "",
        f"- Packages without a detected top-level license or notice file: {', '.join(f'`{name}`' for name in missing) if missing else 'None.'}",
        f"- Required project inventory files missing: {', '.join(f'`{name}`' for name in absent_notices) if absent_notices else 'None.'}",
        "- Missing package files are reported for maintainer evaluation; they are not automatically treated as an incompatible license.",
    ]
    if absent_notices:
        raise FileNotFoundError("Required project notice files are missing: " + ", ".join(absent_notices))
    return "\n".join(result) + "\n"


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--deps", type=Path, required=True)
    parser.add_argument("--package-config", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--repo-root", type=Path, default=Path.cwd())
    args = parser.parse_args()
    try:
        report = make_report(args.deps, args.package_config, args.repo_root)
        args.output.parent.mkdir(parents=True, exist_ok=True)
        args.output.write_text(report, encoding="utf-8")
    except (OSError, KeyError, TypeError, json.JSONDecodeError) as error:
        print(f"License inventory could not be generated: {error}", file=sys.stderr)
        return 1
    print(f"Wrote review inventory to {args.output}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
