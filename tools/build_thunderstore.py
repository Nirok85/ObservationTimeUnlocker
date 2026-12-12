#!/usr/bin/env python3
"""Build and verify the Thunderstore package for ObservationTimeUnlocker.

Layout (Thunderstore v1 manifest format), containing only what the platform
requires plus the mod itself:

    manifest.json                required by Thunderstore
    README.md                    required by Thunderstore (rendered as the page)
    icon.png                     256x256 PNG, required by Thunderstore
    LICENSE                      full MIT notice, required by the project licence
    mod/                         same files the GitHub release ships (plus the
        enabled.txt              marker UE4SS/mod managers expect), laid out so the
        Scripts/config_defaults.lua   community install rules place them under
        Scripts/main.lua              ue4ss/Mods/<namespace>-ObservationTimeUnlocker/
        Scripts/otu_session.lua

No changelog, no local docs, no checksums: the player does not need them inside the
package, and the platform gets the page copy from README.md. Any other file in
``packaging/thunderstore/`` is rejected by validate() so the package cannot pick up
stray working files.

Unlike the GitHub release archive, this package DOES ship ``enabled.txt``: the mod
manager install path relies on that marker and there is no ``mods.txt`` entry to
control. The marker stays in the repository for exactly this builder (the release
builder excludes it; see tools/build_release.py and OTU-06).

The mod files sit under a single top-level ``mod/`` directory because Thunderstore's
MECCHA CHAMELEON install rules register ``mod/`` as the route that is copied to
``shimloader/mod/<namespace>-<package>`` - one child of the directory unreal-shimloader
receives via ``--mod-dir``. A package that puts the mod folder itself at the archive
root (``ObservationTimeUnlocker/``) is flattened by that rule: it loses ``Scripts/``
and the loader never finds main.lua. Reagent-Chromium uses the same ``mod/`` layout.

Output: dist/thunderstore/ObservationTimeUnlocker-<version>.zip

    python tools/build_thunderstore.py           # build
    python tools/build_thunderstore.py --check   # verify an existing archive
"""

from __future__ import annotations

import argparse
import io
import json
import re
import struct
import sys
import zipfile
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(Path(__file__).resolve().parent))

import build_release  # noqa: E402  (shared mod file list, deterministic writer)

PACKAGING_DIR = REPO_ROOT / "packaging" / "thunderstore"
DIST_DIR = REPO_ROOT / "dist" / "thunderstore"
MOD_PREFIX = "mod"

# Exactly what Thunderstore requires, plus the licence notice. LICENSE is read
# from the repository root; the other three files live in packaging/thunderstore/.
PACKAGING_FILES = ("manifest.json", "README.md", "icon.png")
ROOT_FILES = PACKAGING_FILES + (build_release.LICENSE_NAME,)
MOD_FILES = (build_release.ENABLED_MARKER,) + build_release.SHIPPED_FILES
LOADER_PREFIX = "Thunderstore-MecchaChameleon_UE4SS-"
DEPENDENCY_PATTERN = re.compile(r"^[A-Za-z0-9_]+-[A-Za-z0-9_]+-\d+\.\d+\.\d+$")
NAME_PATTERN = re.compile(r"^[A-Za-z0-9_]{3,64}$")


class PackageError(RuntimeError):
    pass


def read_manifest() -> dict:
    path = PACKAGING_DIR / "manifest.json"
    if not path.is_file():
        raise PackageError("packaging/thunderstore/manifest.json is missing")
    try:
        manifest = json.loads(path.read_text(encoding="utf-8"))
    except json.JSONDecodeError as exc:
        raise PackageError(f"manifest.json is not valid JSON: {exc}") from exc
    if not isinstance(manifest, dict):
        raise PackageError("manifest.json must be a JSON object")
    return manifest


def png_size(data: bytes) -> tuple[int, int]:
    """Read width/height from a PNG IHDR chunk without any image library."""
    if len(data) < 24 or data[:8] != b"\x89PNG\r\n\x1a\n":
        raise PackageError("icon.png is not a PNG file")
    if data[12:16] != b"IHDR":
        raise PackageError("icon.png has no leading IHDR chunk")
    width, height = struct.unpack(">II", data[16:24])
    return width, height


def check_packaging_files() -> None:
    """Allow exactly manifest.json, README.md and icon.png in the packaging dir.

    The old check rejected one hardcoded stray name (CHANGELOG.md); every other
    extra file slipped through. The package must stay minimal, so anything else
    is an error (OTU-23).
    """
    if not PACKAGING_DIR.is_dir():
        raise PackageError("packaging/thunderstore/ is missing")
    unexpected = sorted(
        entry.name for entry in PACKAGING_DIR.iterdir() if entry.name not in PACKAGING_FILES
    )
    if unexpected:
        raise PackageError(
            "packaging/thunderstore/ contains entries that are not shipped: "
            f"{unexpected}; only {list(PACKAGING_FILES)} may be present"
        )


def check_enabled_marker() -> bytes:
    """The repository enabled.txt is the marker source and must stay empty."""
    path = build_release.MOD_DIR / build_release.ENABLED_MARKER
    if not path.is_file():
        raise PackageError(f"missing marker source: {build_release.ENABLED_MARKER}")
    data = path.read_bytes()
    if data.strip():
        raise PackageError(f"{build_release.ENABLED_MARKER} must be an empty marker file")
    return data


def validate(version: str) -> dict:
    check_packaging_files()
    manifest = read_manifest()

    expected_keys = {"name", "version_number", "website_url", "description", "dependencies"}
    missing = expected_keys - set(manifest)
    extra = set(manifest) - expected_keys
    if missing:
        raise PackageError(f"manifest.json is missing keys: {sorted(missing)}")
    if extra:
        raise PackageError(f"manifest.json has unknown keys: {sorted(extra)}")

    name = manifest["name"]
    if not isinstance(name, str) or not NAME_PATTERN.match(name):
        raise PackageError(f"manifest name {name!r} must be 3-64 chars of A-Za-z0-9_")
    if name != "ObservationTimeUnlocker":
        raise PackageError(f"manifest name must be ObservationTimeUnlocker, got {name!r}")

    if manifest["version_number"] != version:
        raise PackageError(
            f"manifest version {manifest['version_number']} != main.lua {version}"
        )

    description = manifest["description"]
    if not isinstance(description, str) or not description.strip():
        raise PackageError("manifest description must be a non-empty string")
    if len(description) > 250:
        raise PackageError(f"manifest description is {len(description)} chars (max 250)")

    website = manifest["website_url"]
    if not isinstance(website, str) or (website and not website.startswith("https://")):
        raise PackageError("manifest website_url must be empty or start with https://")

    dependencies = manifest["dependencies"]
    if not isinstance(dependencies, list) or not dependencies:
        raise PackageError("manifest dependencies must be a non-empty list")
    for dependency in dependencies:
        if not isinstance(dependency, str) or not DEPENDENCY_PATTERN.match(dependency):
            raise PackageError(f"dependency {dependency!r} is not Namespace-Name-1.2.3")
    if not any(dependency.startswith(LOADER_PREFIX) for dependency in dependencies):
        raise PackageError(f"dependencies must include a {LOADER_PREFIX}<version> loader package")

    icon_path = PACKAGING_DIR / "icon.png"
    if not icon_path.is_file():
        raise PackageError("packaging/thunderstore/icon.png is missing")
    width, height = png_size(icon_path.read_bytes())
    if (width, height) != (256, 256):
        raise PackageError(f"icon.png is {width}x{height}; Thunderstore requires 256x256")

    readme_path = PACKAGING_DIR / "README.md"
    if not readme_path.is_file():
        raise PackageError("packaging/thunderstore/README.md is missing")
    readme = readme_path.read_text(encoding="utf-8")
    for needle in ("mods.txt", LOADER_PREFIX.split("-")[1]):
        if needle not in readme:
            raise PackageError(f"README.md does not mention {needle!r}")

    # The full MIT notice must ship in the package (OTU-18); build_release owns
    # the single source-of-truth copy and its MIT/copyright validation.
    try:
        build_release.license_bytes()
    except build_release.BuildError as exc:
        raise PackageError(str(exc)) from exc

    check_enabled_marker()
    return manifest


def collect(version: str) -> list[tuple[str, bytes]]:
    validate(version)
    entries: list[tuple[str, bytes]] = []
    for name in PACKAGING_FILES:
        path = PACKAGING_DIR / name
        entries.append((name, path.read_bytes()))
    entries.append((build_release.LICENSE_NAME, build_release.license_bytes()))
    for relative in MOD_FILES:
        path = build_release.MOD_DIR / relative
        if not path.is_file():
            raise PackageError(f"missing mod file: {relative}")
        entries.append((f"{MOD_PREFIX}/{relative}", path.read_bytes()))
    return entries


def archive_path(version: str, out_dir: Path = DIST_DIR) -> Path:
    return out_dir / f"ObservationTimeUnlocker-{version}.zip"


def check_bytes(payload: bytes) -> list[str]:
    """Validate a package held in memory (publisher: hash and upload one buffer).

    Takes the exact bytes that will be hashed and uploaded, so the validated
    artifact and the sent artifact cannot diverge (OTU-21). Returns a list of
    problems; structural source/manifest errors raise PackageError.
    """
    expected = dict(collect(build_release.read_version()))
    try:
        archive = zipfile.ZipFile(io.BytesIO(payload))
    except (OSError, zipfile.BadZipFile) as exc:
        return [f"package is not a valid zip: {exc}"]

    problems: list[str] = []
    with archive:
        names = sorted(archive.namelist())
        if names != sorted(expected):
            problems.append(f"unexpected entry set: {names}")
        for name, data in expected.items():
            if name not in names:
                continue
            if archive.read(name) != data:
                problems.append(f"content differs from source: {name}")
    return problems


def build(out_dir: Path = DIST_DIR) -> Path:
    version = build_release.read_version()
    entries = collect(version)
    out_dir.mkdir(parents=True, exist_ok=True)
    target = archive_path(version, out_dir)
    if target.exists():
        target.unlink()
    build_release.write_archive(target, entries)
    return target


def check(out_dir: Path = DIST_DIR) -> list[str]:
    version = build_release.read_version()
    target = archive_path(version, out_dir)
    if not target.is_file():
        return [f"archive not found: {target}"]
    return check_bytes(target.read_bytes())


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description="Build the Thunderstore package.")
    parser.add_argument("--out", type=Path, default=DIST_DIR, help="output directory")
    parser.add_argument("--check", action="store_true", help="verify an existing archive")
    args = parser.parse_args(argv)

    try:
        if args.check:
            problems = check(args.out)
            for problem in problems:
                print(f"FAIL {problem}")
            if problems:
                return 1
            print(f"OK   Thunderstore archive matches sources ({build_release.read_version()})")
            return 0

        target = build(args.out)
    except (PackageError, build_release.BuildError) as exc:
        print(f"FAIL {exc}")
        return 1

    print(f"built {build_release.display(target)}")
    print(f"sha256 {build_release.sha256(target)}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
